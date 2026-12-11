Code.require_file("../org/org_fixture.exs", __DIR__)

defmodule Letflow.Modules.Hr.CardsTest do
  @moduledoc """
  T-4406 (HR slice H1, build task B3; design `docs/bp/hr/h1-module-shell.md` 4.1, 4.2): the employee
  card, create, list and read through the three `:HrAccess` routes.

  Tests: C-1 create writes the org employee and the card, 201; C-2 the answer and a read carry the
  personnel number, unit and the card fields; C-3 a refusal of the org side (unknown unit, taken
  code) writes no card and no employee; C-4 field refusals (required, enum, IIN, dates, unknown key,
  size) write nothing; C-5 a repeated full name is a warning, not a refusal; C-6 list filters and
  paging; C-7 a caller without `:HrAccess` (the tenant administrator included) gets 403 and an
  unknown or foreign id is 404; C-8 another tenant never reads the card (INV-10); C-9 the audit line
  carries field names, never values; C-10 the generic read route hides the type.

  T-4434 (HR slice H3, build task B5) adds the tax-deduction ticks of the card: D-1 the nine ticks
  and the date of the statement are written and read back; D-2 a refusal (a tick that is not a
  boolean, a date that is not an ISO date, a date in the future, an unknown key, a body that is not
  a JSON object) writes nothing over the statement on the card;
  D-3 the body is the statement (a tick it does not carry is unticked, the date it does not carry is
  cleared); D-4 no `:HrAccess` is 403 and an unknown or foreign id is 404 (INV-10); D-5 the change
  log shows the ticks and the audit line carries their names, never their values; D-6 a dismissed
  card is read-only.

  `async: false`: tenant provisioning switches the sandbox to `:auto`. Invented people only (D-261).
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Audit
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.OrgFixture
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4406-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4406-b")

    on_exit(fn ->
      for t <- [a, b] do
        Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(x in SolutionPackArtefactBase, where: x.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^t.tenant_id))
      end
    end)

    for t <- [a, b] do
      {:ok, _} = EventTypes.seed!(t.schema_name)
      assert install(t.tenant_id, "org").status == 201
      assert install(t.tenant_id, "hr").status == 201
    end

    officer = user!(a.schema_name)
    body = %{"officers" => [officer.id], "reason" => "named"}
    assert hr(a, :put, "/officers", ["TENANT_ADMIN"], body).status == 200

    {:ok, a: a, b: b, officer: officer, unit: OrgFixture.unit_id!(a.schema_name, "U-A")}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4406 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4406-install-trace")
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

  defp hr(t, method, path, roles, body \\ %{}, user_id \\ Ecto.UUID.generate()) do
    conn(method, path)
    |> Map.put(:body_params, if(method == :get, do: %{}, else: body))
    |> Map.put(:query_string, if(method == :get, do: URI.encode_query(body), else: ""))
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4406-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp as_officer(ctx, method, path, body \\ %{}),
    do: hr(ctx.a, method, path, [], body, ctx.officer.id)

  defp json(conn), do: Letflow.ModuleConnCase.json(conn)

  defp attrs(ctx, extra \\ %{}) do
    Map.merge(
      %{
        "code" => "000#{System.unique_integer([:positive])}",
        "org_unit_id" => ctx.unit,
        "surname" => "Employeea",
        "name" => "Testov",
        "gender" => "male",
        "status" => "candidate"
      },
      extra
    )
  end

  defp count(t, type),
    do:
      Repo.aggregate(from(l in Latest, where: l.entity_type == ^type), :count,
        prefix: t.schema_name
      )

  test "C-1/C-2: create writes the org employee and the card; read returns both", ctx do
    body =
      attrs(ctx, %{"iin" => "000000000000", "birth_date" => "1990-01-31", "pensioner" => false})

    conn = as_officer(ctx, :post, "/employees", body)
    assert conn.status == 201, conn.resp_body
    card = json(conn)
    assert card["personnel_number"] == body["code"]
    assert card["org_unit_id"] == ctx.unit
    assert card["surname"] == "Employeea"
    assert card["warnings"] == []
    assert count(ctx.a, "hr_employee_card") == 1

    emp =
      Repo.one(from(l in Latest, where: l.entity_type == "org_employee"),
        prefix: ctx.a.schema_name
      )

    assert emp.field_values["full_name"] == "Employeea Testov"
    assert card["org_employee_id"] == emp.record_id

    read = as_officer(ctx, :get, "/employees/#{card["record_id"]}")
    assert read.status == 200
    assert json(read)["iin"] == "000000000000"
    assert json(read)["personnel_number"] == body["code"]
  end

  test "C-3: an org-side refusal writes no card and no employee", ctx do
    assert as_officer(
             ctx,
             :post,
             "/employees",
             attrs(ctx, %{"org_unit_id" => Ecto.UUID.generate()})
           ).status == 404

    assert as_officer(ctx, :post, "/employees", Map.delete(attrs(ctx), "org_unit_id")).status ==
             404

    first = attrs(ctx)
    assert as_officer(ctx, :post, "/employees", first).status == 201
    again = attrs(ctx, %{"code" => first["code"], "surname" => "Other"})
    assert as_officer(ctx, :post, "/employees", again).status in [409, 422]

    assert count(ctx.a, "hr_employee_card") == 1
    assert count(ctx.a, "org_employee") == 1
  end

  test "C-4: field refusals write nothing", ctx do
    long = String.duplicate("x", 1001)

    for extra <- [
          %{"surname" => ""},
          %{"name" => nil},
          %{"gender" => "other"},
          %{"status" => "gone"},
          %{"iin" => "12345678901"},
          %{"iin" => "1234567890123"},
          %{"iin" => "00000000000a"},
          %{"iin" => "000000000000\n"},
          %{"birth_date" => "2999-01-01"},
          %{"birth_date" => "not-a-date"},
          %{"birth_date" => "1990-01-01", "id_doc_issue_date" => "1989-12-31"},
          %{"pensioner" => "yes"},
          %{"residence_address" => long},
          %{"unknown_key" => "x"}
        ] do
      assert as_officer(ctx, :post, "/employees", attrs(ctx, extra)).status == 422, inspect(extra)
    end

    assert count(ctx.a, "hr_employee_card") == 0
    assert count(ctx.a, "org_employee") == 0
  end

  test "C-5: the same full name is a warning, not a refusal", ctx do
    assert json(as_officer(ctx, :post, "/employees", attrs(ctx)))["warnings"] == []
    conn = as_officer(ctx, :post, "/employees", attrs(ctx))
    assert conn.status == 201
    assert json(conn)["warnings"] == ["same_full_name"]
    other = as_officer(ctx, :post, "/employees", attrs(ctx, %{"name" => "Another"}))
    assert json(other)["warnings"] == []
  end

  test "C-6: list filters and pages", ctx do
    codes =
      for n <- 1..3 do
        a = attrs(ctx, %{"surname" => "Sur#{n}", "iin" => String.pad_leading("#{n}", 12, "0")})
        assert as_officer(ctx, :post, "/employees", a).status == 201
        a["code"]
      end

    all = json(as_officer(ctx, :get, "/employees"))
    assert length(all["items"]) == 3
    assert all["next_cursor"] == nil

    page1 = json(as_officer(ctx, :get, "/employees", %{"limit" => "2"}))
    assert length(page1["items"]) == 2

    page2 =
      json(
        as_officer(ctx, :get, "/employees", %{"limit" => "2", "cursor" => page1["next_cursor"]})
      )

    assert length(page2["items"]) == 1
    ids = Enum.map(page1["items"] ++ page2["items"], & &1["record_id"])
    assert length(Enum.uniq(ids)) == 3

    assert [%{"surname" => "Sur2"}] =
             json(as_officer(ctx, :get, "/employees", %{"surname" => "Sur2"}))["items"]

    assert [%{"surname" => "Sur3"}] =
             json(as_officer(ctx, :get, "/employees", %{"iin" => "000000000003"}))["items"]

    assert [%{"surname" => "Sur1"}] =
             json(as_officer(ctx, :get, "/employees", %{"code" => hd(codes)}))["items"]

    assert json(as_officer(ctx, :get, "/employees", %{"code" => "no-such"}))["items"] == []

    for bad <- [%{"limit" => "0"}, %{"limit" => "x"}, %{"cursor" => "nope"}] do
      assert as_officer(ctx, :get, "/employees", bad).status == 422, inspect(bad)
    end
  end

  test "C-7: no HrAccess is 403; an unknown id is 404", ctx do
    id = json(as_officer(ctx, :post, "/employees", attrs(ctx)))["record_id"]

    for roles <- [[], ["TENANT_ADMIN"], ["TENANT_AUDITOR"]] do
      assert hr(ctx.a, :get, "/employees", roles).status == 403, inspect(roles)
      assert hr(ctx.a, :post, "/employees", roles, attrs(ctx)).status == 403, inspect(roles)
      assert hr(ctx.a, :get, "/employees/#{id}", roles).status == 403, inspect(roles)
    end

    assert count(ctx.a, "hr_employee_card") == 1
    assert as_officer(ctx, :get, "/employees/#{Ecto.UUID.generate()}").status == 404
    assert as_officer(ctx, :get, "/employees/not-a-uuid").status == 404
  end

  test "C-8: another tenant never reads the card (INV-10)", ctx do
    id = json(as_officer(ctx, :post, "/employees", attrs(ctx)))["record_id"]
    other = user!(ctx.b.schema_name)
    body = %{"officers" => [other.id], "reason" => "named"}
    assert hr(ctx.b, :put, "/officers", ["TENANT_ADMIN"], body).status == 200

    assert hr(ctx.b, :get, "/employees/#{id}", [], %{}, other.id).status == 404
    assert json(hr(ctx.b, :get, "/employees", [], %{}, other.id))["items"] == []
    # the officer of tenant A holds nothing in tenant B
    assert hr(ctx.b, :get, "/employees", [], %{}, ctx.officer.id).status == 403
    # a tenant_id in the body is never read
    conn =
      hr(
        ctx.b,
        :post,
        "/employees",
        [],
        Map.put(attrs(ctx), "tenant_id", ctx.a.tenant_id),
        other.id
      )

    assert conn.status in [404, 422]
    assert count(ctx.a, "hr_employee_card") == 1
  end

  test "C-9: the audit line carries field names, never values", ctx do
    body = attrs(ctx, %{"residence_address" => "Invented Street 1"})
    assert as_officer(ctx, :post, "/employees", body).status == 201

    {:ok, %{items: items}} =
      Audit.list_entries(%{
        prefix: ctx.a.schema_name,
        page_size: 100,
        resource_type: "hr_employee_card"
      })

    assert [entry] = items
    assert entry.action == "hr_employee_card.created"
    assert "residence_address" in entry.after_state["fields"]
    refute inspect(entry) =~ "Invented Street"
    refute inspect(entry) =~ "Employeea"
  end

  test "C-10: the generic read route hides the card type", ctx do
    assert as_officer(ctx, :post, "/employees", attrs(ctx)).status == 201

    assert {:ok, :denied} =
             Letflow.Entities.TypeAccess.authorized?(
               Ecto.UUID.generate(),
               "hr_employee_card",
               ctx.a.schema_name
             )
  end

  # --- T-4434 (HR slice H3, build task B5): the tax-deduction ticks on the card ---------------

  defp card(ctx), do: json(as_officer(ctx, :post, "/employees", attrs(ctx)))["record_id"]

  defp statement_fields do
    Enum.sort(~w(tax_deduction_1 tax_deduction_2 tax_deduction_3 tax_deduction_4 tax_deduction_5
         tax_deduction_6 tax_deduction_7 tax_deduction_8 tax_deduction_9
         tax_deduction_statement_date))
  end

  defp history(ctx, id) do
    {:ok, rows} =
      Letflow.Entities.RecordHistory.events_page(
        ctx.a.schema_name,
        "hr_employee_card",
        id,
        nil,
        50
      )

    rows
  end

  test "D-1: the ticks and the date of the statement are written on the card", ctx do
    id = card(ctx)

    body = %{
      "tax_deduction_1" => true,
      "tax_deduction_5" => true,
      "tax_deduction_9" => false,
      "tax_deduction_statement_date" => "2026-12-01"
    }

    conn = as_officer(ctx, :put, "/employees/#{id}/deductions", body)
    assert conn.status == 200, conn.resp_body
    card = json(conn)

    assert card["tax_deduction_1"] == true
    assert card["tax_deduction_5"] == true
    assert card["tax_deduction_9"] == false
    assert card["tax_deduction_statement_date"] == "2026-12-01"

    # the rest of the card survives the write
    assert card["surname"] == "Employeea"
    assert is_binary(card["personnel_number"])

    # the read route answers the same
    read = json(as_officer(ctx, :get, "/employees/#{id}"))
    assert read["tax_deduction_1"] == true
    assert read["tax_deduction_statement_date"] == "2026-12-01"

    # the same body writes nothing the second time (no new version of the card)
    versions = length(history(ctx, id))
    assert as_officer(ctx, :put, "/employees/#{id}/deductions", body).status == 200
    assert length(history(ctx, id)) == versions
  end

  test "D-2: a refusal writes nothing", ctx do
    id = card(ctx)

    # a statement is on the card before the refusals, so a refusal that half-wrote something
    # would show
    assert as_officer(ctx, :put, "/employees/#{id}/deductions", %{
             "tax_deduction_1" => true,
             "tax_deduction_statement_date" => "2026-12-01"
           }).status == 200

    for body <- [
          %{"tax_deduction_1" => "yes"},
          %{"tax_deduction_1" => nil},
          %{"tax_deduction_1" => 1},
          %{"tax_deduction_statement_date" => "not-a-date"},
          %{"tax_deduction_statement_date" => "2999-01-01"},
          %{"tax_deduction_statement_date" => 20_261_201},
          %{"unknown_key" => true},
          # a body that is not a JSON object arrives as %{"_json" => ...} (Plug.Parsers)
          %{"_json" => [1]}
        ] do
      conn = as_officer(ctx, :put, "/employees/#{id}/deductions", body)
      assert conn.status == 422, inspect(body)
    end

    # the statement is untouched by the refusals
    card = json(as_officer(ctx, :get, "/employees/#{id}"))
    assert card["tax_deduction_1"] == true
    assert card["tax_deduction_statement_date"] == "2026-12-01"
  end

  test "D-3: the body is the statement: a tick it does not carry is unticked", ctx do
    id = card(ctx)

    assert as_officer(ctx, :put, "/employees/#{id}/deductions", %{
             "tax_deduction_2" => true,
             "tax_deduction_statement_date" => "2026-12-01"
           }).status == 200

    card =
      json(as_officer(ctx, :put, "/employees/#{id}/deductions", %{"tax_deduction_2" => false}))

    assert card["tax_deduction_2"] == false
    refute Map.has_key?(card, "tax_deduction_statement_date")
  end

  test "D-4: no HrAccess is 403; an unknown or a foreign id is 404", ctx do
    id = card(ctx)
    body = %{"tax_deduction_1" => true}

    for roles <- [[], ["TENANT_ADMIN"], ["TENANT_AUDITOR"]] do
      assert hr(ctx.a, :put, "/employees/#{id}/deductions", roles, body).status == 403,
             inspect(roles)
    end

    assert as_officer(ctx, :put, "/employees/#{Ecto.UUID.generate()}/deductions", body).status ==
             404

    assert as_officer(ctx, :put, "/employees/not-a-uuid/deductions", body).status == 404

    # another tenant never writes the card (INV-10)
    other = user!(ctx.b.schema_name)
    named = %{"officers" => [other.id], "reason" => "named"}
    assert hr(ctx.b, :put, "/officers", ["TENANT_ADMIN"], named).status == 200
    assert hr(ctx.b, :put, "/employees/#{id}/deductions", [], body, other.id).status == 404

    refute Map.has_key?(json(as_officer(ctx, :get, "/employees/#{id}")), "tax_deduction_1")
  end

  test "D-5: the change log shows the ticks; the audit line carries their names only", ctx do
    id = card(ctx)

    assert as_officer(ctx, :put, "/employees/#{id}/deductions", %{
             "tax_deduction_3" => true,
             "tax_deduction_7" => true
           }).status == 200

    rows = history(ctx, id)

    updated = Enum.find(rows, &(&1.event_type == "ENTITY_RECORD_UPDATED"))
    assert updated.payload["field_values"]["tax_deduction_3"] == true
    assert updated.payload["field_values"]["tax_deduction_7"] == true
    assert updated.actor_id == ctx.officer.id

    {:ok, %{items: items}} =
      Audit.list_entries(%{
        prefix: ctx.a.schema_name,
        page_size: 100,
        resource_type: "hr_employee_card"
      })

    entry = Enum.find(items, &(&1.action == "hr_employee_card.deductions_changed"))

    # the line names the fields of the statement and carries no value (the ticks are personal
    # data and stay out of the tenant-wide audit chain)
    assert entry.after_state == %{"fields" => statement_fields()}
    assert entry.resource_id == id
  end

  test "D-6: a dismissed card is read-only", ctx do
    id =
      json(as_officer(ctx, :post, "/employees", attrs(ctx, %{"status" => "dismissed"})))[
        "record_id"
      ]

    conn = as_officer(ctx, :put, "/employees/#{id}/deductions", %{"tax_deduction_1" => true})
    assert conn.status == 422, conn.resp_body

    refute Map.has_key?(json(as_officer(ctx, :get, "/employees/#{id}")), "tax_deduction_1")
  end
end
