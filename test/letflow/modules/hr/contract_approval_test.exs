defmodule Letflow.Modules.Hr.ContractApprovalTest do
  @moduledoc """
  T-4836 (HR slice H3; the gap analysis P-12, BP-HR-32 and BP-HR-34): the approval of a labour
  contract, `POST /contracts/:id/approve`.

  Tests: A-1 the approval posts one row to the contract register with the number of the contract
  and the contract is `approved`; A-2 a second approval is 422 `contract_already_approved` and takes
  no second number; A-3 a contract stored `approved` before the posting existed is posted by it;
  A-4 an unknown id is 404; A-5 a caller without the HR access is 403; A-6 the tenant B cannot
  approve a contract of the tenant A (INV-1, the 404 of an unknown id); A-7 the numbers of two
  contracts follow each other.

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

  test "approving a contract posts one register row with its number", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)
    cid = contract!(a.schema_name, card, org, "draft")

    conn = hr_call(a, :post, "/contracts/#{cid}/approve", o)
    assert conn.status == 200, conn.resp_body
    body = body_of(conn)
    assert body["state"] == "approved"
    assert body["number"] == "01"
    assert body["employee_id"] == card

    rows = hr_call(a, :get, "/registers/contracts", o) |> body_of() |> Map.fetch!("items")
    assert [%{"number" => "01", "state" => "valid", "kind" => "open_ended"}] = rows
  end

  test "T1 the approval posts the terms and the source hiring", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)
    cid = contract!(a.schema_name, card, org, "draft")

    assert hr_call(a, :post, "/contracts/#{cid}/approve", o).status == 200

    q =
      from(r in Letflow.Entities.Record.Latest,
        where: r.entity_type == "hr_contract_register" and not r.deleted,
        select: r.field_values
      )

    assert [row] = Repo.all(q, prefix: a.schema_name)
    assert row["position_id"] == org["position"]["record_id"]
    assert row["unit_id"] == org["unit"]["record_id"]
    assert row["work_place"] == "Almaty"
    assert Decimal.equal?(Decimal.new("#{row["salary"]}"), Decimal.new(150_000))
    assert row["source"] == "hiring"
    refute Map.has_key?(row, "probation_months")
  end

  test "T1b the approval posts the four probation terms of the contract", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)

    cid =
      contract!(a.schema_name, card, org, "draft", %{
        "probation_months" => 3,
        "probation_from" => "2026-03-15",
        "probation_to" => "2026-06-15",
        "probation_reason" => "new hire"
      })

    assert hr_call(a, :post, "/contracts/#{cid}/approve", o).status == 200

    q =
      from(r in Letflow.Entities.Record.Latest,
        where: r.entity_type == "hr_contract_register" and not r.deleted,
        select: r.field_values
      )

    assert [row] = Repo.all(q, prefix: a.schema_name)
    assert row["probation_months"] == 3
    assert row["probation_from"] == "2026-03-15"
    assert row["probation_to"] == "2026-06-15"
    assert row["probation_reason"] == "new hire"
  end

  test "a second approval is refused and takes no second number", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)
    cid = contract!(a.schema_name, card, org, "draft")

    assert hr_call(a, :post, "/contracts/#{cid}/approve", o).status == 200
    conn = hr_call(a, :post, "/contracts/#{cid}/approve", o)
    assert conn.status == 422

    assert body_of(conn)["error"] == "contract_already_approved" or
             conn.resp_body =~ "contract_already_approved"

    rows = hr_call(a, :get, "/registers/contracts", o) |> body_of() |> Map.fetch!("items")
    assert length(rows) == 1
  end

  test "a contract the form stored approved without a number is posted", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)
    cid = contract!(a.schema_name, card, org, "approved")

    conn = hr_call(a, :post, "/contracts/#{cid}/approve", o)
    assert conn.status == 200, conn.resp_body
    assert body_of(conn)["number"] == "01"
  end

  test "the numbers of two contracts follow each other", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)
    c1 = contract!(a.schema_name, card, org, "draft")
    c2 = contract!(a.schema_name, card, org, "draft")

    assert body_of(hr_call(a, :post, "/contracts/#{c1}/approve", o))["number"] == "01"
    assert body_of(hr_call(a, :post, "/contracts/#{c2}/approve", o))["number"] == "02"
  end

  test "an unknown id and a record of another type are 404", %{a: a, o: o} do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)

    assert hr_call(a, :post, "/contracts/#{Ecto.UUID.generate()}/approve", o).status == 404
    assert hr_call(a, :post, "/contracts/#{card}/approve", o).status == 404
  end

  test "a caller without the HR access is 403", %{a: a, stranger: s} do
    assert hr_call(a, :post, "/contracts/#{Ecto.UUID.generate()}/approve", s).status == 403
  end

  test "the tenant B cannot approve a contract of the tenant A", %{a: a, b: b, ob: ob} do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)
    cid = contract!(a.schema_name, card, org, "draft")

    assert hr_call(b, :post, "/contracts/#{cid}/approve", ob).status == 404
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
  defp contract!(schema, card, org, state, extra \\ %{}) do
    contract =
      put!(
        schema,
        "hr_contract",
        Map.merge(
          %{
            "employee_id" => card,
            "contract_date" => "2026-03-01",
            "kind" => "open_ended",
            "start_date" => "2026-03-15",
            "position_id" => org["position"]["record_id"],
            "unit_id" => org["unit"]["record_id"],
            "work_place" => "Almaty",
            "salary" => 150_000,
            "state" => state
          },
          extra
        )
      )

    contract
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

  defp body_of(conn), do: Jason.decode!(conn.resp_body)
end
