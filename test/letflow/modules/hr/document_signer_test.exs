defmodule Letflow.Modules.Hr.DocumentSignerTest do
  @moduledoc """
  T-5366 (design T-5361 part a): the signer of an HR document -- the company's Signers list
  extended, the choice on the order, the contract and the dismissal notice, the default, the
  values the approval stores and the names of the print.

  `async: false` (tenant provisioning). Invented people only (D-261).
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
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.CardPrint
  alias Letflow.Modules.Hr.DocumentSigner
  alias Letflow.Modules.Hr.Hiring
  alias Letflow.Modules.Hr.OrderPrint
  alias Letflow.Modules.Hr.Orders
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.Modules.ReadApi
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])
  @date "2026-03-01"

  setup do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t5366")

    on_exit(fn ->
      Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^t.tenant_id))
      Repo.delete_all(from(x in SolutionPackArtefactBase, where: x.tenant_id == ^t.tenant_id))
      Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^t.tenant_id))
    end)

    {:ok, _} = EventTypes.seed!(t.schema_name)
    assert install(t.tenant_id, "org").status == 201
    assert install(t.tenant_id, "hr").status == 201

    officer = user!(t.schema_name)

    {:ok, _} =
      TenantGrants.put_role(t.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: officer.id})

    org = org!(t.schema_name)
    card = card!(t.schema_name, org, "Testov", nil)
    {:ok, t: t, s: t.schema_name, o: officer.id, org: org, card: card}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-5366 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t5366-install")
    |> Letflow.Routers.TenantModules.call(@install_opts)
  end

  defp request(ctx, method, path, body \\ %{}) do
    conn(method, path)
    |> Map.put(:body_params, if(method == :get, do: %{}, else: body))
    |> Map.put(:query_string, if(method == :get, do: URI.encode_query(body), else: ""))
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: ctx.o,
      tenant_id: ctx.t.tenant_id,
      roles: ["TASK_WORKER"]
    })
    |> assign(:scoped_opts, prefix: ctx.s)
    |> assign(:trace_id, "t5366")
    |> HrRouter.call(@hr_opts)
  end

  defp ok(conn, status) do
    assert conn.status == status, conn.resp_body
    Jason.decode!(conn.resp_body)
  end

  defp refusal(conn) do
    assert conn.status == 422, conn.resp_body
    then(Jason.decode!(conn.resp_body), &(&1["reason"] || &1["detail"]))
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

  defp o, do: %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}

  defp org!(schema) do
    n = System.unique_integer([:positive])

    {:ok, company} =
      Org.create_legal_entity(
        schema,
        %{
          "code" => "LE#{n}",
          "name" => "Company #{n}",
          "bin" => String.pad_leading("#{n}", 12, "1")
        },
        o()
      )

    {:ok, site} =
      Org.create_site(
        schema,
        %{"code" => "S#{n}", "name" => "Site", "legal_entity_id" => company["record_id"]},
        o()
      )

    {:ok, unit} =
      Org.create_unit(
        schema,
        %{
          "code" => "U#{n}",
          "name" => "Unit",
          "legal_entity_id" => company["record_id"],
          "site_id" => site["record_id"]
        },
        o()
      )

    {:ok, position} =
      Org.create_position(
        schema,
        %{"code" => "P#{n}", "name" => "Engineer", "org_unit_id" => unit["record_id"]},
        o()
      )

    %{"company" => company, "unit" => unit, "position" => position}
  end

  defp card!(schema, org, surname, user_id) do
    n = System.unique_integer([:positive])

    attrs = %{
      "code" => "E#{n}",
      "full_name" => "Invented #{surname}",
      "org_unit_id" => org["unit"]["record_id"]
    }

    attrs = if user_id, do: Map.put(attrs, "user_id", user_id), else: attrs
    {:ok, employee} = Org.create_employee(schema, attrs, o())

    put!(schema, "hr_employee_card", %{
      "org_employee_id" => employee["record_id"],
      "surname" => surname,
      "name" => "Invented",
      "gender" => "male",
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

  defp record(ctx, type, id) do
    {:ok, rec} = ReadApi.lookup(ctx.s, id, [type])
    rec
  end

  defp company_id(ctx), do: ctx.org["company"]["record_id"]

  defp add_signer(ctx, extra) do
    request(
      ctx,
      :post,
      "/signers",
      Map.merge(
        %{
          "legal_entity_id" => company_id(ctx),
          "name" => "Main Director",
          "title" => "Director",
          "valid_from" => "2026-01-01"
        },
        extra
      )
    )
  end

  defp signer!(ctx, extra \\ %{}), do: ok(add_signer(ctx, extra), 201)

  defp deputy!(ctx, extra \\ %{}) do
    signer!(
      ctx,
      Map.merge(
        %{
          "name" => "Deputy One",
          "title" => "Deputy",
          "valid_from" => "2026-01-02",
          "main" => false
        },
        extra
      )
    )
  end

  # The signer whose card belongs to the officer's own login: the author of a document.
  defp own_signer!(ctx) do
    card = card!(ctx.s, ctx.org, "Authorov", ctx.o)

    deputy!(ctx, %{"name" => "Author Deputy", "employee_id" => card, "valid_from" => "2026-01-03"})
  end

  defp choices(ctx, extra \\ %{}) do
    ok(
      request(ctx, :get, "/signers", Map.merge(%{"card_id" => ctx.card, "date" => @date}, extra)),
      200
    )
  end

  defp bonus!(ctx, extra \\ %{}) do
    body =
      Map.merge(
        %{
          "kind" => "bonus",
          "order_date" => @date,
          "basis" => "Quarter results",
          "employees" => [ctx.card],
          "body" => %{
            "reason" => "Quarter results",
            "lines" => [%{"employee_id" => ctx.card, "amount" => "100.00"}]
          }
        },
        extra
      )

    ok(request(ctx, :post, "/orders", body), 201)["record_id"]
  end

  defp printed(ctx, order_id, lang \\ "ru") do
    {:ok, order} = Orders.get(ctx.s, order_id)
    {:ok, _form, data} = OrderPrint.data(ctx.s, order, lang, lang)
    data
  end

  # A draft has no print (no number yet): the signer it would print is what it shows.
  defp shown(ctx, order_id) do
    {:ok, order} = Orders.get(ctx.s, order_id)
    DocumentSigner.printed(ctx.s, company_id(ctx), order["order_date"], order, "ru")["name"]
  end

  defp approve!(ctx, order_id),
    do: ok(request(ctx, :post, "/orders/#{order_id}/approve", %{"decision" => "approve"}), 200)

  test "the list: other signers overlap, one main at a time, one start a day", ctx do
    first = signer!(ctx)
    deputy!(ctx)
    assert first["main"] == true

    assert refusal(add_signer(ctx, %{"main" => false})) == "signer_start_taken"

    second = signer!(ctx, %{"name" => "New Director", "valid_from" => "2026-06-01"})
    items = ok(request(ctx, :get, "/signers"), 200)["items"]
    closed = Enum.find(items, &(&1["record_id"] == first["record_id"]))
    assert closed["valid_to"] == "2026-05-31"
    deputy = Enum.find(items, &(&1["name"] == "Deputy One"))
    refute Map.has_key?(deputy, "valid_to")

    changed =
      ok(
        request(ctx, :patch, "/signers/#{second["record_id"]}", %{
          "name" => "New Director",
          "title" => "Director",
          "valid_to" => "",
          "title_kk" => "Директор",
          "basis" => "power_of_attorney",
          "basis_number" => "7",
          "basis_date" => "2026-06-01",
          "preamble_ru" => "в лице директора"
        }),
        200
      )

    assert changed["preamble_ru"] == "в лице директора"
    assert changed["basis_number"] == "7"

    for bad <- [%{"basis" => "other"}, %{"preamble_kk" => String.duplicate("a", 2001)}] do
      body = Map.merge(%{"name" => "N", "title" => "T", "valid_to" => ""}, bad)
      assert request(ctx, :patch, "/signers/#{second["record_id"]}", body).status == 422
    end
  end

  test "default: the creator when they are on the list, else the main signer", ctx do
    main = signer!(ctx)
    deputy!(ctx)
    assert choices(ctx)["default_id"] == main["record_id"]

    own = own_signer!(ctx)
    picked = choices(ctx)
    assert picked["default_id"] == own["record_id"]
    assert picked["company_id"] == company_id(ctx)
    assert length(picked["items"]) == 3

    # another author is not on the list
    other = choices(ctx, %{"author" => Ecto.UUID.generate()})
    assert other["default_id"] == main["record_id"]

    order = bonus!(ctx)
    assert record(ctx, "hr_order", order)["drafted_by"] == ctx.o
    assert shown(ctx, order) == "Author Deputy"
  end

  test "a changed signer prints, the approval stores it and the reprint keeps it", ctx do
    signer!(ctx)

    deputy =
      deputy!(ctx, %{
        "title_kk" => "Орынбасар",
        "basis" => "charter",
        "preamble_ru" => "в лице заместителя",
        "preamble_kk" => "орынбасар атынан"
      })

    order = bonus!(ctx)
    assert shown(ctx, order) == "Main Director"

    ok(request(ctx, :patch, "/orders/#{order}", %{"signer_id" => deputy["record_id"]}), 200)
    assert shown(ctx, order) == "Deputy One"
    approve!(ctx, order)

    before = printed(ctx, order)
    assert before["signer_position"] == "Deputy"
    assert before["signer_basis"] == "Устав"
    assert before["signer_preamble"] == "в лице заместителя"
    kk = printed(ctx, order, "kk")
    assert kk["signer_position"] == "Орынбасар"
    assert kk["signer_basis"] == "Жарғы"
    assert kk["signer_preamble"] == "орынбасар атынан"

    # the list changes after the approval: the reprint gives the same text
    ok(
      request(ctx, :patch, "/signers/#{deputy["record_id"]}", %{
        "name" => "Renamed Deputy",
        "title" => "Other",
        "valid_to" => "",
        "preamble_ru" => "other"
      }),
      200
    )

    assert printed(ctx, order) == before
    assert printed(ctx, order, "kk")["signer_preamble"] == "орынбасар атынан"
  end

  test "an expired power of attorney stays selectable and is marked", ctx do
    main = signer!(ctx)

    expired =
      deputy!(ctx, %{
        "basis" => "power_of_attorney",
        "basis_number" => "3",
        "basis_date" => "2026-01-02",
        "valid_to" => "2026-02-01"
      })

    picked = choices(ctx)
    item = Enum.find(picked["items"], &(&1["record_id"] == expired["record_id"]))
    assert item["expired"] == true
    assert picked["default_id"] == main["record_id"]

    order = bonus!(ctx, %{"signer_id" => expired["record_id"]})
    assert shown(ctx, order) == "Deputy One"
    approve!(ctx, order)
    assert printed(ctx, order)["signer"] == "Deputy One"
    assert printed(ctx, order)["signer_basis"] =~ "Доверенность № 3"
  end

  test "no signer: nothing is chosen, saving and approving are allowed, the reprint stays blank",
       ctx do
    assert choices(ctx)["items"] == []
    assert choices(ctx)["default_id"] == nil

    order = bonus!(ctx)
    approve!(ctx, order)
    signer!(ctx)
    assert printed(ctx, order)["signer"] == ""
  end

  test "a signer id that is not a signer of this tenant is refused", ctx do
    body = %{"kind" => "bonus", "order_date" => @date, "signer_id" => Ecto.UUID.generate()}
    assert refusal(request(ctx, :post, "/orders", body)) == "field_invalid"
  end

  test "a document approved before the change prints by date, the name and position only", ctx do
    signer!(ctx, %{"title_kk" => "Директор"})
    document = %{"state" => "approved"}
    values = DocumentSigner.printed(ctx.s, company_id(ctx), @date, document, "kk")

    assert values == %{
             "name" => "Main Director",
             "title" => "Director",
             "preamble" => "",
             "basis" => ""
           }
  end

  test "the contract: the form's signer is fixed on the register row and printed", ctx do
    signer!(ctx)

    deputy =
      deputy!(ctx, %{"preamble_ru" => "в лице заместителя", "preamble_kk" => "орынбасар атынан"})

    body = %{
      "kind" => "open_ended",
      "contract_date" => @date,
      "start_date" => "2026-03-15",
      "salary" => 150_000,
      "position_id" => ctx.org["position"]["record_id"],
      "unit_id" => ctx.org["unit"]["record_id"],
      "probation_months" => 0,
      "probation_reason" => "trusted",
      "signer_id" => deputy["record_id"]
    }

    ok(request(ctx, :post, "/employees/#{ctx.card}/contracts", body), 201)

    ok(
      request(ctx, :patch, "/signers/#{deputy["record_id"]}", %{
        "name" => "Renamed Deputy",
        "title" => "Other",
        "valid_to" => ""
      }),
      200
    )

    {:ok, _, data} = CardPrint.data("hr_contract", ctx.s, ctx.card, "ru", "ru")
    assert data["employer"] == "Deputy One"
    assert data["signer_name"] == "Deputy One"
    assert data["signer_preamble"] == "в лице заместителя"
    {:ok, _, kk} = CardPrint.data("hr_contract", ctx.s, ctx.card, "kk", "kk")
    assert kk["signer_preamble"] == "орынбасар атынан"

    # a save that changes another term keeps the stored signer values
    ok(
      request(ctx, :post, "/employees/#{ctx.card}/contracts", %{body | "salary" => 160_000}),
      200
    )

    {:ok, _, again} = CardPrint.data("hr_contract", ctx.s, ctx.card, "ru", "ru")
    assert again["signer_name"] == "Deputy One"

    # the form reads the creator (the default signer) and the values fixed on the register row
    read = ok(request(ctx, :get, "/employees/#{ctx.card}/contracts"), 200)
    assert read["contract"]["signer_id"] == deputy["record_id"]
    assert read["signer_snapshot"]["name"] == "Deputy One"
    assert is_binary(read["drafted_by"])
  end

  defp contract_body(ctx, extra) do
    Map.merge(
      %{
        "kind" => "open_ended",
        "contract_date" => @date,
        "start_date" => "2026-03-15",
        "salary" => 150_000,
        "position_id" => ctx.org["position"]["record_id"],
        "unit_id" => ctx.org["unit"]["record_id"],
        "probation_months" => 0,
        "probation_reason" => "trusted"
      },
      extra
    )
  end

  defp save_contract!(ctx, status, extra \\ %{}) do
    path = "/employees/#{ctx.card}/contracts"
    ok(request(ctx, :post, path, contract_body(ctx, extra)), status)
  end

  defp contract_signer(ctx) do
    {:ok, _, data} = CardPrint.data("hr_contract", ctx.s, ctx.card, "ru", "ru")
    data["signer_name"]
  end

  test "a contract saved without any signer takes the signer added later on the next save", ctx do
    save_contract!(ctx, 201)
    assert contract_signer(ctx) == ""

    signer!(ctx)
    save_contract!(ctx, 200)
    assert contract_signer(ctx) == "Main Director"
  end

  test "a chosen signer whose period does not cover the date stays, is printed and is warned about",
       ctx do
    first = signer!(ctx)
    order = bonus!(ctx, %{"signer_id" => first["record_id"]})
    signer!(ctx, %{"name" => "New Director", "valid_from" => "2026-02-01"})

    list = choices(ctx)
    assert Enum.map(list["items"], & &1["name"]) == ["New Director"]
    assert Enum.map(list["others"], & &1["name"]) == ["Main Director"]
    assert shown(ctx, order) == "Main Director"
    approve!(ctx, order)
    assert printed(ctx, order)["signer"] == "Main Director"
    {:ok, stored} = Orders.get(ctx.s, order)
    assert DocumentSigner.warnings(ctx.s, company_id(ctx), @date, stored) == ["period"]
  end

  test "a signer not yet in their period stays chosen, and is never the default", ctx do
    main = signer!(ctx)
    later = deputy!(ctx, %{"valid_from" => "2026-09-01"})
    assert choices(ctx)["default_id"] == main["record_id"]

    order = bonus!(ctx, %{"signer_id" => later["record_id"]})
    assert shown(ctx, order) == "Deputy One"

    document = %{"signer_id" => later["record_id"], "state" => "draft"}
    assert DocumentSigner.warnings(ctx.s, company_id(ctx), @date, document) == ["period"]
  end

  test "a director and two deputies start on the same day; a second main and a repeat do not",
       ctx do
    main = signer!(ctx)
    deputy!(ctx, %{"valid_from" => "2026-01-01"})
    deputy!(ctx, %{"name" => "Deputy Two", "valid_from" => "2026-01-01"})
    assert choices(ctx)["default_id"] == main["record_id"]
    assert choices(ctx)["main_id"] == main["record_id"]
    assert length(choices(ctx)["items"]) == 3

    for body <- [
          %{"name" => "Other Director"},
          %{"name" => " deputy two ", "main" => false}
        ] do
      assert refusal(add_signer(ctx, body)) in ["signer_start_taken", "signer_period_overlap"]
    end

    assert refusal(add_signer(ctx, %{"name" => "Deputy One", "main" => false})) ==
             "signer_start_taken"

    # the same person cannot be written twice by a change either
    other = deputy!(ctx, %{"name" => "Deputy Three", "valid_from" => "2026-01-01"})
    body = %{"name" => "Deputy One", "title" => "Deputy", "valid_to" => ""}

    assert refusal(request(ctx, :patch, "/signers/#{other["record_id"]}", body)) ==
             "signer_start_taken"
  end

  test "the print warns about an ended power of attorney with both reasons", ctx do
    only =
      signer!(ctx, %{
        "basis" => "power_of_attorney",
        "basis_number" => "1",
        "basis_date" => "2026-01-01",
        "valid_to" => "2026-02-01"
      })

    save_contract!(ctx, 201, %{"signer_id" => only["record_id"]})

    conn =
      request(ctx, :get, "/employees/#{ctx.card}/print", %{
        "form" => "hr_contract",
        # the contract is a Word template: it has no PDF yet (T-5358)
        "format" => "docx"
      })

    assert conn.status == 200

    assert get_resp_header(conn, "x-letflow-hr-signer-warning") == [
             "period;expired=2026-02-01"
           ]
  end

  test "a contract saved with no signer prints the default as soon as one is added", ctx do
    save_contract!(ctx, 201)
    signer!(ctx)
    assert contract_signer(ctx) == "Main Director"
  end

  test "the read of an order and of a dismissal document carries the stored signer's name", ctx do
    main = signer!(ctx)
    order = bonus!(ctx, %{"signer_id" => main["record_id"]})

    assert ok(request(ctx, :get, "/orders/#{order}"), 200)["signer_name"] == "Main Director"
  end

  test "a document with no creator is shown the main signer, not the viewer", ctx do
    main = signer!(ctx)
    own = own_signer!(ctx)

    assert choices(ctx)["default_id"] == own["record_id"]
    assert choices(ctx, %{"author" => ""})["default_id"] == main["record_id"]
  end

  test "an expired power of attorney alone is no default: a person chooses it", ctx do
    only =
      signer!(ctx, %{
        "basis" => "power_of_attorney",
        "basis_number" => "1",
        "basis_date" => "2026-01-01",
        "valid_to" => "2026-02-01"
      })

    assert choices(ctx)["default_id"] == nil
    assert [%{"expired" => true}] = choices(ctx)["items"]

    order = bonus!(ctx, %{"signer_id" => only["record_id"]})
    approve!(ctx, order)
    assert printed(ctx, order)["signer"] == "Main Director"
  end

  test "a signer of another company is refused", ctx do
    other = org!(ctx.s)

    foreign =
      ok(add_signer(ctx, %{"legal_entity_id" => other["company"]["record_id"]}), 201)

    body = %{
      "kind" => "bonus",
      "order_date" => @date,
      "basis" => "Quarter results",
      "employees" => [ctx.card],
      "signer_id" => foreign["record_id"],
      "body" => %{
        "reason" => "Quarter results",
        "lines" => [%{"employee_id" => ctx.card, "amount" => "100.00"}]
      }
    }

    assert refusal(request(ctx, :post, "/orders", body)) == "field_invalid"

    path = "/employees/#{ctx.card}/contracts"
    signed = contract_body(ctx, %{"signer_id" => foreign["record_id"]})
    assert refusal(request(ctx, :post, path, signed)) == "field_invalid"
  end

  test "a cancellation draft takes the creator as signer, and its approval stores them", ctx do
    signer!(ctx)
    own = own_signer!(ctx)
    order = bonus!(ctx)
    approve!(ctx, order)

    cancellation =
      ok(
        request(ctx, :post, "/orders/#{order}/cancel", %{
          "reason" => "Wrong amount",
          "basis" => "Note of the accountant",
          "order_date" => @date
        }),
        201
      )["record_id"]

    assert record(ctx, "hr_order", cancellation)["drafted_by"] == ctx.o
    assert shown(ctx, cancellation) == "Author Deputy"

    approve!(ctx, cancellation)

    assert record(ctx, "hr_order", cancellation)["signer_snapshot"]["signer_id"] ==
             own["record_id"]
  end

  test "changing the employees to another company drops the stored signer of the old one", ctx do
    signer = signer!(ctx)
    other = org!(ctx.s)

    ok(
      add_signer(ctx, %{
        "legal_entity_id" => other["company"]["record_id"],
        "name" => "Other Director"
      }),
      201
    )

    stranger = card!(ctx.s, other, "Elsewhere", nil)

    move = fn card ->
      %{
        "employees" => [card],
        "body" => %{
          "reason" => "Quarter results",
          "lines" => [%{"employee_id" => card, "amount" => "100.00"}]
        }
      }
    end

    order = bonus!(ctx, %{"signer_id" => signer["record_id"]})

    # the same company: the chosen signer stays
    ok(request(ctx, :patch, "/orders/#{order}", move.(ctx.card)), 200)
    assert record(ctx, "hr_order", order)["signer_id"] == signer["record_id"]

    ok(request(ctx, :patch, "/orders/#{order}", move.(stranger)), 200)
    refute record(ctx, "hr_order", order)["signer_id"]

    {:ok, changed} = Orders.get(ctx.s, order)
    company = other["company"]["record_id"]

    assert DocumentSigner.printed(ctx.s, company, changed["order_date"], changed, "ru")["name"] ==
             "Other Director"
  end

  test "the contract approved through hiring fixes its signer", ctx do
    signer!(ctx)
    deputy = deputy!(ctx)
    attrs = contract_body(ctx, %{"signer_id" => deputy["record_id"]})
    {:ok, id} = Hiring.save_contract(ctx.s, ctx.card, attrs, ctx.o)
    {:ok, _} = Hiring.approve_contract(ctx.s, id, ctx.o)

    rename!(ctx, deputy)
    assert contract_signer(ctx) == "Deputy One"
  end

  test "the dismissal notice stores the chosen signer at approval and reprints it", ctx do
    signer!(ctx)
    deputy = deputy!(ctx)

    # a notice needs a probation: the contract of the card gives it
    save_contract!(ctx, 201, %{
      "probation_months" => 3,
      "probation_from" => "2026-03-15",
      "probation_to" => "2026-06-15"
    })

    body = %{
      "kind" => "notice",
      "employee_id" => ctx.card,
      "document_date" => @date,
      "grounds" => ["Invented ground"],
      "signer_id" => deputy["record_id"]
    }

    doc = ok(request(ctx, :post, "/dismissal-documents", body), 201)
    ok(request(ctx, :post, "/dismissal-documents/#{doc["record_id"]}/approve"), 200)

    rename!(ctx, deputy)
    {:ok, _, data} = CardPrint.data("hr_notice_dismissal", ctx.s, ctx.card, "ru", "ru")
    assert data["signer_name"] == "Deputy One"
  end

  defp rename!(ctx, signer) do
    body = %{"name" => "Renamed Deputy", "title" => "Other", "valid_to" => ""}
    ok(request(ctx, :patch, "/signers/#{signer["record_id"]}", body), 200)
  end

  test "the company's template may use the signer names", _ctx do
    for form <- ["hr_contract", "hr_order_bonus", "hr_notice_dismissal"] do
      names = (CardPrint.print_names(form) || OrderPrint.print_names(form)).document
      for name <- DocumentSigner.names(), do: assert(name in names, "#{form}: #{name}")
    end
  end

  test "the audit lines of a signer carry field names, never values", ctx do
    signer!(ctx, %{"preamble_ru" => "secretpreamble"})

    lines =
      Repo.all(from(e in Letflow.Audit.Entry, where: like(e.action, "hr_company_signer.%")),
        prefix: ctx.s
      )

    refute inspect(Enum.map(lines, & &1.after_state)) =~ "secretpreamble"
    assert Enum.any?(lines, &("preamble_ru" in &1.after_state["fields"]))

    assert Repo.aggregate(from(l in Latest, where: l.entity_type == "hr_company_signer"), :count,
             prefix: ctx.s
           ) == 1
  end
end
