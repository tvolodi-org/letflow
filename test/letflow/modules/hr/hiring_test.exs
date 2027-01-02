defmodule Letflow.Modules.Hr.HiringTest do
  @moduledoc """
  T-4435 (HR slice H3, build task B2; design `docs/bp/hr/h3-hiring.md` 3 and 4): the `hiring` order
  kind. H-1 a draft copies its fields from an approved contract; H-2 refusals write nothing;
  H-3 approve numbers the order in Л/С, opens the assignment row and sets the card `working`;
  H-4 a second hiring in the same position is refused and uses no number; H-5 cancel reverses the
  row and the status; H-6 a closed assignment blocks the cancel; H-7 tenant B sees nothing of A.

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
  alias Letflow.Modules.Hr.Hiring
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  # T-4555 (owner D-276 point 1): the HR access is a ROLE permission now. The officer holds
  # TASK_WORKER, which the tenant administrator granted `:HrAccess` to; the tenant administrator
  # himself holds no grant (the HR permission is not part of any catch-all).
  @officer_roles ["TASK_WORKER"]
  @other_roles ["TENANT_ADMIN"]

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4435-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4435-b")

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

    {:ok, _} =
      TenantGrants.put_role(a.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: officer.id})

    officer_b = user!(b.schema_name)

    {:ok, _} =
      TenantGrants.put_role(b.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: officer_b.id})

    {:ok,
     a: a,
     b: b,
     o: officer.id,
     ob: officer_b.id,
     c1: card!(a.schema_name, "working"),
     c2: card!(a.schema_name, "working"),
     cand: card!(a.schema_name, "candidate"),
     cb: card!(b.schema_name, "working"),
     other: user!(a.schema_name).id}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4435 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4435-install-trace")
    |> Letflow.Routers.TenantModules.call(@install_opts)
  end

  defp user!(schema) do
    n = System.unique_integer([:positive])

    %User{}
    |> User.create_changeset(%{
      "username" => "hrofficer#{n}",
      "email" => "hrofficer#{n}@example.test",
      "display_name" => "Invented Person #{n}"
    })
    |> Repo.insert!(prefix: schema)
  end

  # An invented card written under the hr Owner (the generic routes refuse the managed type).
  defp card!(schema, status) do
    n = System.unique_integer([:positive])

    fv = %{
      "org_employee_id" => org_employee!(schema),
      "surname" => "Testov#{n}",
      "name" => "Aman",
      "gender" => "male",
      "status" => status
    }

    owner = ManagedTypes.owner_for!(Hr)

    attrs = %{
      entity_type: "hr_employee_card",
      field_values: fv,
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: invented card)
    {:ok, %{record: r}} = Records.create_record(attrs, schema, owner)
    r.record_id
  end

  # An invented org employee (the card's real foreign key points at it), made through the org API.
  defp org_employee!(schema) do
    n = System.unique_integer([:positive])
    o = fn -> %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()} end
    bin = String.pad_leading("#{n}", 12, "1")

    {:ok, le} =
      Org.create_legal_entity(
        schema,
        %{"code" => "LE#{n}", "name" => "Co #{n}", "bin" => bin},
        o.()
      )

    {:ok, site} =
      Org.create_site(
        schema,
        %{"code" => "S#{n}", "name" => "Site", "legal_entity_id" => le["record_id"]},
        o.()
      )

    {:ok, unit} =
      Org.create_unit(
        schema,
        %{
          "code" => "U#{n}",
          "name" => "Unit",
          "legal_entity_id" => le["record_id"],
          "site_id" => site["record_id"]
        },
        o.()
      )

    {:ok, emp} =
      Org.create_employee(
        schema,
        %{
          "code" => "E#{n}",
          "full_name" => "Invented Person #{n}",
          "org_unit_id" => unit["record_id"]
        },
        o.()
      )

    emp["record_id"]
  end

  defp hr_call(t, method, path, user_id, body \\ %{}),
    do: hr_call_as(t, method, path, user_id, @officer_roles, body)

  defp hr_call_as(t, method, path, user_id, roles, body) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> Map.put(:query_params, %{})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4435-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

  defp contract!(schema, emp, state, position) do
    fv = %{
      "employee_id" => emp,
      "contract_date" => "2026-03-01",
      "kind" => "open_ended",
      "start_date" => "2026-03-15",
      "position_id" => position,
      "unit_id" => Ecto.UUID.generate(),
      "salary" => 250_000,
      "probation_months" => 3,
      "probation_from" => "2026-03-15",
      "probation_to" => "2026-06-15",
      "state" => state
    }

    put!(schema, "hr_contract", fv)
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

  defp hiring(emp, contract, extra \\ %{}) do
    Map.merge(
      %{
        "kind" => "hiring",
        "order_date" => Date.to_iso8601(Letflow.HrYearClock.today()),
        "basis" => "Labour contract",
        "employees" => [emp],
        "body" => %{"contract_id" => contract}
      },
      extra
    )
  end

  defp create_hiring!(t, o, emp, contract) do
    conn = hr_call(t, :post, "/orders", o, hiring(emp, contract))
    assert conn.status == 201, conn.resp_body
    body_of(conn)
  end

  defp assignments(t) do
    from(r in Letflow.Entities.Record.Latest,
      where: r.entity_type == "hr_assignment" and not r.deleted
    )
    |> Repo.all(prefix: t.schema_name)
    |> Enum.map(& &1.field_values)
  end

  defp status_of(t, card) do
    {:ok, c} = Letflow.Modules.ReadApi.lookup(t.schema_name, card, ["hr_employee_card"])
    c["status"]
  end

  defp register_rows(t) do
    from(r in Letflow.Entities.Record.Latest, where: r.entity_type == "hr_order_reg_ls")
    |> Repo.all(prefix: t.schema_name)
  end

  # --- the labour contract of a card (T-4440, build row B9; BP-HR-32) --------------------------

  # The contracts of a tenant (the records of the type `hr_contract`).
  defp contracts(t) do
    from(r in Letflow.Entities.Record.Latest,
      where: r.entity_type == "hr_contract" and not r.deleted
    )
    |> Repo.all(prefix: t.schema_name)
    |> Enum.map(& &1.field_values)
  end

  # The contract row of a tenant (with its record id and its version).
  defp contract_row(t) do
    Repo.one(
      from(r in Letflow.Entities.Record.Latest,
        where: r.entity_type == "hr_contract" and not r.deleted
      ),
      prefix: t.schema_name
    )
  end

  # The attributes of a contract, as the form of the panel sends them.
  defp contract_attrs(over \\ %{}) do
    Map.merge(
      %{
        "kind" => "open_ended",
        "contract_date" => "2026-03-01",
        "start_date" => "2026-03-15",
        "unit_id" => Ecto.UUID.generate(),
        "position_id" => Ecto.UUID.generate(),
        "work_place" => "Almaty",
        "salary" => "250000",
        "probation_months" => 3,
        "probation_from" => "2026-03-15",
        "probation_to" => "2026-06-15"
      },
      over
    )
  end

  test "C-1: the save writes the contract of the card; a second save rewrites it", ctx do
    %{a: a, o: o, cand: cand} = ctx

    assert {:ok, id} = Hiring.save_contract(a.schema_name, cand, contract_attrs(), o)
    assert [row] = contracts(a)
    assert row["employee_id"] == cand
    assert row["state"] == "approved"
    assert row["kind"] == "open_ended"
    assert row["work_place"] == "Almaty"
    assert row["probation_months"] == 3
    assert row["probation_from"] == "2026-03-15"
    # The salary is a number in the record (the field of the type is a loose decimal).
    assert row["salary"] == 250_000

    assert {:ok, again} =
             Hiring.save_contract(
               a.schema_name,
               cand,
               contract_attrs(%{"salary" => "300000", "work_place" => "Astana"}),
               o
             )

    assert again == id
    assert [rewritten] = contracts(a)
    assert rewritten["salary"] == 300_000
    assert rewritten["work_place"] == "Astana"
    assert rewritten["employee_id"] == cand
  end

  # REQ-550 slice I3 (design `docs/design/x-values-on-module-managed-types.md` section 5.2): the
  # comparison of a whole document drops the tenant's `x_` keys from both sides, so a tenant value
  # on the contract does not make the module believe the contract changed (and write again).
  test "C-1x: a tenant x_ value on the contract does not make the module write again", ctx do
    %{a: a, o: o, cand: cand} = ctx

    attrs = contract_attrs()

    assert {:ok, id} = Hiring.save_contract(a.schema_name, cand, attrs, o)

    row = contract_row(a)
    assert row.record_id == id

    Repo.update_all(
      from(r in Letflow.Entities.Record.Latest, where: r.record_id == ^row.record_id),
      [set: [field_values: Map.put(row.field_values, "x_note", "tenant value")]],
      prefix: a.schema_name
    )

    assert {:ok, ^id} = Hiring.save_contract(a.schema_name, cand, attrs, o)

    after_row = contract_row(a)
    assert after_row.last_event_global_seq == row.last_event_global_seq
    assert after_row.field_values["x_note"] == "tenant value"
  end

  test "C-2: a broken rule writes nothing", ctx do
    %{a: a, o: o, cand: cand} = ctx

    # A fixed-term contract without an end date (A-5).
    assert {:error, {:field_invalid, "end_date"}} =
             Hiring.save_contract(
               a.schema_name,
               cand,
               contract_attrs(%{"kind" => "fixed_term"}),
               o
             )

    # An open-ended contract with an end date (A-5).
    assert {:error, {:field_invalid, "end_date"}} =
             Hiring.save_contract(
               a.schema_name,
               cand,
               contract_attrs(%{"end_date" => "2026-12-31"}),
               o
             )

    # A salary that is not a positive amount (A-6).
    assert {:error, {:field_invalid, "salary"}} =
             Hiring.save_contract(a.schema_name, cand, contract_attrs(%{"salary" => "0"}), o)

    # The probation dates in the wrong order.
    assert {:error, {:field_invalid, "probation_to"}} =
             Hiring.save_contract(
               a.schema_name,
               cand,
               contract_attrs(%{
                 "probation_from" => "2026-06-15",
                 "probation_to" => "2026-03-15"
               }),
               o
             )

    # A required field of the type that the form did not fill.
    assert {:error, {:field_invalid, "contract_date"}} =
             Hiring.save_contract(
               a.schema_name,
               cand,
               contract_attrs(%{"contract_date" => ""}),
               o
             )

    assert {:error, {:field_invalid, "unit_id"}} =
             Hiring.save_contract(a.schema_name, cand, contract_attrs(%{"unit_id" => ""}), o)

    assert contracts(a) == []
  end

  test "C-3: a card of another tenant is not found and nothing is written", ctx do
    %{a: a, b: b, o: o, ob: ob, cand: cand, cb: cb} = ctx

    # The card of tenant A in the schema of tenant B: nothing is found and nothing is written.
    assert {:error, :not_found} = Hiring.save_contract(b.schema_name, cand, contract_attrs(), o)
    assert contracts(b) == []
    assert contracts(a) == []

    # The card of tenant B in its own tenant: the contract is written there.
    assert {:ok, _} = Hiring.save_contract(b.schema_name, cb, contract_attrs(), ob)
    assert [%{"employee_id" => ^cb}] = contracts(b)
    assert contracts(a) == []
  end

  test "H-1: a draft copies position, unit, start, salary and probation from the contract", ctx do
    %{a: a, o: o, cand: cand} = ctx
    pos = Ecto.UUID.generate()
    k = contract!(a.schema_name, cand, "approved", pos)
    order = create_hiring!(a, o, cand, k)
    assert order["series"] == "ls"
    assert order["state"] == "draft"
    body = order["body"]
    assert body["contract_id"] == k
    assert body["position_id"] == pos
    assert body["start_date"] == "2026-03-15"
    assert body["probation_to"] == "2026-06-15"
    assert Decimal.equal?(Decimal.new(to_string(body["salary"])), Decimal.new("250000"))
  end

  test "H-2: refusals write nothing", %{a: a, b: b, o: o, cand: cand, c1: c1, cb: cb} = _ctx do
    pos = Ecto.UUID.generate()
    approved = contract!(a.schema_name, cand, "approved", pos)
    draft = contract!(a.schema_name, cand, "draft", pos)
    other = contract!(a.schema_name, card!(a.schema_name, "candidate"), "approved", pos)

    refuse = fn body, code ->
      conn = hr_call(a, :post, "/orders", o, body)
      assert conn.status == 422, "expected #{code}, got #{conn.status}: #{conn.resp_body}"
      assert conn.resp_body =~ code
    end

    refuse.(hiring(cand, draft), "contract_not_approved")
    refuse.(hiring(cand, other), "contract_not_approved")
    refuse.(hiring(cand, Ecto.UUID.generate()), "contract_not_approved")
    refuse.(hiring(cand, "x"), "contract_not_approved")
    refuse.(hiring(c1, approved), "employees_invalid")
    refuse.(hiring(cb, approved), "employees_invalid")
    refuse.(hiring(cand, approved, %{"employees" => [cand, c1]}), "employees_invalid")
    refuse.(hiring(cand, approved, %{"body" => %{}}), "field_invalid")

    refuse.(
      hiring(cand, approved, %{"body" => %{"contract_id" => approved, "salary" => "1"}}),
      "field_invalid"
    )

    assert body_of(hr_call(a, :get, "/orders", o))["items"] == []
    assert assignments(a) == []
    assert b.schema_name != a.schema_name
  end

  test "H-3: approve numbers in Л/С, opens the assignment row, sets the card working", ctx do
    %{a: a, o: o, cand: cand} = ctx
    pos = Ecto.UUID.generate()
    k = contract!(a.schema_name, cand, "approved", pos)
    id = create_hiring!(a, o, cand, k)["record_id"]
    conn = hr_call(a, :post, "/orders/#{id}/approve", o)
    assert conn.status == 200, conn.resp_body
    assert body_of(conn)["state"] == "approved"
    assert status_of(a, cand) == "working"
    assert [row] = assignments(a)
    assert row["employee_id"] == cand
    assert row["position_id"] == pos
    assert row["from_date"] == "2026-03-15"
    assert row["opening_order_id"] == id
    assert Map.get(row, "to_date") == nil
    assert length(register_rows(a)) == 1
  end

  test "H-4: a second hiring in the same position is refused and uses no number", ctx do
    %{a: a, o: o, cand: cand} = ctx
    pos = Ecto.UUID.generate()
    k1 = contract!(a.schema_name, cand, "approved", pos)
    k2 = contract!(a.schema_name, cand, "approved", pos)
    first = create_hiring!(a, o, cand, k1)["record_id"]
    second = create_hiring!(a, o, cand, k2)["record_id"]
    assert hr_call(a, :post, "/orders/#{first}/approve", o).status == 200
    conn = hr_call(a, :post, "/orders/#{second}/approve", o)
    assert conn.status == 422
    assert conn.resp_body =~ "already_working"
    assert length(register_rows(a)) == 1
    assert length(assignments(a)) == 1
    assert body_of(hr_call(a, :get, "/orders/#{second}", o))["state"] == "draft"
  end

  test "H-4b: a contract that stopped being approved refuses the approval", ctx do
    %{a: a, o: o, cand: cand} = ctx
    k = contract!(a.schema_name, cand, "approved", Ecto.UUID.generate())
    id = create_hiring!(a, o, cand, k)["record_id"]
    {:ok, rec} = Letflow.Modules.ReadApi.lookup(a.schema_name, k, ["hr_contract"])
    fv = rec |> Map.drop(["record_id", "entity_type"]) |> Map.put("state", "draft")

    attrs = %{
      entity_type: "hr_contract",
      record_id: k,
      field_values: fv,
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: state move)
    {:ok, _} = Records.update_record(attrs, a.schema_name, ManagedTypes.owner_for!(Hr))
    conn = hr_call(a, :post, "/orders/#{id}/approve", o)
    assert conn.status == 422
    assert conn.resp_body =~ "contract_not_approved"
    assert status_of(a, cand) == "candidate"
    assert register_rows(a) == []
  end

  test "H-5: cancelling the approved order deletes the row and returns the card to candidate",
       ctx do
    %{a: a, o: o, cand: cand} = ctx
    k = contract!(a.schema_name, cand, "approved", Ecto.UUID.generate())
    id = create_hiring!(a, o, cand, k)["record_id"]
    assert hr_call(a, :post, "/orders/#{id}/approve", o).status == 200

    conn =
      hr_call(a, :post, "/orders/#{id}/cancel", o, %{
        "order_date" => "2026-06-15",
        "reason" => "Mistake",
        "basis" => "Note"
      })

    assert conn.status == 201, conn.resp_body
    cid = body_of(conn)["record_id"]
    assert hr_call(a, :post, "/orders/#{cid}/approve", o).status == 200

    assert assignments(a) == []
    assert status_of(a, cand) == "candidate"
    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["state"] == "cancelled"
  end

  test "H-6: a closed assignment (to_date set) blocks the cancel and changes nothing", ctx do
    %{a: a, o: o, cand: cand} = ctx
    k = contract!(a.schema_name, cand, "approved", Ecto.UUID.generate())
    id = create_hiring!(a, o, cand, k)["record_id"]
    assert hr_call(a, :post, "/orders/#{id}/approve", o).status == 200

    row =
      Repo.one(
        from(r in Letflow.Entities.Record.Latest, where: r.entity_type == "hr_assignment"),
        prefix: a.schema_name
      )

    fv = Map.put(row.field_values, "to_date", "2026-09-01")

    attrs = %{
      entity_type: "hr_assignment",
      record_id: row.record_id,
      field_values: fv,
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: H4 closing)
    {:ok, _} = Records.update_record(attrs, a.schema_name, ManagedTypes.owner_for!(Hr))

    cid =
      body_of(
        hr_call(a, :post, "/orders/#{id}/cancel", o, %{
          "order_date" => "2026-06-15",
          "reason" => "x",
          "basis" => "y"
        })
      )[
        "record_id"
      ]

    conn = hr_call(a, :post, "/orders/#{cid}/approve", o)
    assert conn.status == 422
    assert conn.resp_body =~ "order_not_cancellable"
    assert length(assignments(a)) == 1
    assert status_of(a, cand) == "working"
    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["state"] == "approved"
  end

  test "H-7: tenant B sees no assignment of tenant A and cannot cite A's contract", ctx do
    %{a: a, b: b, o: o, ob: ob, cand: cand} = ctx
    k = contract!(a.schema_name, cand, "approved", Ecto.UUID.generate())
    id = create_hiring!(a, o, cand, k)["record_id"]
    assert hr_call(a, :post, "/orders/#{id}/approve", o).status == 200
    assert assignments(b) == []
    assert hr_call(b, :post, "/orders", ob, hiring(cand, k)).status == 422
    assert hr_call(b, :post, "/orders/#{id}/approve", ob).status == 404
  end

  test "H-9: a hiring draft can be edited; a copied key is still refused", ctx do
    %{a: a, o: o, cand: cand} = ctx
    pos = Ecto.UUID.generate()
    k = contract!(a.schema_name, cand, "approved", pos)
    order = create_hiring!(a, o, cand, k)
    path = "/orders/" <> order["record_id"]

    conn = hr_call(a, :patch, path, o, %{"basis" => "Edited basis"})
    assert conn.status == 200, conn.resp_body
    edited = body_of(conn)
    assert edited["basis"] == "Edited basis"
    assert edited["body"]["position_id"] == pos
    assert edited["body"]["contract_id"] == k

    k2 = contract!(a.schema_name, cand, "approved", Ecto.UUID.generate())
    conn = hr_call(a, :patch, path, o, %{"body" => %{"contract_id" => k2}})
    assert conn.status == 200, conn.resp_body
    assert body_of(conn)["body"]["contract_id"] == k2

    conn = hr_call(a, :patch, path, o, %{"body" => %{"contract_id" => k, "salary" => 1}})
    assert conn.status == 422
  end

  test "H-8: without HrAccess the hiring routes answer 403", ctx do
    %{a: a, other: other, cand: cand} = ctx
    k = contract!(a.schema_name, cand, "approved", Ecto.UUID.generate())
    assert hr_call_as(a, :post, "/orders", other, @other_roles, hiring(cand, k)).status == 403
  end
end
