defmodule Letflow.Modules.Hr.RegistersTest do
  @moduledoc """
  T-4441 (HR slice H3, build task B10; design `docs/bp/hr/h3-hiring.md` 4 and 7; BP-HR-34): the two
  registers of the hiring -- the contract register and the assignment register.

  Tests: R-1 the contract register lists the rows of the tenant with the number of the contract, the
  date, the employee, the kind, the dates of the work and the state; R-2 the assignment register
  lists the rows with the employee, the unit, the position and the dates (`to_date` empty while the
  employee works); R-3 the period filter narrows the rows of both registers; R-4 a filter that is
  not a date is 422 `field_invalid` and writes nothing; R-5 a caller without the HR access is 403;
  R-6 the tenant B sees nothing of the tenant A (INV-1).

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
  alias Letflow.Entities.Records
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4441-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4441-b")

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
    grant!(a.schema_name, :TASK_WORKER, ["HrAccess"], officer.id)
    holds_role!(officer.id, ["TASK_WORKER"])

    officer_b = user!(b.schema_name)
    grant!(b.schema_name, :TASK_WORKER, ["HrAccess"], officer_b.id)
    holds_role!(officer_b.id, ["TASK_WORKER"])

    # A caller with no grant at all: the HR permission is in no catch-all (T-4555).
    stranger = user!(a.schema_name).id
    holds_role!(stranger, ["TENANT_ADMIN"])

    {:ok, a: a, b: b, o: officer.id, ob: officer_b.id, stranger: stranger}
  end

  # R-1: the contract register of the tenant.
  test "the contract register lists the row of the approved contract with its number and its names",
       %{
         a: a,
         o: o
       } do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)
    contract!(a.schema_name, card, org)

    conn = hr_call(a, :get, "/registers/contracts", o)
    assert conn.status == 200, conn.resp_body
    body = body_of(conn)

    assert body["truncated"] == false
    assert [%{"record_id" => _} = row] = body["items"]
    assert row["number"] == "01"
    assert row["contract_date"] == "2026-03-01"
    assert row["employee"] == "Testov Invented"
    assert row["kind"] == "open_ended"
    assert row["start_date"] == "2026-03-15"
    assert row["end_date"] == nil
    assert row["state"] == "valid"
  end

  # REQ-941 part 2: the answer carries the term columns of the row; a row with none keeps them nil.
  test "T4 the contract register row carries the term columns, nil when it has none",
       %{a: a, o: o} do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)
    contract!(a.schema_name, card, org)

    row = hr_call(a, :get, "/registers/contracts", o) |> body_of() |> Map.fetch!("items") |> hd()

    for key <- ~w(position_id unit_id salary probation_months probation_from probation_to
                  probation_reason work_place source) do
      assert Map.has_key?(row, key), key
      assert row[key] == nil
    end
  end

  test "T4b a row written with terms answers each term under its own key", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)
    contract = contract!(a.schema_name, card, org)

    put!(a.schema_name, "hr_contract_register", %{
      "contract_id" => contract,
      "contract_date" => "2026-04-01",
      "employee_id" => card,
      "kind" => "open_ended",
      "start_date" => "2026-04-15",
      "state" => "valid",
      "position_id" => org["position"]["record_id"],
      "unit_id" => org["unit"]["record_id"],
      "salary" => 200_000,
      "probation_months" => 3,
      "probation_from" => "2026-04-15",
      "probation_to" => "2026-07-15",
      "work_place" => "Astana",
      "source" => "card"
    })

    items = hr_call(a, :get, "/registers/contracts", o) |> body_of() |> Map.fetch!("items")
    row = Enum.find(items, &(&1["contract_date"] == "2026-04-01"))

    assert row["position_id"] == org["position"]["record_id"]
    assert row["unit_id"] == org["unit"]["record_id"]
    assert to_string(row["salary"]) =~ "200000"
    assert row["probation_months"] == 3
    assert row["probation_from"] == "2026-04-15"
    assert row["probation_to"] == "2026-07-15"
    assert row["work_place"] == "Astana"
    assert row["source"] == "card"
  end

  # T3 (REQ-941 part 1): a row opened from the card has no opening order.
  test "T3 an assignment row with no opening order is accepted and read", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)

    put!(a.schema_name, "hr_assignment", %{
      "employee_id" => card,
      "unit_id" => org["unit"]["record_id"],
      "position_id" => org["position"]["record_id"],
      "from_date" => "2026-03-15"
    })

    conn = hr_call(a, :get, "/registers/assignments", o)
    assert conn.status == 200, conn.resp_body
    assert [%{"opening_order_id" => nil, "position" => "Engineer"}] = body_of(conn)["items"]
  end

  # R-2: the assignment register of the tenant.
  test "the assignment register lists the row of the assignment with its unit and its position",
       %{
         a: a,
         o: o
       } do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)

    put!(a.schema_name, "hr_assignment", %{
      "employee_id" => card,
      "unit_id" => org["unit"]["record_id"],
      "position_id" => org["position"]["record_id"],
      "from_date" => "2026-03-15",
      "opening_order_id" => Ecto.UUID.generate()
    })

    conn = hr_call(a, :get, "/registers/assignments", o)
    assert conn.status == 200, conn.resp_body
    body = body_of(conn)

    assert body["truncated"] == false
    assert [%{"record_id" => _} = row] = body["items"]
    assert row["employee"] == "Testov Invented"
    assert row["unit"] == "Unit"
    assert row["position"] == "Engineer"
    assert row["from_date"] == "2026-03-15"
    assert row["to_date"] == nil
  end

  # R-3: the period filter narrows the rows of both registers.
  test "the period filter narrows the rows of the registers", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)
    contract!(a.schema_name, card, org, "2026-03-01")
    contract!(a.schema_name, card, org, "2025-01-05")

    conn = hr_call(a, :get, "/registers/contracts", o, %{}, %{"from" => "2026-01-01"})
    assert conn.status == 200, conn.resp_body
    body = body_of(conn)
    assert length(body["items"]) == 1
    assert hd(body["items"])["contract_date"] == "2026-03-01"

    conn = hr_call(a, :get, "/registers/contracts", o, %{}, %{"to" => "2025-12-31"})
    assert conn.status == 200, conn.resp_body
    body = body_of(conn)
    assert length(body["items"]) == 1
    assert hd(body["items"])["contract_date"] == "2025-01-05"

    # An assignment that began before the period is in it: the period of the assignment overlaps it.
    put!(a.schema_name, "hr_assignment", %{
      "employee_id" => card,
      "unit_id" => org["unit"]["record_id"],
      "position_id" => org["position"]["record_id"],
      "from_date" => "2026-01-20",
      "opening_order_id" => Ecto.UUID.generate()
    })

    conn = hr_call(a, :get, "/registers/assignments", o, %{}, %{"from" => "2026-02-01"})
    assert conn.status == 200, conn.resp_body
    assert length(body_of(conn)["items"]) == 1

    conn = hr_call(a, :get, "/registers/assignments", o, %{}, %{"to" => "2026-01-01"})
    assert conn.status == 200, conn.resp_body
    assert body_of(conn)["items"] == []
  end

  test "a closed assignment is in a period only while it lasted", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)

    for {from_date, to_date} <- [{"2025-06-01", "2025-12-15"}, {"2025-09-01", "2026-02-10"}] do
      put!(a.schema_name, "hr_assignment", %{
        "employee_id" => card,
        "unit_id" => org["unit"]["record_id"],
        "position_id" => org["position"]["record_id"],
        "from_date" => from_date,
        "to_date" => to_date,
        "opening_order_id" => Ecto.UUID.generate()
      })
    end

    conn = hr_call(a, :get, "/registers/assignments", o, %{}, %{"from" => "2026-02-01"})
    assert conn.status == 200, conn.resp_body
    assert Enum.map(body_of(conn)["items"], & &1["to_date"]) == ["2026-02-10"]

    conn = hr_call(a, :get, "/registers/assignments", o, %{}, %{"from" => "2026-02-11"})
    assert conn.status == 200, conn.resp_body
    assert body_of(conn)["items"] == []
  end

  # R-4: a filter that is not a date.
  test "a filter that is not a date is refused with 422 field_invalid", %{a: a, o: o} do
    conn = hr_call(a, :get, "/registers/contracts", o, %{}, %{"from" => "yesterday"})
    assert conn.status == 422, conn.resp_body
    assert body_of(conn)["detail"] == "field_invalid"

    conn = hr_call(a, :get, "/registers/assignments", o, %{}, %{"to" => "2026-13-40"})
    assert conn.status == 422, conn.resp_body
    assert body_of(conn)["detail"] == "field_invalid"
  end

  # R-5: a caller without the HR access.
  test "a caller without the HR access is refused", %{a: a, stranger: stranger} do
    conn = hr_call(a, :get, "/registers/contracts", stranger)
    assert conn.status == 403, conn.resp_body

    conn = hr_call(a, :get, "/registers/assignments", stranger)
    assert conn.status == 403, conn.resp_body
  end

  # R-6: the isolation of the tenant (INV-1).
  test "the tenant B sees no row of the tenant A", %{a: a, b: b, ob: ob} do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)
    contract!(a.schema_name, card, org)

    conn = hr_call(b, :get, "/registers/contracts", ob)
    assert conn.status == 200, conn.resp_body
    assert body_of(conn)["items"] == []
  end

  # --- the fixtures ---------------------------------------------------------------------------

  defp grant!(schema, role, permissions, actor_id) do
    {:ok, _} = TenantGrants.put_role(schema, role, permissions, %{user_id: actor_id})
  end

  # `:persistent_term`, not the process dictionary: a route can be called from a `Task`.
  defp holds_role!(user_id, roles) do
    :persistent_term.put({__MODULE__, user_id}, roles)
    on_exit(fn -> :persistent_term.erase({__MODULE__, user_id}) end)
  end

  defp roles_of(user_id), do: :persistent_term.get({__MODULE__, user_id}, ["TENANT_ADMIN"])

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4441 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4441-install-trace")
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

  # An invented card of the HR module (its org employee is a real record: the card points at it).
  defp card!(schema, org) do
    put!(schema, "hr_employee_card", %{
      "org_employee_id" => org["employee"]["record_id"],
      "surname" => "Testov",
      "name" => "Invented",
      "gender" => "male",
      "status" => "working"
    })
  end

  # An invented org structure: a company, a site, a unit, a position and an employee.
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
        %{"code" => "S#{n}", "name" => "Site", "legal_entity_id" => company["record_id"]},
        o.()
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
        o.()
      )

    {:ok, position} =
      Org.create_position(
        schema,
        %{"code" => "P#{n}", "name" => "Engineer", "org_unit_id" => unit["record_id"]},
        o.()
      )

    {:ok, employee} =
      Org.create_employee(
        schema,
        %{
          "code" => "E#{n}",
          "full_name" => "Invented Person #{n}",
          "org_unit_id" => unit["record_id"]
        },
        o.()
      )

    %{
      "company" => company,
      "unit" => unit,
      "position" => position,
      "employee" => employee
    }
  end

  # The contract of the card and its register row (the platform allocates the number of the row).
  defp contract!(schema, card, org, date \\ "2026-03-01") do
    contract =
      put!(schema, "hr_contract", %{
        "employee_id" => card,
        "contract_date" => date,
        "kind" => "open_ended",
        "start_date" => "2026-03-15",
        "position_id" => org["position"]["record_id"],
        "unit_id" => org["unit"]["record_id"],
        "work_place" => "Almaty",
        "salary" => 150_000,
        "state" => "approved"
      })

    put!(schema, "hr_contract_register", %{
      "contract_id" => contract,
      "contract_date" => date,
      "employee_id" => card,
      "kind" => "open_ended",
      "start_date" => "2026-03-15",
      "state" => "valid"
    })

    contract
  end

  # An invented record of the HR module (the generic routes refuse the managed types).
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

  defp hr_call(t, method, path, user_id, body \\ %{}, query \\ %{}) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> Map.put(:query_params, query)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles_of(user_id)})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4441-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)
end
