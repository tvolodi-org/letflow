defmodule Letflow.Modules.Hr.ContractFormTest do
  @moduledoc """
  REQ-941 part 2 (SR-21, BP-HR-32, BP-HR-34): `GET` and `POST /employees/:id/contracts`.

  Tests C1 to C11 of the task: create, re-save, completion, contract_already_posted, an open row that
  names an order, refusals, the hiring order after the form, crafted keys, cross-company, the permission
  matrix and the read.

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

  @form %{
    "kind" => "open_ended",
    "contract_date" => "2026-03-01",
    "start_date" => "2026-03-15",
    "salary" => 150_000,
    "work_place" => "Almaty",
    "probation_months" => 0,
    "probation_reason" => "trusted"
  }

  defp form(org, extra \\ %{}) do
    Map.merge(
      Map.merge(@form, %{
        "position_id" => org["position"]["record_id"],
        "unit_id" => org["unit"]["record_id"]
      }),
      extra
    )
  end

  @probation %{
    "probation_months" => 3,
    "probation_reason" => nil,
    "probation_from" => "2026-03-15",
    "probation_to" => "2026-06-15"
  }

  defp rows(schema, type) do
    q =
      from(r in Letflow.Entities.Record.Latest,
        where: r.entity_type == ^type and not r.deleted,
        select: %{id: r.record_id, fv: r.field_values}
      )

    Repo.all(q, prefix: schema)
  end

  defp audits(schema) do
    Repo.all(
      from(e in Letflow.Audit.Entry, where: like(e.action, "hr_contract_register.%"), select: e),
      prefix: schema
    )
  end

  defp card_fv(schema, id) do
    {:ok, c} = Letflow.Modules.ReadApi.lookup(schema, id, ["hr_employee_card"])
    c
  end

  defp candidate!(schema, org) do
    put!(schema, "hr_employee_card", %{
      "org_employee_id" => org["employee"]["record_id"],
      "surname" => "Testov",
      "name" => "Invented",
      "gender" => "male",
      "status" => "candidate"
    })
  end

  defp post(a, card, user, body),
    do: hr_call(a, :post, "/employees/#{card}/contracts", user, body)

  test "C1 create: one contract, one register row, one open assignment, card working, one audit",
       %{a: a, o: o} do
    org = org!(a.schema_name)
    card = candidate!(a.schema_name, org)

    conn = post(a, card, o, form(org, @probation))
    assert conn.status == 201, conn.resp_body
    body = body_of(conn)
    assert body["number"] == "01"
    assert body["state"] == "valid"

    assert [%{fv: fv}] = rows(a.schema_name, "hr_contract_register")
    assert fv["source"] == "card"
    assert fv["position_id"] == org["position"]["record_id"]
    assert fv["probation_to"] == "2026-06-15"
    assert [_] = rows(a.schema_name, "hr_contract")

    assert [%{fv: asg}] = rows(a.schema_name, "hr_assignment")
    assert asg["employee_id"] == card
    assert asg["from_date"] == "2026-03-15"
    refute Map.get(asg, "opening_order_id")

    c = card_fv(a.schema_name, card)
    assert c["status"] == "working"
    assert c["probation_end_date"] == "2026-06-15"

    assert [%{action: "hr_contract_register.created"} = line] = audits(a.schema_name)
    fields = line.after_state["fields"]
    assert "position_id" in fields and "salary" in fields
    refute "created" in fields
    refute Enum.any?(fields, &(&1 == "2026-06-15" or &1 == org["position"]["record_id"]))
  end

  test "C2 re-save: same ids and no audit; a changed position rewrites, one audit", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = candidate!(a.schema_name, org)
    first = post(a, card, o, form(org, @probation)) |> body_of()

    conn = post(a, card, o, form(org, @probation))
    assert conn.status == 200, conn.resp_body
    again = body_of(conn)
    assert again["number"] == first["number"]
    assert again["register_row_id"] == first["register_row_id"]
    assert length(audits(a.schema_name)) == 1

    {:ok, other} =
      Org.create_position(
        a.schema_name,
        %{
          "code" => "PX#{System.unique_integer([:positive])}",
          "name" => "Lead",
          "org_unit_id" => org["unit"]["record_id"]
        },
        %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}
      )

    changed = form(org, Map.put(@probation, "position_id", other["record_id"]))
    conn = post(a, card, o, changed)
    assert conn.status == 200, conn.resp_body
    assert [%{fv: fv}] = rows(a.schema_name, "hr_contract_register")
    assert fv["position_id"] == other["record_id"]
    assert [%{fv: asg}] = rows(a.schema_name, "hr_assignment")
    assert asg["position_id"] == other["record_id"]

    assert [_, %{action: "hr_contract_register.updated"} = upd] =
             Enum.sort_by(audits(a.schema_name), & &1.action)
             |> Enum.sort_by(&(&1.action != "hr_contract_register.created"))

    assert upd.after_state["fields"] == ["position_id"]

    # a re-save without probation clears the probation end date of the card
    conn = post(a, card, o, form(org, %{"position_id" => other["record_id"]}))
    assert conn.status == 200, conn.resp_body
    refute card_fv(a.schema_name, card)["probation_end_date"]
  end

  test "C3 completion of a row posted before the terms existed", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = candidate!(a.schema_name, org)

    cid =
      put!(a.schema_name, "hr_contract", %{
        "employee_id" => card,
        "contract_date" => "2026-03-01",
        "kind" => "open_ended",
        "start_date" => "2026-03-15",
        "position_id" => org["position"]["record_id"],
        "unit_id" => org["unit"]["record_id"],
        "salary" => 150_000,
        "state" => "approved"
      })

    old =
      put!(a.schema_name, "hr_contract_register", %{
        "contract_id" => cid,
        "contract_date" => "2026-03-01",
        "employee_id" => card,
        "kind" => "open_ended",
        "start_date" => "2026-03-15",
        "state" => "valid"
      })

    conn = post(a, card, o, form(org))
    assert conn.status == 200, conn.resp_body
    assert body_of(conn)["register_row_id"] == old
    assert body_of(conn)["number"] == "01"
    assert [%{fv: fv}] = rows(a.schema_name, "hr_contract_register")
    assert fv["source"] == "card"
    assert fv["work_place"] == "Almaty"
    assert [%{action: "hr_contract_register.updated"}] = audits(a.schema_name)
    assert post(a, card, o, form(org)).status == 200
    assert length(audits(a.schema_name)) == 1
  end

  test "C4 a hiring row with terms is refused and nothing is written", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = candidate!(a.schema_name, org)
    assert post(a, card, o, form(org)).status == 201

    [%{id: rid, fv: fv}] = rows(a.schema_name, "hr_contract_register")

    {:ok, _} =
      Records.update_record(
        %{
          entity_type: "hr_contract_register",
          record_id: rid,
          field_values: Map.put(fv, "source", "hiring"),
          actor_id: Ecto.UUID.generate(),
          idempotency_key: Ecto.UUID.generate()
        },
        a.schema_name,
        ManagedTypes.owner_for!(Hr)
      )

    docs_before = rows(a.schema_name, "hr_contract")
    series_before = series_state(a.schema_name)

    conn = post(a, card, o, form(org, %{"work_place" => "Astana"}))
    assert conn.status == 422
    assert conn.resp_body =~ "contract_already_posted"
    assert rows(a.schema_name, "hr_contract") == docs_before
    assert series_state(a.schema_name) == series_before
    assert [%{fv: %{"work_place" => "Almaty"}}] = rows(a.schema_name, "hr_contract_register")
    assert length(audits(a.schema_name)) == 1
  end

  test "C5 an open assignment that names an order is not touched", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = candidate!(a.schema_name, org)

    asg =
      put!(a.schema_name, "hr_assignment", %{
        "employee_id" => card,
        "unit_id" => org["unit"]["record_id"],
        "position_id" => org["position"]["record_id"],
        "from_date" => "2026-01-01",
        "opening_order_id" => Ecto.UUID.generate()
      })

    assert post(a, card, o, form(org)).status == 201

    assert [%{id: ^asg, fv: %{"from_date" => "2026-01-01"}}] =
             rows(a.schema_name, "hr_assignment")

    # Handoff record: this route does not touch the dismissal (dismissal.ex is unchanged); the open row
    # keeps its opening order and no second row opens.
    assert length(rows(a.schema_name, "hr_assignment")) == 1
  end

  test "C6 refusals write nothing", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = candidate!(a.schema_name, org)

    assert post(a, Ecto.UUID.generate(), o, form(org)).status == 404

    bad = [
      {Map.delete(form(org), "salary"), "salary"},
      {form(org, %{"end_date" => "2027-01-01"}), "end_date"},
      {form(org, %{"kind" => "fixed_term", "end_date" => "2026-01-01"}), "end_date"},
      {form(org, %{"salary" => 0}), "salary"},
      {form(org, %{"probation_reason" => ""}), "probation_reason"},
      {form(org, %{"probation_from" => "2026-06-15", "probation_to" => "2026-03-15"}),
       "probation_from"},
      {form(
         org,
         Map.merge(@probation, %{"probation_from" => "2026-06-15", "probation_to" => "2026-03-15"})
       ), "probation_to"}
    ]

    for {body, want} <- bad do
      conn = post(a, card, o, body)
      assert conn.status == 422, "#{inspect(body)} #{conn.resp_body}"
      assert %{"reason" => "field_invalid", "field" => field} = named(conn)
      assert field == want, inspect(body)
    end

    assert rows(a.schema_name, "hr_contract") == []
    assert rows(a.schema_name, "hr_contract_register") == []
    assert rows(a.schema_name, "hr_assignment") == []
    assert card_fv(a.schema_name, card)["status"] == "candidate"

    org2 = org!(a.schema_name)

    dismissed =
      put!(a.schema_name, "hr_employee_card", %{
        "org_employee_id" => org2["employee"]["record_id"],
        "surname" => "D",
        "name" => "D",
        "gender" => "male",
        "status" => "dismissed"
      })

    conn = post(a, dismissed, o, form(org))
    assert conn.status == 422
    assert conn.resp_body =~ "card_read_only"

    org3 = org!(a.schema_name)

    archived =
      put!(a.schema_name, "hr_employee_card", %{
        "org_employee_id" => org3["employee"]["record_id"],
        "surname" => "A",
        "name" => "A",
        "gender" => "male",
        "status" => "working",
        "archived" => true
      })

    conn = post(a, archived, o, form(org))
    assert conn.status == 422
    assert conn.resp_body =~ "card_read_only"
    assert rows(a.schema_name, "hr_contract") == []
  end

  test "C7 a hiring order after the card form is refused", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = candidate!(a.schema_name, org)
    assert post(a, card, o, form(org)).status == 201

    cid = hd(rows(a.schema_name, "hr_contract")).id
    order = %{"employees" => [card], "body" => %{"contract_id" => cid}}
    ctx = %{prefix: a.schema_name, actor_id: o}

    assert {:error, :already_working} =
             Letflow.Modules.Hr.Hiring.post(
               Map.update!(
                 order,
                 "body",
                 &Map.put(&1, "position_id", org["position"]["record_id"])
               ),
               ctx
             )

    assert {:error, :employees_invalid} =
             Letflow.Modules.Hr.Hiring.post(
               Map.update!(order, "body", &Map.put(&1, "position_id", Ecto.UUID.generate())),
               ctx
             )

    assert length(rows(a.schema_name, "hr_assignment")) == 1
  end

  test "C8 crafted keys are refused naming the key", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = candidate!(a.schema_name, org)

    for key <- ~w(employee_id state number contract_id register_row_id source row_id) do
      conn = post(a, card, o, form(org, %{key => Ecto.UUID.generate()}))
      assert conn.status == 422, key
      assert %{"reason" => "field_not_allowed", "field" => ^key} = named(conn)
    end

    assert rows(a.schema_name, "hr_contract") == []
    assert rows(a.schema_name, "hr_contract_register") == []
    assert audits(a.schema_name) == []
    assert post(a, card, o, form(org)).status == 201
    assert body_of(hr_call(a, :get, "/employees/#{card}/contracts", o))["number"] == "01"
  end

  test "C9 cross-company: the other tenant sees a 404 on both routes", %{a: a, b: b, ob: ob} do
    org = org!(a.schema_name)
    card = candidate!(a.schema_name, org)

    assert hr_call(b, :post, "/employees/#{card}/contracts", ob, form(org)).status == 404
    assert hr_call(b, :get, "/employees/#{card}/contracts", ob).status == 404
    assert rows(a.schema_name, "hr_contract_register") == []
    assert rows(b.schema_name, "hr_contract_register") == []
  end

  test "C10 permission matrix per route", %{a: a, o: o, stranger: s} do
    org = org!(a.schema_name)
    card = candidate!(a.schema_name, org)

    for {user, roles} <- [{s, ["STOREKEEPER"]}, {s, ["TENANT_AUDITOR"]}, {s, ["TENANT_ADMIN"]}] do
      holds_role!(user, roles)
      assert hr_call(a, :get, "/employees/#{card}/contracts", user).status == 403, inspect(roles)
      assert post(a, card, user, form(org)).status == 403, inspect(roles)
    end

    assert rows(a.schema_name, "hr_contract") == []
    assert post(a, card, o, form(org)).status == 201
    assert hr_call(a, :get, "/employees/#{card}/contracts", o).status == 200
  end

  test "C10b real pipeline: token roles, no credential, unknown module", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = candidate!(a.schema_name, org)
    path = "/api/v1/modules/hr/employees/#{card}/contracts"
    body = form(org)

    worker = add_user!(a.schema_name, ["TASK_WORKER"])
    keeper = add_user!(a.schema_name, ["STOREKEEPER"])

    # No credential: 401 on both routes.
    assert real(a, :get, path, nil, nil).status == 401
    assert real(a, :post, path, nil, body).status == 401

    # A token whose role carries no grant: 403 on both routes (task worker, storekeeper).
    grant!(a.schema_name, :TASK_WORKER, [], o)

    for t <- [worker, keeper] do
      assert real(a, :get, path, t, nil).status == 403
      assert real(a, :post, path, t, body).status == 403
    end

    assert rows(a.schema_name, "hr_contract") == []

    # The same task worker once the role carries the grant is let in.
    grant!(a.schema_name, :TASK_WORKER, ["HrAccess"], o)
    assert real(a, :get, path, worker, nil).status == 200
    assert real(a, :post, path, worker, body).status == 201

    # An unknown module mount answers 404 for the same shape of call.
    unknown = "/api/v1/modules/no_such_module/employees/#{card}/contracts"
    assert real(a, :get, unknown, worker, nil).status == 404
    assert real(a, :post, unknown, worker, body).status == 404
  end

  test "C12 two concurrent first saves leave one document, one row, one assignment, one number",
       %{a: a, o: o} do
    org = org!(a.schema_name)
    card = candidate!(a.schema_name, org)
    parent = self()

    results =
      for _ <- 1..2 do
        Task.async(fn ->
          Ecto.Adapters.SQL.Sandbox.allow(Repo, parent, self())
          post(a, card, o, form(org)).status
        end)
      end
      |> Task.await_many(30_000)

    assert Enum.sort(results) == [200, 201]
    assert length(rows(a.schema_name, "hr_contract")) == 1
    assert length(rows(a.schema_name, "hr_contract_register")) == 1
    assert length(rows(a.schema_name, "hr_assignment")) == 1
    assert body_of(hr_call(a, :get, "/employees/#{card}/contracts", o))["number"] == "01"
  end

  test "C13 a re-save keeps the probation-passed mark of a working card", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = candidate!(a.schema_name, org)
    assert post(a, card, o, form(org, @probation)).status == 201

    c = card_fv(a.schema_name, card)

    {:ok, _} =
      Records.update_record(
        %{
          entity_type: "hr_employee_card",
          record_id: card,
          field_values:
            c
            |> Map.drop(~w(record_id entity_type))
            |> Map.merge(%{"probation_passed_date" => "2026-05-01", "probation_passed_by" => o}),
          actor_id: o,
          idempotency_key: Ecto.UUID.generate()
        },
        a.schema_name,
        ManagedTypes.owner_for!(Hr)
      )

    # A changed probation end, then no probation at all: the mark stays both times.
    assert post(a, card, o, form(org, %{@probation | "probation_to" => "2026-07-01"})).status ==
             200

    c = card_fv(a.schema_name, card)
    assert c["probation_end_date"] == "2026-07-01"
    assert c["probation_passed_date"] == "2026-05-01"
    assert c["probation_passed_by"] == o

    assert post(a, card, o, form(org)).status == 200
    c = card_fv(a.schema_name, card)
    refute Map.get(c, "probation_end_date")
    assert c["probation_passed_date"] == "2026-05-01"
    assert c["probation_passed_by"] == o
  end

  test "C14 work_place is compared as typed: '05' to '5' is a change", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = candidate!(a.schema_name, org)
    assert post(a, card, o, form(org, %{"work_place" => "05"})).status == 201
    assert post(a, card, o, form(org, %{"work_place" => "5"})).status == 200
    assert [%{fv: %{"work_place" => "5"}}] = rows(a.schema_name, "hr_contract_register")
    assert length(audits(a.schema_name)) == 2
  end

  test "C15 the place of the conclusion is saved, rewrites the row, is read back; unknown keys stay refused",
       %{a: a, o: o} do
    org = org!(a.schema_name)
    card = candidate!(a.schema_name, org)

    assert post(a, card, o, form(org, %{"conclusion_place" => "Astana"})).status == 201

    assert [%{fv: %{"conclusion_place" => "Astana"}}] =
             rows(a.schema_name, "hr_contract_register")

    assert post(a, card, o, form(org, %{"conclusion_place" => "Shymkent"})).status == 200

    assert [%{fv: %{"conclusion_place" => "Shymkent"}}] =
             rows(a.schema_name, "hr_contract_register")

    assert length(audits(a.schema_name)) == 2

    body = hr_call(a, :get, "/employees/#{card}/contracts", o) |> body_of()
    assert body["contract"]["conclusion_place"] == "Shymkent"

    conn = post(a, card, o, form(org, %{"conclusion_city" => "x"}))
    assert conn.status == 422
    assert %{"reason" => "field_not_allowed", "field" => "conclusion_city"} = named(conn)
  end

  test "C11 the read: empty, then the saved contract; it writes nothing", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = candidate!(a.schema_name, org)

    conn = hr_call(a, :get, "/employees/#{card}/contracts", o)
    assert conn.status == 200
    assert %{"contract" => %{}, "number" => nil} = body_of(conn)
    assert rows(a.schema_name, "hr_contract") == []
    assert audits(a.schema_name) == []

    assert post(a, card, o, form(org)).status == 201
    body = hr_call(a, :get, "/employees/#{card}/contracts", o) |> body_of()
    assert body["number"] == "01"
    assert body["state"] == "valid"
    assert body["contract"]["work_place"] == "Almaty"
    assert body["assignment"]["from_date"] == "2026-03-15"
    assert length(rows(a.schema_name, "hr_contract")) == 1
  end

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

  defp named(conn), do: Jason.decode!(conn.resp_body)

  defp series_state(schema) do
    Repo.query!(~s(SELECT * FROM "#{schema}".number_sequence_numbers ORDER BY 1)).rows
  rescue
    _ -> :no_table
  end

  defp add_user!(schema, roles) do
    user = user!(schema)

    {:ok, %{plaintext: t}} =
      Letflow.Identity.create_token(user.id, %{roles: roles, expires_at: nil}, prefix: schema)

    t
  end

  defp real(t, method, path, token, body) do
    c =
      if body,
        do: Plug.Test.conn(method, path, Jason.encode!(body)),
        else: Plug.Test.conn(method, path)

    c = put_req_header(c, "content-type", "application/json")
    c = put_req_header(c, "x-tenant-slug", t.tenant.slug)
    c = if token, do: put_req_header(c, "authorization", "Bearer " <> token), else: c
    Letflow.Router.call(c, Letflow.Router.init([]))
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)
end
