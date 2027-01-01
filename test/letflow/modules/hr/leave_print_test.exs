defmodule Letflow.Modules.Hr.LeavePrintTest do
  @moduledoc """
  T-4459 (HR slice H5, build task H5-4; design `docs/bp/hr/h5-vacation.md` section 1 and 8): the
  two KZ default print templates of the leave -- the leave application `hr_app_leave` and the leave
  order `hr_order_leave` -- and their filled and empty print.

  Tests: L-1 the two forms are shipped layouts that pass the check of the platform; L-2 the two
  forms are KZ defaults, so a tenant may copy them; L-3 the legal sentence of the order is
  TEMPLATE TEXT and its source line marks it UNVERIFIED (the design's D10: the owner's example
  cites the Labour Code with no article); L-4 the kk wording is our own text, so it carries the
  status `machine_draft` and the kk output carries the draft notice of the catalog; L-5 the empty
  prints build a pdf and a docx and carry no value; L-6 the leave ORDER prints filled: the form
  of its kind, the employee with the position and the unit, the type of the leave, the span, the
  counted days (the days stored at the approval), the legal sentence, the basis (the application
  the order is based on), the signer and the acquaintance word in the gender of the card; L-7 the
  leave APPLICATION prints filled from the card: the counted days in figures and in Russian words,
  the type, the span, the director and the typed pay month; L-8 a card without a leave
  application prints the form prefilled with the employee and empty of the leave; L-9 the leave
  order waits for the director's signature (the leave kind has a print form since H5-4) and the
  director's read carries the fields of the kind of the order.

  The kk wording of the two forms is our own text, not the Ministry's (A-25), so it carries the
  status `machine_draft`. Invented people only (D-261). `async: false` (tenant provisioning).
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.TenantGrants
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Records
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.CardPrint
  alias Letflow.Modules.Hr.OrderPrint
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  # The span of the leave of the tests: eight calendar days with one public holiday inside
  # (2026-03-08), so the counted days are seven.
  @date_from "2026-03-02"
  @date_to "2026-03-09"

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4459-a")

    on_exit(fn ->
      Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^a.tenant_id))
      Repo.delete_all(from(x in SolutionPackArtefactBase, where: x.tenant_id == ^a.tenant_id))
      Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^a.tenant_id))
    end)

    {:ok, _} = EventTypes.seed!(a.schema_name)
    assert install(a.tenant_id, "org").status == 201
    assert install(a.tenant_id, "hr").status == 201

    officer = user!(a.schema_name)
    # The access of the HR module is the normal model (T-4555, owner D-276 point 1): a role that
    # holds the permissions, not a list of named officers. The officer of the tests is the user
    # of the TENANT_ADMIN role, which holds the read of the module and the read of the orders
    # waiting for the signature.
    {:ok, _} =
      TenantGrants.put_role(a.schema_name, :TENANT_ADMIN, ["HrAccess", "HrOrdersSignRead"], %{
        user_id: officer.id,
        credential: "test",
        trace_id: "t4459-grant-trace"
      })

    {:ok, a: a, o: officer.id}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4459 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4459-install-trace")
    |> Letflow.Routers.TenantModules.call(@install_opts)
  end

  defp user!(schema) do
    n = System.unique_integer([:positive])

    %User{}
    |> User.create_changeset(%{
      "username" => "officer#{n}",
      "email" => "officer#{n}@example.test",
      "display_name" => "Invented Person #{n}"
    })
    |> Repo.insert!(prefix: schema)
  end

  # The org structure of the card: the company (the legal entity), the unit, the position and the
  # employee the card points at.
  defp org!(schema) do
    n = System.unique_integer([:positive])
    o = fn -> %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()} end
    bin = String.pad_leading("#{n}", 12, "1")

    {:ok, company} =
      Org.create_legal_entity(
        schema,
        %{"code" => "LE#{n}", "name" => "Company #{n}", "bin" => bin},
        o.()
      )

    {:ok, site} =
      Org.create_site(
        schema,
        %{"code" => "S#{n}", "name" => "Site #{n}", "legal_entity_id" => company["record_id"]},
        o.()
      )

    {:ok, unit} =
      Org.create_unit(
        schema,
        %{
          "code" => "U#{n}",
          "name" => "Unit #{n}",
          "legal_entity_id" => company["record_id"],
          "site_id" => site["record_id"]
        },
        o.()
      )

    {:ok, position} =
      Org.create_position(
        schema,
        %{"code" => "P#{n}", "name" => "Engineer #{n}", "org_unit_id" => unit["record_id"]},
        o.()
      )

    {:ok, employee} =
      Org.create_employee(
        schema,
        %{
          "code" => "E#{n}",
          "full_name" => "Invented Person #{n}",
          "org_unit_id" => unit["record_id"],
          "position_id" => position["record_id"]
        },
        o.()
      )

    %{company: company, unit: unit, position: position, employee: employee["record_id"]}
  end

  # An invented WORKING card of the tenant (a leave is refused for any other status, R1).
  defp card!(schema, org, gender) do
    put!(schema, "hr_employee_card", %{
      "org_employee_id" => org.employee,
      "surname" => "Testov",
      "name" => "Aman",
      "patronymic" => "Qyzmet",
      "gender" => gender,
      "iin" => "123456789012",
      "status" => "working"
    })
  end

  defp put!(schema, type, fv) do
    attrs = %{
      entity_type: type,
      field_values: fv,
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: invented record)
    {:ok, %{record: r}} = Records.create_record(attrs, schema, ManagedTypes.owner_for!(Hr))
    r.record_id
  end

  # The Company signer of the company (the printed forms carry its name and title).
  defp signer!(ctx, org) do
    conn =
      hr_call(ctx.a, :post, "/signers", ctx.o, %{
        "legal_entity_id" => org.company["record_id"],
        "name" => "Invented Director",
        "title" => "Director",
        "valid_from" => "2026-01-01"
      })

    assert conn.status == 201, conn.resp_body
    :ok
  end

  # The leave application of the card (step V1 of the leave process), approved.
  defp application!(ctx, card) do
    conn =
      hr_call(ctx.a, :post, "/leave-applications", ctx.o, %{
        "employee_id" => card,
        "application_date" => "2026-03-01",
        "leave_type" => "annual_leave",
        "date_from" => @date_from,
        "date_to" => @date_to,
        "pay_month" => "с зарплаты месяца"
      })

    assert conn.status == 201, conn.resp_body
    id = body_of(conn)["record_id"]

    approved = hr_call(ctx.a, :post, "/leave-applications/#{id}/approve", ctx.o)
    assert approved.status == 200, approved.resp_body
    id
  end

  # The leave order that cites the application (step V2), approved: the number of the К series is
  # given at the approval.
  defp order!(ctx, card, application) do
    conn =
      hr_call(ctx.a, :post, "/orders", ctx.o, %{
        "kind" => "leave",
        "order_date" => "2026-03-10",
        "place" => "Almaty",
        "basis" => "Заявление работника от 01.03.2026",
        "employees" => [card],
        "body" => %{"application_id" => application}
      })

    assert conn.status == 201, conn.resp_body
    id = body_of(conn)["record_id"]

    approved = hr_call(ctx.a, :post, "/orders/#{id}/approve", ctx.o)
    assert approved.status == 200, approved.resp_body
    id
  end

  defp hr_call(t, method, path, user_id, body \\ %{}, query \\ %{}) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> Map.put(:query_params, query)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: ["TENANT_ADMIN"]})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4459-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

  # The label keys of a layout: the label of a block and the labels of the cells of a box.
  defp labels(layout) do
    for block <- layout["blocks"],
        key <- [block["label"]] ++ Enum.map(block["cells"] || [], & &1["label"]),
        key != nil,
        do: key
  end

  # The order as it is stored (the mapper reads the stored values).
  defp order!(t, id) do
    {:ok, order} = Letflow.Modules.Hr.Orders.get(t.schema_name, id)
    order
  end

  # The text of a printed `.docx`: the runs of `word/document.xml` as one string.
  defp docx_text(bin) do
    {:ok, files} = :zip.unzip(bin, [:memory])
    {_, xml} = Enum.find(files, fn {name, _} -> name == ~c"word/document.xml" end)
    String.replace(xml, ~r/<[^>]*>/, " ")
  end

  test "L-1: the two leave forms are shipped layouts that pass the check of the platform" do
    cat = Letflow.Documents.FormPrint.catalog()

    for form <- ["hr_app_leave", "hr_order_leave"] do
      assert form in Letflow.Documents.FormPrint.forms()
      assert {:ok, layout} = Letflow.Documents.FormPrint.layout(form)
      assert Letflow.Documents.FormPrint.validate_layout(layout, cat) == :ok, form
    end
  end

  test "L-2: the two leave forms are KZ defaults, so a tenant may copy them" do
    kz = Letflow.CountryPack.print_forms("KZ")

    for form <- ["hr_app_leave", "hr_order_leave"], do: assert(form in kz)
  end

  test "L-3: the legal sentence of the order is template text marked UNVERIFIED" do
    entry = Letflow.Documents.FormPrint.catalog()["hr_order_leave.legal_basis"]

    assert entry["ru"] =~ "Трудового кодекса"
    # the source line of the wording marks it UNVERIFIED (the design's D10)
    assert entry["source"] =~ "UNVERIFIED"
  end

  test "L-4: the kk wording of the two forms is a machine draft" do
    cat = Letflow.Documents.FormPrint.catalog()

    for form <- ["hr_app_leave", "hr_order_leave"] do
      {:ok, layout} = Letflow.Documents.FormPrint.layout(form)

      for key <- labels(layout) do
        assert cat[key]["kk_status"] == "machine_draft", "#{form} #{key}"
      end
    end
  end

  test "L-5: the empty print of the two forms builds a pdf and a docx and carries no value" do
    for form <- ["hr_app_leave", "hr_order_leave"] do
      assert {:ok, pdf} = Letflow.Documents.FormPrint.build(form, %{}, "ru", :pdf)
      assert byte_size(pdf) > 0
      assert {:ok, docx} = Letflow.Documents.FormPrint.build(form, %{}, "ru", :docx)
      assert byte_size(docx) > 0

      text = docx_text(docx)
      refute text =~ "Testov"
      refute text =~ "Invented"
    end
  end

  test "L-6: the leave order prints its own form, filled with the order", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org, "male")
    application = application!(ctx, card)
    id = order!(ctx, card, application)

    conn = hr_call(a, :post, "/orders/#{id}/print", o, %{}, %{"format" => "docx"})
    assert conn.status == 200, conn.resp_body

    text = docx_text(conn.resp_body)
    # the form of the kind (the leave order), not the form of another kind
    assert text =~ "ПРИКАЗ о предоставлении отпуска"
    # the employee with the position and the unit
    assert text =~ "Testov Aman Qyzmet"
    assert text =~ org.position["name"]
    assert text =~ org.unit["name"]
    # the type of the leave and the span in Russian words
    assert text =~ "Ежегодный оплачиваемый отпуск"
    assert text =~ "02 марта 2026 года"
    assert text =~ "09 марта 2026 года"
    # the counted days (seven: eight calendar days with one public holiday inside)
    assert text =~ ~r/Продолжительность отпуска, календарных дней:\s+7/
    # the legal sentence of the template
    assert text =~ "На основании Трудового кодекса"
    # the basis: the application the order is based on
    assert text =~ "Заявление работника от 01.03.2026"
    # the typed pay month and the company and the signer
    assert text =~
             ~r/Главному бухгалтеру: выплатить отпускные вместе с заработной платой за месяц:\s+с зарплаты месяца/

    assert text =~ org.company["name"]
    assert text =~ "Invented Director"
    # the acquaintance word in the gender of the card (A-30)
    assert text =~ "Ознакомлен"
    refute text =~ "Ознакомлена"

    # the data of the print, read from the mapper itself
    {:ok, form, data} = OrderPrint.data(a.schema_name, order!(a, id))

    assert form == "hr_order_leave"
    assert data["employee"] == "Testov Aman Qyzmet"
    assert data["position"] == org.position["name"]
    assert data["unit"] == org.unit["name"]
    assert data["leave_type"] == "Ежегодный оплачиваемый отпуск"
    assert data["date_from"] == "02 марта 2026 года"
    assert data["date_to"] == "09 марта 2026 года"
    assert data["days"] == "7"
    assert data["pay_month"] == "с зарплаты месяца"
    assert data["basis"] == "Заявление работника от 01.03.2026"
    assert data["acquaintance"] == "Ознакомлен"
    assert data["org_name"] == org.company["name"]
    assert data["signer"] == "Invented Director"
  end

  test "L-7: the leave application prints filled from the card", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org, "female")
    application!(ctx, card)

    conn =
      hr_call(a, :get, "/employees/#{card}/print", o, %{}, %{
        "form" => "hr_app_leave",
        "format" => "docx"
      })

    assert conn.status == 200, conn.resp_body

    text = docx_text(conn.resp_body)
    assert text =~ "ЗАЯВЛЕНИЕ о предоставлении отпуска"
    # the director of the company record is the addressee
    assert text =~ "Invented Director"
    # the employee with the position and the unit
    assert text =~ "Testov Aman Qyzmet"
    assert text =~ org.position["name"]
    assert text =~ org.unit["name"]
    # the type of the leave and the span in Russian words
    assert text =~ "Ежегодный оплачиваемый отпуск"
    assert text =~ "02 марта 2026 года"
    assert text =~ "09 марта 2026 года"
    # the counted days in figures and in Russian words
    assert text =~ ~r/Количество дней:\s+7/
    assert text =~ ~r/Количество дней прописью:\s+семь/
    # the typed pay month
    assert text =~ "с зарплаты месяца"

    {:ok, form, data} = CardPrint.data("hr_app_leave", a.schema_name, card)

    assert form == "hr_app_leave"
    assert data["employee"] == "Testov Aman Qyzmet"
    assert data["leave_type"] == "Ежегодный оплачиваемый отпуск"
    assert data["days"] == "7"
    assert data["days_words"] == "семь"
    assert data["pay_month"] == "с зарплаты месяца"
    assert data["director"] == "Invented Director"
    assert data["applicant"] == "Testov Aman Qyzmet"
  end

  test "L-8: a card without a leave application prints the form prefilled with the employee",
       ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    card = card!(a.schema_name, org, "male")

    conn =
      hr_call(a, :get, "/employees/#{card}/print", o, %{}, %{
        "form" => "hr_app_leave",
        "format" => "docx"
      })

    assert conn.status == 200, conn.resp_body

    text = docx_text(conn.resp_body)
    # the application of the employee is prefilled with the employee's own data (the design's
    # "prefilled or empty": a hand-written application is printed empty of the leave)
    assert text =~ "Testov Aman Qyzmet"
    assert text =~ org.position["name"]
    # the leave itself is empty: no type, no span, no days
    refute text =~ "Ежегодный оплачиваемый отпуск"
    refute text =~ "Количество дней: 7"
  end

  test "L-9: the leave order waits for the signature with the fields of its kind", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org, "male")
    application = application!(ctx, card)
    id = order!(ctx, card, application)

    # the leave kind has a print form since H5-4, so the leave order waits for the signature like
    # every other printable kind of the order engine
    listed = hr_call(a, :get, "/orders-for-signature", o)
    assert listed.status == 200, listed.resp_body
    assert [item] = body_of(listed)["items"]
    assert item["kind"] == "leave"
    assert item["id"] == id

    read = hr_call(a, :get, "/orders-for-signature/#{id}", o)
    assert read.status == 200, read.resp_body
    body = body_of(read)
    # the fields of the kind of the order are in the director's read
    assert body["leave_type"] == "Ежегодный оплачиваемый отпуск"
    assert body["date_from"] == "02 марта 2026 года"
    assert body["date_to"] == "09 марта 2026 года"
    assert body["days"] == "7"
    assert body["pay_month"] == "с зарплаты месяца"
    assert body["employee"] == "Testov Aman Qyzmet"
    # nothing of the employee card itself (no IIN, no birth date, no document)
    refute Map.has_key?(body, "iin")
    refute Map.has_key?(body, "birth_date")

    printed =
      hr_call(a, :post, "/orders-for-signature/#{id}/print", o, %{}, %{"format" => "docx"})

    assert printed.status == 200, printed.resp_body
    assert docx_text(printed.resp_body) =~ "ПРИКАЗ о предоставлении отпуска"
  end

  test "L-10: the pay clause prints on an annual leave only, on the order and the application",
       ctx do
    %{a: a} = ctx
    org = org!(a.schema_name)
    card = card!(a.schema_name, org, "male")
    order = order!(a, order!(ctx, card, application!(ctx, card)))
    clause = "выплатить отпускные"

    for type <- ["unpaid_leave", "study_leave"] do
      other = put_in(order, ["body", "leave_type"], type)
      {:ok, form, data} = OrderPrint.data(a.schema_name, other)
      {:ok, docx} = Letflow.Documents.FormPrint.build(form, data, "ru", :docx)
      assert docx_text(docx) =~ "Testov Aman Qyzmet"
      refute docx_text(docx) =~ clause, type
    end

    {:ok, empty} = Letflow.Documents.FormPrint.build("hr_order_leave", %{}, "ru", :docx)
    assert docx_text(empty) =~ clause

    for {type, date, shown} <- [
          {"unpaid_leave", "2026-04-01", false},
          {"study_leave", "2026-05-01", false},
          {"annual_leave", "2026-06-01", true}
        ] do
      leave!(a, card, "draft", date, type)
      {:ok, form, data} = CardPrint.data("hr_app_leave", a.schema_name, card)
      {:ok, docx} = Letflow.Documents.FormPrint.build(form, data, "ru", :docx)
      assert docx_text(docx) =~ "Отпускные денежные средства выплачивать" == shown, type
    end
  end

  test "L-11: a newer leave marked not needed does not replace the leave application", ctx do
    %{a: a} = ctx
    card = card!(a.schema_name, org!(a.schema_name), "male")
    application!(ctx, card)
    not_needed!(a, card)

    {:ok, _form, data} = CardPrint.data("hr_app_leave", a.schema_name, card)
    assert data["application_date"] == "01 марта 2026 года"
    assert data["leave_type"] == "Ежегодный оплачиваемый отпуск"
    assert data["days"] == "7"
  end

  test "L-12: a card with only a leave marked not needed prints the empty application", ctx do
    %{a: a} = ctx
    card = card!(a.schema_name, org!(a.schema_name), "male")
    not_needed!(a, card)

    {:ok, _form, data} = CardPrint.data("hr_app_leave", a.schema_name, card)
    assert data["application_date"] == ""
    assert data["leave_type"] == ""
  end

  test "L-13: of two applications of the same date the one created last is printed", ctx do
    %{a: a} = ctx
    card = card!(a.schema_name, org!(a.schema_name), "male")
    types = ~w(unpaid_leave study_leave annual_leave unpaid_leave study_leave)

    for type <- types do
      id = leave!(a, card, "draft", "2026-03-01", type)
      {:ok, _form, data} = CardPrint.data("hr_app_leave", a.schema_name, card)
      assert data["leave_type"] == Letflow.Modules.Hr.PrintValues.type_name(type, "ru"), id
    end
  end

  # An application stored directly: the read of the print is under test, not the leave rules.
  defp leave!(t, card, state, date, type) do
    put!(t.schema_name, "hr_leave_application", %{
      "employee_id" => card,
      "application_date" => date,
      "leave_type" => type,
      "date_from" => @date_from,
      "date_to" => @date_to,
      "state" => state
    })
  end

  defp not_needed!(t, card) do
    put!(t.schema_name, "hr_leave_application", %{
      "employee_id" => card,
      "application_date" => "2026-06-01",
      "not_needed_reason" => "invented reason",
      "state" => "not_needed"
    })
  end
end
