defmodule Letflow.Modules.Hr.DismissalPrintTest do
  @moduledoc """
  T-4453 (HR slice H4, build task H4-3; design `docs/bp/hr/h4-dismissal.md` section 5): the four KZ
  default print templates of a dismissal -- the application, the notice and the order of each type
  -- printed filled and empty through the existing print routes.

  A dismissal order cannot be approved until H4-2 adds the effects at approval, so the tests give
  the draft its register number and its `approved` state directly: the print is under test here.
  Invented people only (D-261). `async: false` (tenant provisioning).
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.TenantGrants
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Documents.FormPrint
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Records
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.OrderKinds
  alias Letflow.Modules.Hr.OrderPrint
  alias Letflow.Modules.Hr.Orders
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @forms ~w(hr_app_dismissal hr_notice_dismissal hr_order_dismissal_agreement hr_order_dismissal_probation)
  @legal %{
    "hr_notice_dismissal.legal_basis" => "статьёй 37",
    "hr_order_dismissal_agreement.legal_basis" => "пунктом 1 статьи 49",
    "hr_order_dismissal_probation.legal_basis" => "подпунктом 7) пункта 1 статьи 52"
  }

  defp docx_text(bin) do
    {:ok, files} = :zip.unzip(bin, [:memory])
    {_, xml} = Enum.find(files, fn {name, _} -> name == ~c"word/document.xml" end)
    String.replace(xml, ~r/<[^>]*>/, " ")
  end

  describe "the shipped templates" do
    test "D-1: the four layouts pass the platform check, are KZ defaults and are kk drafts" do
      catalog = FormPrint.catalog()

      for form <- @forms do
        assert {:ok, layout} = FormPrint.layout(form)
        assert FormPrint.validate_layout(layout, catalog) == :ok, form
        assert form in Letflow.CountryPack.print_forms("KZ")

        for block <- layout["blocks"], label = block["label"], label != nil do
          assert catalog[label]["kk_status"] == "machine_draft", "#{form} #{label}"
        end
      end
    end

    test "D-2: every legal sentence is template text with a source line marked UNVERIFIED" do
      for {key, article} <- @legal do
        entry = FormPrint.catalog()[key]
        assert entry["ru"] =~ article
        assert entry["source"] =~ "UNVERIFIED"
      end

      assert FormPrint.catalog()["hr_app_dismissal.request"]["source"] =~ "UNVERIFIED"
    end

    test "D-3: every form prints empty as a pdf and a docx, the amount line included" do
      for form <- @forms do
        assert {:ok, pdf} = FormPrint.build(form, %{}, "ru", :pdf)
        assert byte_size(pdf) > 0
        assert {:ok, _docx} = FormPrint.build(form, %{}, "ru", :docx)
      end

      {:ok, docx} = FormPrint.build("hr_order_dismissal_agreement", %{}, "ru", :docx)
      assert docx_text(docx) =~ "выплатить компенсацию"
    end

    test "D-4: the order form is chosen by the type; a dismissal without a type has none" do
      assert OrderKinds.print_form("dismissal", "agreement") ==
               {:ok, "hr_order_dismissal_agreement"}

      assert OrderKinds.print_form("dismissal", "probation_failed") ==
               {:ok, "hr_order_dismissal_probation"}

      assert OrderKinds.print_form("dismissal") == {:error, :unknown_order_kind}
      assert OrderKinds.print_form("dismissal", "nope") == {:error, :unknown_order_kind}
      assert OrderPrint.empty_data("dismissal", %{}) == {:error, :unknown_order_kind}
      assert "dismissal" in OrderKinds.printable_kinds()
    end
  end

  describe "the filled prints" do
    setup do
      t = TenantFixture.provisioned_tenant!(slug_prefix: "t4453-a")

      on_exit(fn ->
        Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(x in SolutionPackArtefactBase, where: x.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(c in ColumnPromotion, where: c.tenant_id == ^t.tenant_id))
      end)

      {:ok, _} = EventTypes.seed!(t.schema_name)
      for module <- ["org", "hr"], do: assert(install(t.tenant_id, module).status == 201)

      officer =
        %User{}
        |> User.create_changeset(%{
          "username" => "officer-t4453",
          "email" => "officer-t4453@example.test",
          "display_name" => "Invented Officer"
        })
        |> Repo.insert!(prefix: t.schema_name)

      {:ok, _} =
        TenantGrants.put_role(t.schema_name, :TENANT_ADMIN, ["HrAccess", "HrOrdersSignRead"], %{
          user_id: officer.id,
          credential: "test",
          trace_id: "t4453-grant"
        })

      ctx = %{t: t, o: officer.id, today: Date.to_iso8601(Letflow.HrYearClock.today())}
      {:ok, Map.merge(ctx, people!(ctx))}
    end

    test "D-5: the application prints filled from the card", ctx do
      approved!(ctx, %{"kind" => "application", "place" => "Almaty"})
      text = card_print(ctx, "hr_app_dismissal")

      assert text =~ "ЗАЯВЛЕНИЕ о расторжении трудового договора по соглашению сторон"
      assert text =~ "Testov Aman"
      assert text =~ "Invented Engineer"
      assert text =~ "Invented Unit"
      assert text =~ "Invented Director"
      assert text =~ "Almaty"
    end

    test "D-6: the notice prints its number, its grounds, the address and the e-mail", ctx do
      notice =
        approved!(ctx, %{
          "kind" => "notice",
          "grounds" => ["invented ground one", "invented ground two"],
          "postal_address" => "Invented street 1",
          "personal_email" => "aman@example.test"
        })

      assert is_binary(notice["number"])
      text = card_print(ctx, "hr_notice_dismissal")

      assert text =~ "УВЕДОМЛЕНИЕ о расторжении трудового договора"
      assert text =~ "статьёй 37"
      assert text =~ notice["number"]
      assert text =~ "invented ground one"
      assert text =~ "invented ground two"
      assert text =~ "Invented street 1"
      assert text =~ "aman@example.test"
      assert text =~ "Invented Director"
      refute text =~ "Правовое основание"
    end

    test "D-7: a card without a basis document prints the form with the employee only", ctx do
      text = card_print(ctx, "hr_app_dismissal")
      assert text =~ "Testov Aman"
      refute text =~ "Almaty"
    end

    test "D-8: the agreement order prints its days, its amount and the application date", ctx do
      application = approved!(ctx, %{"kind" => "application"})

      id =
        order!(ctx, %{
          "type" => "agreement",
          "application_id" => application["record_id"],
          "compensation_days" => 5,
          "compensation_amount" => "123456"
        })

      conn = hr_call(ctx, :post, "/orders/#{id}/print", %{}, %{"format" => "docx"})
      assert conn.status == 200, conn.resp_body
      text = docx_text(conn.resp_body)

      assert text =~ "ПРИКАЗ о расторжении трудового договора по соглашению сторон"
      assert text =~ "пунктом 1 статьи 49"
      assert text =~ "Testov Aman"
      assert text =~ "Invented Engineer"
      assert text =~ "Invented Unit"
      assert text =~ ~r/календарных дней:\s+5/
      assert text =~ ~r/Дней прописью:\s+пять/
      assert text =~ ~r/выплатить компенсацию[^:]*:\s+123456/
      assert text =~ "Основание: заявление работника от"
      assert text =~ "Контроль за исполнением настоящего приказа"
      assert text =~ "Экземпляр приказа получен"
      assert text =~ "Invented Director"

      read = hr_call(ctx, :get, "/orders-for-signature/#{id}")
      assert read.status == 200, read.resp_body
      assert Jason.decode!(read.resp_body)["compensation_amount"] == "123456"
    end

    test "D-9: the probation order cites the notice and leaves out an empty amount", ctx do
      notice = approved!(ctx, %{"kind" => "notice", "grounds" => ["invented ground"]})

      id =
        order!(ctx, %{
          "type" => "probation_failed",
          "notice_id" => notice["record_id"],
          "compensation_days" => 2
        })

      {:ok, order} = Orders.get(ctx.t.schema_name, id)
      {:ok, form, data} = OrderPrint.data(ctx.t.schema_name, order)
      assert form == "hr_order_dismissal_probation"
      assert data["basis_number"] == notice["number"]

      {:ok, docx} = FormPrint.build(form, data, "ru", :docx)
      text = docx_text(docx)

      assert text =~ "подпунктом 7) пункта 1 статьи 52"
      assert text =~ "Основание: уведомление от"
      assert text =~ notice["number"]
      assert text =~ ~r/календарных дней:\s+2/
      refute text =~ "выплатить компенсацию"
      refute text =~ "Сумма прописью"
    end

    test "D-10: an order whose application was not needed prints no application line", ctx do
      id =
        order!(ctx, %{"type" => "agreement", "application_not_needed_reason" => "invented"})

      {:ok, order} = Orders.get(ctx.t.schema_name, id)
      {:ok, form, data} = OrderPrint.data(ctx.t.schema_name, order)
      {:ok, docx} = FormPrint.build(form, data, "ru", :docx)
      refute docx_text(docx) =~ "заявление работника от"
    end

    test "D-11: the empty order route takes the type of the dismissal", ctx do
      query = %{"kind" => "dismissal", "type" => "probation_failed", "format" => "docx"}
      conn = hr_call(ctx, :get, "/orders/print-empty", %{}, query)
      assert conn.status == 200, conn.resp_body
      assert docx_text(conn.resp_body) =~ "подпунктом 7)"

      conn = hr_call(ctx, :get, "/orders/print-empty", %{}, %{"kind" => "dismissal"})
      assert conn.status == 422
      assert conn.resp_body =~ "unknown_order_kind"
    end
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4453 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4453-install")
    |> Letflow.Routers.TenantModules.call(Letflow.Routers.TenantModules.init([]))
  end

  defp hr_call(ctx, method, path, body \\ %{}, query \\ %{}) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> Map.put(:query_params, query)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: ctx.o,
      tenant_id: ctx.t.tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:scoped_opts, prefix: ctx.t.schema_name)
    |> assign(:trace_id, "t4453-trace")
    |> HrRouter.call(HrRouter.init([]))
  end

  defp opts, do: %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}

  # scope-all: SEC-518-R1 (test fixture: invented records)
  defp put!(ctx, type, fv) do
    attrs = Map.merge(opts(), %{entity_type: type, field_values: fv})

    {:ok, %{record: r}} =
      Records.create_record(attrs, ctx.t.schema_name, ManagedTypes.owner_for!(Hr))

    r.record_id
  end

  # The company with its signer, the unit, the position, a working card on probation and its open
  # assignment.
  defp people!(ctx) do
    s = ctx.t.schema_name

    {:ok, company} =
      Org.create_legal_entity(
        s,
        %{"code" => "LE1", "name" => "Invented Company", "bin" => "111111111111"},
        opts()
      )

    le = company["record_id"]

    {:ok, site} =
      Org.create_site(s, %{"code" => "S1", "name" => "Site", "legal_entity_id" => le}, opts())

    {:ok, unit} =
      Org.create_unit(
        s,
        %{
          "code" => "U1",
          "name" => "Invented Unit",
          "legal_entity_id" => le,
          "site_id" => site["record_id"]
        },
        opts()
      )

    u = unit["record_id"]

    {:ok, position} =
      Org.create_position(
        s,
        %{"code" => "P1", "name" => "Invented Engineer", "org_unit_id" => u},
        opts()
      )

    p = position["record_id"]

    {:ok, employee} =
      Org.create_employee(
        s,
        %{"code" => "E1", "full_name" => "Invented", "org_unit_id" => u, "position_id" => p},
        opts()
      )

    signer = %{
      "legal_entity_id" => le,
      "name" => "Invented Director",
      "title" => "Director",
      "valid_from" => "2020-01-01"
    }

    conn = hr_call(ctx, :post, "/signers", signer)
    assert conn.status == 201, conn.resp_body

    card =
      put!(ctx, "hr_employee_card", %{
        "org_employee_id" => employee["record_id"],
        "surname" => "Testov",
        "name" => "Aman",
        "gender" => "male",
        "iin" => "123456789012",
        "status" => "working",
        "probation_end_date" => Letflow.HrYearClock.today() |> Date.add(60) |> Date.to_iso8601()
      })

    put!(ctx, "hr_assignment", %{
      "employee_id" => card,
      "unit_id" => u,
      "position_id" => p,
      "from_date" => Letflow.HrYearClock.today() |> Date.add(-30) |> Date.to_iso8601(),
      "opening_order_id" => Ecto.UUID.generate()
    })

    %{card: card}
  end

  defp approved!(ctx, attrs) do
    body = Map.merge(attrs, %{"employee_id" => ctx.card, "document_date" => ctx.today})
    conn = hr_call(ctx, :post, "/dismissal-documents", body)
    assert conn.status == 201, conn.resp_body
    id = Jason.decode!(conn.resp_body)["record_id"]

    conn = hr_call(ctx, :post, "/dismissal-documents/#{id}/approve")
    assert conn.status == 200, conn.resp_body
    Jason.decode!(conn.resp_body)
  end

  # A draft through the route, then its register number and the `approved` state written directly.
  defp order!(ctx, body) do
    conn =
      hr_call(ctx, :post, "/orders", %{
        "kind" => "dismissal",
        "order_date" => ctx.today,
        "place" => "Almaty",
        "basis" => "invented basis",
        "employees" => [ctx.card],
        "body" => Map.put(body, "last_working_day", ctx.today)
      })

    assert conn.status == 201, conn.resp_body
    id = Jason.decode!(conn.resp_body)["record_id"]

    row =
      put!(ctx, "hr_order_reg_ls", %{
        "order_id" => id,
        "kind" => "dismissal",
        "order_date" => ctx.today,
        "approved_by" => ctx.o,
        "approved_at" => DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
      })

    {:ok, order} = Orders.get(ctx.t.schema_name, id)

    fv =
      order
      |> Map.drop(["record_id", "entity_type"])
      |> Map.merge(%{"state" => "approved", "register_row_id" => row})

    attrs = Map.merge(opts(), %{entity_type: "hr_order", record_id: id, field_values: fv})

    # scope-all: SEC-518-R1 (test fixture: invented record)
    {:ok, _} = Records.update_record(attrs, ctx.t.schema_name, ManagedTypes.owner_for!(Hr))
    id
  end

  defp card_print(ctx, form) do
    query = %{"form" => form, "format" => "docx"}
    conn = hr_call(ctx, :get, "/employees/#{ctx.card}/print", %{}, query)
    assert conn.status == 200, conn.resp_body
    docx_text(conn.resp_body)
  end
end
