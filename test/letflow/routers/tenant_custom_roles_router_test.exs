defmodule Letflow.Routers.TenantCustomRolesRouterTest do
  @moduledoc """
  T-4706 (tenant-defined roles 2/3): the routes of `/tenant/custom-roles`. R-1 CRUD, R-2 403 for a
  caller without the tenant-wide permission, R-3 no escalation (422), R-4 name collisions,
  R-5 delete refused while bound / ok with unbind, R-6 per-tenant isolation, R-7 audit lines,
  R-8 the grantable list. `async: false` (tenant provisioning). Invented users only.
  """

  use Letflow.DataCase, async: false

  import Plug.Conn
  import Plug.Test

  alias Letflow.Identity
  alias Letflow.Identity.RoleRegistry
  alias Letflow.Identity.User
  alias Letflow.Routers.TenantCustomRoles, as: R
  alias Letflow.TenantFixture

  @opts R.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4706-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4706-b")
    {:ok, a: a, b: b, u: user!(a.schema_name), ub: user!(b.schema_name)}
  end

  defp user!(schema) do
    n = System.unique_integer([:positive])

    %User{}
    |> User.create_changeset(%{
      "username" => "t4706u#{n}",
      "email" => "t4706u#{n}@example.test",
      "display_name" => "Invented Person #{n}"
    })
    |> Repo.insert!(prefix: schema)
  end

  defp call(t, u, method, path, body \\ nil, roles \\ ["TENANT_ADMIN"], credential \\ :oidc) do
    conn(method, path)
    |> Map.put(:body_params, body || %{})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: u.id,
      tenant_id: t.tenant_id,
      roles: roles,
      credential: credential,
      scope_grants: grants(u, roles)
    })
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4706-trace")
    |> R.call(@opts)
  end

  # A tenant-wide grant row per held role (what the pipeline loads for an administrator).
  defp grants(u, roles) do
    rows = Map.new(roles, &{&1, [%{tenant_wide: true, scope_node_id: nil}]})
    %Letflow.Api.Scope.Grants{user_id: u.id, rows_by_role: rows}
  end

  defp json(resp), do: Jason.decode!(resp.resp_body)

  test "R-1 CRUD happy path", %{a: a, u: u} do
    assert json(call(a, u, :get, "/"))["roles"] == []

    r = call(a, u, :post, "/", %{"name" => "HR_CLERK", "permissions" => ["HrAccess"]})
    assert r.status == 201

    assert json(r) == %{
             "name" => "HR_CLERK",
             "permissions" => ["HrAccess"],
             "bound_groups" => 0
           }

    assert [%{"name" => "HR_CLERK", "bound_groups" => 0}] = json(call(a, u, :get, "/"))["roles"]

    r = call(a, u, :put, "/HR_CLERK", %{"permissions" => []})
    assert r.status == 200
    assert json(r)["permissions"] == []

    assert call(a, u, :put, "/NOPE", %{"permissions" => []}).status == 404
    assert call(a, u, :delete, "/HR_CLERK").status == 200
    assert json(call(a, u, :get, "/"))["roles"] == []
  end

  test "R-2 403 for a caller without the tenant-wide permission, a token and a scoped holder",
       %{a: a, u: u} do
    for roles <- [["TASK_WORKER"], ["TENANT_AUDITOR"], []] do
      assert call(a, u, :get, "/", nil, roles).status == 403
      assert call(a, u, :post, "/", %{"name" => "X1", "permissions" => []}, roles).status == 403
      assert call(a, u, :put, "/X1", %{"permissions" => []}, roles).status == 403
      assert call(a, u, :delete, "/X1", nil, roles).status == 403
    end

    # an API token is refused even with the role
    assert call(a, u, :get, "/", nil, ["TENANT_ADMIN"], :api_token).status == 403
    assert tenant_custom_roles_list(a) == []
  end

  test "R-2b a scoped holder of the permission (nodes, not tenant-wide) is refused", %{a: a, u: u} do
    scoped = %Letflow.Api.Scope.Grants{
      user_id: u.id,
      rows_by_role: %{
        "TENANT_ADMIN" => [%{tenant_wide: false, scope_node_id: Ecto.UUID.generate()}]
      }
    }

    resp =
      conn(:get, "/")
      |> assign(:auth_context, %{
        user_id: u.id,
        tenant_id: a.tenant_id,
        roles: ["TENANT_ADMIN"],
        credential: :oidc,
        scope_grants: scoped
      })
      |> assign(:scoped_opts, prefix: a.schema_name)
      |> assign(:trace_id, "t4706-trace")
      |> R.call(@opts)

    assert resp.status == 403
  end

  test "R-3 no escalation through the API: a refused permission is 422 and named", %{a: a, u: u} do
    for bad <- ["TenantsManage", "UsersGroupsRolesManage", "MadeUpPermissionAtom"] do
      r = call(a, u, :post, "/", %{"name" => "BAD1", "permissions" => ["HrAccess", bad]})
      assert r.status == 422
      assert json(r)["permissions"] == [bad]
    end

    assert call(a, u, :post, "/", %{"name" => "OK1", "permissions" => ["HrAccess"]}).status == 201
    r = call(a, u, :put, "/OK1", %{"permissions" => ["TenantsManage"]})
    assert r.status == 422
    assert call(a, u, :post, "/", %{"name" => "BAD2", "permissions" => "HrAccess"}).status == 422
    assert [%{"permissions" => ["HrAccess"]}] = json(call(a, u, :get, "/"))["roles"]
  end

  test "R-4 name collision: built-in, routing and duplicate names are refused", %{a: a, u: u} do
    for name <- ["TASK_WORKER", "TENANT_ADMIN", "PLATFORM_ADMIN"] do
      assert call(a, u, :post, "/", %{"name" => name, "permissions" => []}).status == 422
    end

    {:ok, group} = Identity.create_group(%{"name" => "routing-grp"}, prefix: a.schema_name)

    {:ok, _} =
      RoleRegistry.upsert_role("approvers", :process_routing_role, group.id,
        prefix: a.schema_name
      )

    assert call(a, u, :post, "/", %{"name" => "approvers", "permissions" => []}).status == 409
    assert call(a, u, :post, "/", %{"name" => "DUP1", "permissions" => []}).status == 201
    assert call(a, u, :post, "/", %{"name" => "DUP1", "permissions" => []}).status == 409
  end

  test "R-5 delete is refused while a group is bound, and goes with unbind=true", %{a: a, u: u} do
    assert call(a, u, :post, "/", %{"name" => "BOUND1", "permissions" => ["HrAccess"]}).status ==
             201

    {:ok, group} = Identity.create_group(%{"name" => "grp-bound"}, prefix: a.schema_name)
    {:ok, _} = RoleRegistry.upsert_role("BOUND1", :platform_role, group.id, prefix: a.schema_name)

    assert [%{"bound_groups" => 1}] = json(call(a, u, :get, "/"))["roles"]
    assert call(a, u, :delete, "/BOUND1").status == 409

    r = unbind_delete(a, u, "BOUND1")
    assert r.status == 200
    refute RoleRegistry.list_roles(prefix: a.schema_name) |> Enum.any?(&(&1.name == "BOUND1"))

    {:ok, %{items: items}} =
      Letflow.Audit.list_entries(%{
        prefix: a.schema_name,
        page_size: 100,
        resource_type: "tenant_custom_role"
      })

    assert Enum.any?(items, &(inspect(&1.after_state) =~ "unbound_groups"))
  end

  test "R-6 a tenant never sees another tenant's custom roles", %{a: a, b: b, u: u, ub: ub} do
    assert call(a, u, :post, "/", %{"name" => "ONLY_A", "permissions" => []}).status == 201
    assert json(call(b, ub, :get, "/"))["roles"] == []
    assert call(b, ub, :put, "/ONLY_A", %{"permissions" => []}).status == 404
    assert call(b, ub, :delete, "/ONLY_A").status == 404
    assert [%{"name" => "ONLY_A"}] = json(call(a, u, :get, "/"))["roles"]
  end

  test "R-7 every write has one audit line", %{a: a, u: u} do
    assert call(a, u, :post, "/", %{"name" => "AUD1", "permissions" => []}).status == 201
    assert call(a, u, :put, "/AUD1", %{"permissions" => ["HrAccess"]}).status == 200
    assert call(a, u, :delete, "/AUD1").status == 200
    assert call(a, u, :post, "/", %{"name" => "TASK_WORKER", "permissions" => []}).status == 422

    {:ok, %{items: items}} =
      Letflow.Audit.list_entries(%{
        prefix: a.schema_name,
        page_size: 100,
        resource_type: "tenant_custom_role"
      })

    assert length(items) == 3
    assert Enum.all?(items, &(&1.actor_id == u.id))
  end

  test "R-8 the grantable list names each permission and its module", %{a: a, u: u} do
    r = call(a, u, :get, "/grantable")
    assert r.status == 200
    list = json(r)["grantable"]
    assert %{"id" => "HrAccess", "module" => "hr"} in list
    ids = Enum.map(list, & &1["id"])
    refute "TenantsManage" in ids
    refute "UsersGroupsRolesManage" in ids
    assert ids == Enum.map(Letflow.Api.Authorization.grantable_custom(), &Atom.to_string/1)
  end

  defp unbind_delete(t, u, name) do
    conn(:delete, "/#{name}?unbind=true")
    |> fetch_query_params()
    |> assign(:auth_context, %{
      user_id: u.id,
      tenant_id: t.tenant_id,
      roles: ["TENANT_ADMIN"],
      credential: :oidc,
      scope_grants: grants(u, ["TENANT_ADMIN"])
    })
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4706-trace")
    |> R.call(@opts)
  end

  defp tenant_custom_roles_list(t), do: Letflow.Api.TenantCustomRoles.list(t.schema_name)
end
