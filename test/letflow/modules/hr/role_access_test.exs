defmodule Letflow.Modules.Hr.RoleAccessTest do
  @moduledoc """
  T-4555 (owner D-276 point 1, 14 Dec 2026): the HR access follows the NORMAL model -- the tenant
  administrator grants a ROLE a permission and every user who holds that role gets the HR menu, the
  HR processes and the HR data. The Chief HR Officer list of T-4405 is gone.

  Tests: R-1 the closed set of grantable roles and permissions; R-2 a user whose role carries
  `:HrAccess` passes the edge of an `:HrAccess` route; R-3 the tenant administrator does NOT get HR
  by catch-all; R-4 the grant is per tenant; R-5 the store refuses an atom outside the closed set
  and a platform role, and writes one audit line; R-6 the officers routes are gone; R-7 the
  director's right (`:HrOrdersSignRead`, T-4443) is a role permission like every other one; R-8 the
  access list of the SPA (`GET /me/access`) carries the grant of the role, so the HR menu shows for
  the holders of the role (the owner's question of 15 Dec 2026).

  `async: false`: tenant provisioning switches the sandbox to `:auto` and the install runs DDL.
  Invented users only (D-261).
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.Authorization
  alias Letflow.Api.TenantGrants
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Routers.NumberSequences, as: SeqRouter
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])
  @seq_opts SeqRouter.init([])
  @me_opts Letflow.Routers.Me.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4555-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4555-b")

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

    {:ok, a: a, b: b, u1: user!(a.schema_name), u2: user!(a.schema_name)}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4555 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4555-install-trace")
    |> Letflow.Routers.TenantModules.call(@install_opts)
  end

  defp user!(schema) do
    n = System.unique_integer([:positive])

    %User{}
    |> User.create_changeset(%{
      "username" => "hrrole#{n}",
      "email" => "hrrole#{n}@example.test",
      "display_name" => "Invented Person #{n}"
    })
    |> Repo.insert!(prefix: schema)
  end

  defp hr(t, method, path, roles, body, user_id) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4555-trace")
    |> HrRouter.call(@hr_opts)
  end

  # An `:HrAccess` route of core (T-4374): an unknown key is 404 for a caller who passes the edge.
  defp counter_edit(t, roles, user_id) do
    conn(:put, "/nope/counter")
    |> Map.put(:body_params, %{"counter" => 1, "reason" => "carry over"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4555-trace")
    |> SeqRouter.call(@seq_opts)
  end

  # The caller's own access list -- the list the SPA reads (`GET /me/access`) and builds its menu from.
  defp me_access(t, roles, user_id) do
    resp =
      conn(:get, "/access")
      |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
      |> assign(:trace_id, "t4555-me-trace")
      |> Letflow.Routers.Me.call(@me_opts)

    Jason.decode!(resp.resp_body)
  end

  defp audit_lines(t) do
    {:ok, %{items: items}} =
      Letflow.Audit.list_entries(%{
        prefix: t.schema_name,
        page_size: 100,
        resource_type: "tenant_role_grants"
      })

    items
  end

  test "R-1 the closed set: HR is grantable to every tenant-assignable role and to no platform role",
       %{a: a, u1: u1} do
    for role <- [
          :TENANT_ADMIN,
          :TENANT_AUDITOR,
          :STOREKEEPER,
          :PROCESS_DESIGNER,
          :PROCESS_OPERATOR,
          :TASK_WORKER
        ],
        do: assert(:HrAccess in Map.fetch!(Authorization.grantable(), role), inspect(role))

    # the director's right is grantable to the same roles (T-4555)
    for role <- [
          :TENANT_ADMIN,
          :TENANT_AUDITOR,
          :STOREKEEPER,
          :PROCESS_DESIGNER,
          :PROCESS_OPERATOR,
          :TASK_WORKER
        ],
        do:
          assert(:HrOrdersSignRead in Map.fetch!(Authorization.grantable(), role), inspect(role))

    for role <- [:PLATFORM_ADMIN, :AGENT_RUNNER, :CANDIDATE],
        do: refute(Map.has_key?(Authorization.grantable(), role), inspect(role))

    # The asset permissions stay with the storekeeper only.
    assert Map.fetch!(Authorization.grantable(), :STOREKEEPER) == [
             :AssetsRead,
             :AssetsPost,
             :HrAccess,
             :HrOrdersSignRead
           ]

    refute :AssetsRead in Map.fetch!(Authorization.grantable(), :TASK_WORKER)

    # No built-in role holds HR by itself (no catch-all).
    for role <- [
          :TENANT_ADMIN,
          :TENANT_AUDITOR,
          :STOREKEEPER,
          :PROCESS_DESIGNER,
          :PROCESS_OPERATOR,
          :TASK_WORKER
        ],
        do: refute(Authorization.role_allows?(role, :HrAccess), inspect(role))

    assert TenantGrants.grantable_for(:TASK_WORKER, ["hr"]) == ["HrAccess", "HrOrdersSignRead"]
    assert TenantGrants.grantable_for(:TASK_WORKER, []) == []
    assert TenantGrants.grantable_for(:PLATFORM_ADMIN, ["hr"]) == nil
    assert TenantGrants.role_from_string("TASK_WORKER") == :TASK_WORKER
    assert TenantGrants.role_from_string("PLATFORM_ADMIN") == nil
    assert TenantGrants.role_from_string("nope") == nil

    # The grant is stored for the role of the hr module row.
    {:ok, _} = TenantGrants.put_role(a.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: u1.id})
    assert TenantGrants.load(a.schema_name) == %{TASK_WORKER: [:HrAccess]}
  end

  test "R-2 a user whose role carries the HR grant passes the edge of an :HrAccess route", %{
    a: a,
    u1: u1
  } do
    {:ok, _} = TenantGrants.put_role(a.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: u1.id})

    assert hr(a, :get, "/employees", ["TASK_WORKER"], %{}, u1.id).status == 200
    # an `:HrAccess` route of core answers too (the counter edit of the personnel series).
    refute counter_edit(a, ["TASK_WORKER"], u1.id).status == 403
  end

  test "R-3 the tenant administrator does NOT get HR by catch-all", %{a: a, u1: u1} do
    # no grant at all
    assert hr(a, :get, "/employees", ["TENANT_ADMIN"], %{}, u1.id).status == 403

    # a grant of another role does not reach him
    {:ok, _} = TenantGrants.put_role(a.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: u1.id})
    assert hr(a, :get, "/employees", ["TENANT_ADMIN"], %{}, u1.id).status == 403

    # the grant of his own role does
    {:ok, _} =
      TenantGrants.put_role(a.schema_name, :TENANT_ADMIN, ["HrAccess"], %{user_id: u1.id})

    assert hr(a, :get, "/employees", ["TENANT_ADMIN"], %{}, u1.id).status == 200
  end

  test "R-4 the grant is per tenant: another tenant's user with the same role is refused", %{
    a: a,
    b: b,
    u1: u1,
    u2: u2
  } do
    {:ok, _} = TenantGrants.put_role(a.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: u1.id})

    assert hr(a, :get, "/employees", ["TASK_WORKER"], %{}, u1.id).status == 200
    assert hr(b, :get, "/employees", ["TASK_WORKER"], %{}, u2.id).status == 403
    assert TenantGrants.load(b.schema_name) == %{}
  end

  test "R-5 the store refuses an atom outside the closed set and a platform role; one audit line",
       %{
         a: a,
         u1: u1
       } do
    assert {:error, :invalid_grants} =
             TenantGrants.put_role(a.schema_name, :TASK_WORKER, ["AssetsRead"], %{user_id: u1.id})

    assert {:error, :invalid_grants} =
             TenantGrants.put_role(a.schema_name, :TASK_WORKER, ["Nope"], %{user_id: u1.id})

    assert {:error, :invalid_grants} =
             TenantGrants.put_role(a.schema_name, :PLATFORM_ADMIN, ["HrAccess"], %{user_id: u1.id})

    assert {:error, :invalid_grants} =
             TenantGrants.put_role(a.schema_name, :TASK_WORKER, "HrAccess", %{user_id: u1.id})

    assert TenantGrants.load(a.schema_name) == %{}
    assert audit_lines(a) == []

    {:ok, saved} =
      TenantGrants.put_role(a.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: u1.id})

    assert saved == ["HrAccess"]
    assert [line] = audit_lines(a)
    assert line.action == "tenant.role_grants_changed"
    assert line.actor_id == u1.id

    # the whole list of the role is replaced
    {:ok, []} = TenantGrants.put_role(a.schema_name, :TASK_WORKER, [], %{user_id: u1.id})
    assert TenantGrants.load(a.schema_name) == %{}
    assert [_, _] = audit_lines(a)
  end

  test "R-7 the director's right is a role permission like every other one", %{a: a, u1: u1} do
    # no grant: the concealed key answers 404 (INV-5), never the list
    assert hr(a, :get, "/orders-for-signature", ["PROCESS_OPERATOR"], %{}, u1.id).status == 404

    {:ok, _} =
      TenantGrants.put_role(a.schema_name, :PROCESS_OPERATOR, ["HrOrdersSignRead"], %{
        user_id: u1.id
      })

    assert hr(a, :get, "/orders-for-signature", ["PROCESS_OPERATOR"], %{}, u1.id).status == 200
    assert TenantGrants.load(a.schema_name)[:PROCESS_OPERATOR] == [:HrOrdersSignRead]

    # the grant of another role does not reach him
    assert hr(a, :get, "/orders-for-signature", ["TASK_WORKER"], %{}, u1.id).status == 404
  end

  test "R-8 the access list of the SPA carries the role grant, so the HR menu shows for the holders",
       %{a: a, u1: u1} do
    # Without the grant the caller's access list (`GET /me/access`) carries no HR permission: the menu of
    # the SPA shows no HR entry for him.
    refute "HrAccess" in me_access(a, ["TASK_WORKER"], u1.id)["permissions"]

    {:ok, _} = TenantGrants.put_role(a.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: u1.id})

    # With the grant the same caller's access list carries it: the SPA's menu shows the HR entries and
    # the routes of the module open for him.
    assert "HrAccess" in me_access(a, ["TASK_WORKER"], u1.id)["permissions"]

    # The grant of another role does not reach him.
    refute "HrAccess" in me_access(a, ["TENANT_ADMIN"], u1.id)["permissions"]
  end

  test "R-6 the officers list and its routes are gone", %{a: a, u1: u1} do
    {:ok, _} = TenantGrants.put_role(a.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: u1.id})

    # no route answers the old path any more. The product's answer for an unknown path of a
    # tenant router is the same 403 as a matched route the caller may not open (the router's
    # catch-all marker, `Authorization.evaluate_access/2` rule 1a), never the list and never 200.
    conn = hr(a, :get, "/officers", ["TASK_WORKER"], %{}, u1.id)
    refute conn.status == 200
    assert conn.status == 403
  end
end
