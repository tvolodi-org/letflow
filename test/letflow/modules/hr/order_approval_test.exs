defmodule Letflow.Modules.Hr.OrderApprovalTest do
  @moduledoc """
  T-4431 (HR slice H2, build task B7; design `docs/bp/hr/h2-order-engine.md` 5.4): the approval mode
  `by process roles` through the approval route of the module.

  Tests: A-1 no stored route is the mode one person (approve in one action); A-2 a stored route:
  "approve" executes a draft (state `executed`, no number), the route's role holder decides and the
  order becomes `approved` with its number; A-3 the executor does not decide, a person outside the
  role does not decide, a decision is given once; A-4 a rejection returns the order to `draft` and it
  can be executed again; A-5 a bad decision word is refused; A-6 an `executed` order is neither edited
  nor deleted; A-7 tenant B cannot touch an order of tenant A (INV-10).

  A-8 (T-5442): a completed instance of an ordinary definition that carries the order id is not the
  approval of the order.

  `async: false`: tenant provisioning. Invented people only (D-261).
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.TenantGrants
  alias Letflow.Approval.Routes
  alias Letflow.Definitions
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Engine
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Records
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.OrderApproval
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.Modules.ProcessActivator
  alias Letflow.NumberSequences
  alias Letflow.SodSupport, as: S
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])
  @officer_roles ["TASK_WORKER"]

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4431-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4431-b")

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

    executor = user!(a.schema_name)
    approver = user!(a.schema_name)
    outsider = user!(a.schema_name)
    officer_b = user!(b.schema_name)

    for {t, u} <- [{a, executor}, {a, approver}, {a, outsider}, {b, officer_b}] do
      {:ok, _} =
        TenantGrants.put_role(t.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: u.id})
    end

    S.grant_role!(a.schema_name, "hr_approvers", [approver.id])

    {:ok,
     a: a,
     b: b,
     ex: executor.id,
     ap: approver.id,
     out: outsider.id,
     ob: officer_b.id,
     c1: card!(a.schema_name, "working")}
  end

  defp put_route!(t) do
    {:ok, _} =
      Routes.put_route(
        t.schema_name,
        "hr",
        %{
          "stages" => [
            %{"who" => %{"role" => "hr_approvers"}, "how_many" => 1, "one_action" => false}
          ],
          "reason" => "T-4431 test"
        },
        %{user_id: Ecto.UUID.generate(), trace_id: nil}
      )
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4431 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4425-install-trace")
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

  defp hr_call(t, method, path, user_id, body \\ %{}) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> Map.put(:query_params, %{})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: user_id,
      tenant_id: t.tenant_id,
      roles: @officer_roles,
      credential: :oidc
    })
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4431-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

  # A bonus order is numbered in the year series K, which takes only an order date in the year the
  # series stamps now (tenant zone). The year comes from the series itself, never from a literal.
  defp order_date(schema) do
    {:ok, series} = NumberSequences.fetch_binding("hr_order_reg_k", schema)
    "#{NumberSequences.current_period(series)}-03-10"
  end

  defp draft!(t, o, card) do
    conn =
      hr_call(t, :post, "/orders", o, %{
        "kind" => "bonus",
        "order_date" => order_date(t.schema_name),
        "basis" => "Quarter results",
        "employees" => [card],
        "body" => %{
          "reason" => "Quarter results",
          "lines" => [%{"employee_id" => card, "amount" => "150000.50"}]
        }
      })

    assert conn.status == 201, conn.resp_body
    body_of(conn)["record_id"]
  end

  defp approve(t, user, id, body \\ %{}),
    do: hr_call(t, :post, "/orders/#{id}/approve", user, body)

  defp get_order(t, user, id), do: body_of(hr_call(t, :get, "/orders/#{id}", user))

  test "A-1: no stored route is the mode one person", %{a: a, ex: ex, c1: c1} do
    assert OrderApproval.mode(a.schema_name) == :one_person
    id = draft!(a, ex, c1)
    conn = approve(a, ex, id)
    assert conn.status == 200, conn.resp_body
    assert body_of(conn)["state"] == "approved"
  end

  test "A-2: a stored route executes, then the role holder approves", %{
    a: a,
    ex: ex,
    ap: ap,
    c1: c1
  } do
    put_route!(a)
    assert OrderApproval.mode(a.schema_name) == :process_roles
    id = draft!(a, ex, c1)

    conn = approve(a, ex, id)
    assert conn.status == 200, conn.resp_body
    executed = body_of(conn)
    assert executed["state"] == "executed"
    refute Map.has_key?(executed, "number")

    conn = approve(a, ap, id)
    assert conn.status == 200, conn.resp_body
    approved = body_of(conn)
    assert approved["state"] == "approved"
    assert is_binary(approved["number"])
    assert is_binary(approved["register_row_id"])

    # a second decision on an approved order is refused and writes nothing
    assert approve(a, ap, id).status == 422
  end

  test "A-3: the executor and an outsider do not decide, a stage is decided once",
       %{a: a, ex: ex, ap: ap, out: out, c1: c1} do
    put_route!(a)
    id = draft!(a, ex, c1)
    assert approve(a, ex, id).status == 200

    for user <- [ex, out] do
      conn = approve(a, user, id)
      assert conn.status == 422, conn.resp_body
      assert conn.resp_body =~ "approval_route_"
    end

    assert get_order(a, ap, id)["state"] == "executed"
    assert approve(a, ap, id).status == 200
  end

  test "A-4: a rejection returns the order to draft and it can be executed again",
       %{a: a, ex: ex, ap: ap, c1: c1} do
    put_route!(a)
    id = draft!(a, ex, c1)
    assert approve(a, ex, id).status == 200

    conn = approve(a, ap, id, %{"decision" => "reject"})
    assert conn.status == 200, conn.resp_body
    assert body_of(conn)["state"] == "draft"

    assert approve(a, ex, id).status == 200
    assert get_order(a, ap, id)["state"] == "executed"
    conn = approve(a, ap, id)
    assert conn.status == 200, conn.resp_body
    assert body_of(conn)["state"] == "approved"
  end

  test "A-5: a bad decision word is refused", %{a: a, ex: ex, ap: ap, c1: c1} do
    put_route!(a)
    id = draft!(a, ex, c1)
    assert approve(a, ex, id).status == 200
    conn = approve(a, ap, id, %{"decision" => "maybe"})
    assert conn.status == 422
    assert conn.resp_body =~ "invalid_decision"
    assert get_order(a, ap, id)["state"] == "executed"
  end

  test "A-6: an executed order is neither edited nor deleted", %{a: a, ex: ex, c1: c1} do
    put_route!(a)
    id = draft!(a, ex, c1)
    assert approve(a, ex, id).status == 200
    assert hr_call(a, :patch, "/orders/#{id}", ex, %{"basis" => "x"}).status == 422
    assert hr_call(a, :delete, "/orders/#{id}", ex).status == 422
  end

  test "A-7: tenant B cannot execute or decide an order of tenant A", %{
    a: a,
    b: b,
    ex: ex,
    ob: ob,
    c1: c1
  } do
    put_route!(a)
    id = draft!(a, ex, c1)
    assert approve(b, ob, id).status == 404
    assert approve(a, ex, id).status == 200
    assert approve(b, ob, id).status == 404
  end

  # The attack of T-5436 finding 2: anyone who may start an ordinary definition chooses its start
  # variables, so an `order_id` in them must not make that instance the approval of the order.
  test "A-8: a completed ordinary instance carrying the order id does not approve the order",
       %{a: a, ex: ex, ap: ap, c1: c1} do
    put_route!(a)
    id = draft!(a, ex, c1)
    assert approve(a, ex, id).status == 200

    forged = forged_instance!(a.schema_name, ex, id)

    assert %{status: :completed, variables: %{"order_id" => ^id}} =
             Repo.get_by!(InstanceProjection, [instance_id: forged], prefix: a.schema_name)

    # The executor's second call still meets the real stage, which refuses the executor.
    conn = approve(a, ex, id)
    assert conn.status == 422, conn.resp_body
    assert conn.resp_body =~ "approval_route_"

    order = get_order(a, ex, id)
    assert order["state"] == "executed"
    refute Map.has_key?(order, "number")
    refute Map.has_key?(order, "register_row_id")

    # the real decision still works with the forged instance being the newest one
    conn = approve(a, ap, id)
    assert conn.status == 200, conn.resp_body
    assert body_of(conn)["state"] == "approved"
  end

  # An instance of a tenant's own definition, START to END, started the public way (no module_start).
  defp forged_instance!(schema, actor, order_id) do
    attrs = %{
      name: "t5442-ordinary-#{System.unique_integer([:positive])}",
      version: "1.0.0",
      graph: %{
        "nodes" => [
          %{"id" => "start", "node_type" => "START"},
          %{"id" => "end", "node_type" => "END"}
        ],
        "edges" => [%{"id" => "e1", "source" => "start", "target" => "end"}]
      }
    }

    {:ok, definition} = Definitions.create(Map.put(attrs, :created_by, actor), prefix: schema)

    {:ok, authority} = ProcessActivator.system_authority(schema)
    {:ok, _} = Definitions.activate(definition.id, prefix: schema, activator: authority)

    {:ok, started} =
      Engine.create(
        %{
          definition_name: attrs.name,
          initial_variables: %{"order_id" => order_id},
          actor_id: actor,
          idempotency_key: Ecto.UUID.generate()
        },
        prefix: schema
      )

    started.instance_id
  end
end
