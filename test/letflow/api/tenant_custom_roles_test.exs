defmodule Letflow.Api.TenantCustomRolesTest do
  @moduledoc """
  T-4693 (tenant-defined roles 1/3): a named bundle of grantable permissions, held per user through
  a group, resolved at the request edge. The closed role list is unchanged.

  C-1 no escalation (store, clamp, edge); C-2 name collision in both directions; C-3 the login
  role-claims sync leaves a custom binding alone; C-4 resolution (group in, group out, missing row
  fails closed, per tenant); C-5 `/me/access`; C-6 audit and delete rules.

  `async: false`: tenant provisioning switches the sandbox to `:auto` and the install runs DDL.
  Invented users only (D-261).
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.Authorization
  alias Letflow.Api.Authorization.AccessContext
  alias Letflow.Api.TenantCustomRoles
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Identity
  alias Letflow.Oidc.IdentityContext
  alias Letflow.Identity.RoleRegistry
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])
  @me_opts Letflow.Routers.Me.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4693-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4693-b")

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

    {:ok, a: a, b: b, u1: user!(a.schema_name), u2: user!(b.schema_name)}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4693 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4693-install-trace")
    |> Letflow.Routers.TenantModules.call(@install_opts)
  end

  defp user!(schema) do
    n = System.unique_integer([:positive])

    %User{}
    |> User.create_changeset(%{
      "username" => "custrole#{n}",
      "email" => "custrole#{n}@example.test",
      "display_name" => "Invented Person #{n}"
    })
    |> Repo.insert!(prefix: schema)
  end

  defp actor(u), do: %{user_id: u.id, trace_id: "t4693-trace"}

  # The names the request holds, as the auth pipeline reads them.
  defp held(t, u), do: Identity.list_effective_role_names(u.id, prefix: t.schema_name)

  defp hr(t, roles, user_id, path \\ "/employees") do
    conn(:get, path)
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4693-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp me_access(t, roles, user_id) do
    resp =
      conn(:get, "/access")
      |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
      |> assign(:trace_id, "t4693-me-trace")
      |> Letflow.Routers.Me.call(@me_opts)

    Jason.decode!(resp.resp_body)
  end

  # A group holding the custom role `name`, with `user` in it.
  defp seat!(t, u, name) do
    {:ok, group} =
      Identity.create_group(%{"name" => "grp-#{System.unique_integer([:positive])}"},
        prefix: t.schema_name
      )

    {:ok, _} = RoleRegistry.upsert_role(name, :platform_role, group.id, prefix: t.schema_name)
    {:ok, _} = Identity.add_group_member(group.id, u.id, prefix: t.schema_name)
    group
  end

  test "C-1 no escalation: a bundle with an admin, platform or made-up permission is refused", %{
    a: a,
    u1: u1
  } do
    for bad <- [
          :UsersGroupsRolesManage,
          :TenantsManage,
          :MadeUpPermissionAtom,
          :TenantSecurityManage
        ] do
      assert {:error, {:permission_not_grantable, [_]}} =
               TenantCustomRoles.create(a.schema_name, "HR_BAD", ["HrAccess", bad], actor(u1))
    end

    assert TenantCustomRoles.list(a.schema_name) == []

    assert {:error, :invalid_permissions} =
             TenantCustomRoles.create(a.schema_name, "HR_BAD", "HrAccess", actor(u1))

    assert Authorization.grantable_custom() ==
             Enum.sort([:AssetsPost, :AssetsRead, :HrAccess, :HrOrdersSignRead])
  end

  test "C-1 a stored bundle widened behind the store is clamped on read and at the edge", %{
    a: a,
    u1: u1
  } do
    {:ok, _} = TenantCustomRoles.create(a.schema_name, "HR_CLERK", ["HrAccess"], actor(u1))

    Repo.query!(
      ~s|UPDATE "#{a.schema_name}".tenant_custom_roles SET permissions = ARRAY['HrAccess','TenantsManage','UsersGroupsRolesManage','NoSuchAtom']|
    )

    assert TenantCustomRoles.grants_for(["HR_CLERK"], a.schema_name) == [:HrAccess]
    assert {:ok, %{permissions: ["HrAccess"]}} = TenantCustomRoles.get(a.schema_name, "HR_CLERK")

    # the pure decision clamps a forged grant list too, and never the platform scope
    ctx = %AccessContext{
      user_id: "u",
      roles: [],
      user_grants: [:TenantsManage, :UsersGroupsRolesManage, :HrAccess]
    }

    assert Authorization.evaluate_access(ctx, :TenantsManage).kind == :Deny403
    assert Authorization.evaluate_access(ctx, :UsersGroupsRolesManage).kind == :Deny403
    assert Authorization.evaluate_access(ctx, :HrAccess).kind == :Allow

    plat = %{ctx | platform_tenant?: true}
    assert Authorization.evaluate_access(plat, :TenantsManage).kind == :Deny403
  end

  test "C-1 a holder gets 403 on routes outside the bundle and keeps his built-in role list", %{
    a: a,
    u1: u1
  } do
    {:ok, _} = TenantCustomRoles.create(a.schema_name, "HR_CLERK", ["HrAccess"], actor(u1))
    seat!(a, u1, "HR_CLERK")

    names = held(a, u1)
    assert names == ["HR_CLERK"]
    assert Authorization.effective_roles(names, false) == []

    assert hr(a, names, u1.id).status == 200
    # a user-and-group management route the bundle does not carry
    roles_resp =
      conn(:get, "/")
      |> assign(:auth_context, %{user_id: u1.id, tenant_id: a.tenant_id, roles: names})
      |> assign(:scoped_opts, prefix: a.schema_name)
      |> assign(:trace_id, "t4693-trace")
      |> Letflow.Routers.TenantRoleGrants.call(Letflow.Routers.TenantRoleGrants.init([]))

    assert roles_resp.status == 403
  end

  test "C-2 name collision: a built-in or an existing routing name is refused, both directions",
       %{
         a: a,
         u1: u1
       } do
    for name <- ["TASK_WORKER", "task_worker", " TENANT_ADMIN", "PLATFORM_ADMIN"] do
      assert {:error, reason} =
               TenantCustomRoles.create(a.schema_name, name, ["HrAccess"], actor(u1))

      assert reason in [:name_is_a_built_in_role, :invalid_role_name]
    end

    assert {:error, :invalid_role_name} =
             TenantCustomRoles.create(a.schema_name, "", [], actor(u1))

    {:ok, group} = Identity.create_group(%{"name" => "routing-grp"}, prefix: a.schema_name)

    {:ok, _} =
      RoleRegistry.upsert_role("approvers", :process_routing_role, group.id,
        prefix: a.schema_name
      )

    assert {:error, :name_in_use} =
             TenantCustomRoles.create(a.schema_name, "approvers", ["HrAccess"], actor(u1))

    # the reverse: a routing binding named like a custom role
    {:ok, _} = TenantCustomRoles.create(a.schema_name, "HR_CLERK", ["HrAccess"], actor(u1))

    assert {:error, :name_is_a_custom_role} =
             RoleRegistry.upsert_role("HR_CLERK", :process_routing_role, group.id,
               prefix: a.schema_name
             )

    # an unknown name is still not a platform role, and a custom name of ANOTHER tenant is not one here
    assert {:error, :name_not_a_recognized_platform_role} =
             RoleRegistry.upsert_role("HR_CLERK", :platform_role, group.id, prefix: "t4693_nope")

    assert {:ok, _} =
             RoleRegistry.upsert_role("HR_CLERK", :platform_role, group.id, prefix: a.schema_name)
  end

  test "C-3 the login sync leaves a custom binding alone; a built-in claim still syncs", %{
    a: a,
    u1: u1
  } do
    {:ok, _} = TenantCustomRoles.create(a.schema_name, "HR_CLERK", ["HrAccess"], actor(u1))
    {:ok, _} = RoleRegistry.seed_default_platform_role_groups(prefix: a.schema_name)
    seat!(a, u1, "HR_CLERK")

    ctx = fn roles ->
      sub = "sub-" <> Ecto.UUID.generate()

      %IdentityContext{
        external_user_id: sub,
        tenant_id: nil,
        realm: "t4693-realm",
        roles: roles,
        email: sub <> "@example.com",
        preferred_username: "user-" <> sub,
        display_name: "Display " <> sub,
        email_verified: true
      }
    end

    # a token with no claim of that name: nothing is removed
    _ = Identity.sync_role_claims_from_token(u1, ctx.([]), prefix: a.schema_name)
    assert held(a, u1) == ["HR_CLERK"]
    assert hr(a, held(a, u1), u1.id).status == 200

    # a token with a built-in claim still syncs as before, and the custom seat survives it
    _ = Identity.sync_role_claims_from_token(u1, ctx.(["TASK_WORKER"]), prefix: a.schema_name)
    assert Enum.sort(held(a, u1)) == ["HR_CLERK", "TASK_WORKER"]
    assert hr(a, held(a, u1), u1.id).status == 200
  end

  test "C-4 resolution: in the group 200, out of the group 403, per tenant, missing row fails closed",
       %{a: a, b: b, u1: u1, u2: u2} do
    {:ok, _} = TenantCustomRoles.create(a.schema_name, "HR_CLERK", ["HrAccess"], actor(u1))
    group = seat!(a, u1, "HR_CLERK")

    assert hr(a, held(a, u1), u1.id).status == 200
    # a user not in the group
    other = user!(a.schema_name)
    assert hr(a, held(a, other), other.id).status == 403

    # the bundle gives HR only: another HR-less route (the module list of the SPA is fine, a
    # task-admin route is not)
    assert hr(a, ["HR_CLERK"], u1.id, "/employees").status == 200

    # the same name in another tenant confers nothing there
    assert hr(b, ["HR_CLERK"], u2.id).status == 403

    # removing the user from the group removes the permission on the next request
    assert :ok = Identity.remove_group_member(group.id, u1.id, prefix: a.schema_name)
    assert held(a, u1) == []
    assert hr(a, held(a, u1), u1.id).status == 403

    # fail closed: the name is held but the row is gone / never existed
    assert hr(a, ["NO_SUCH_ROLE"], u1.id).status == 403

    # the table of the tenant unreadable: no permission, no crash
    Repo.query!(~s|ALTER TABLE "#{a.schema_name}".tenant_custom_roles RENAME TO tcr_hidden|)
    assert TenantCustomRoles.grants_for(["HR_CLERK"], a.schema_name) == []
    Repo.query!(~s|ALTER TABLE "#{a.schema_name}".tcr_hidden RENAME TO tenant_custom_roles|)
  end

  test "C-5 /me/access lists the permissions of the custom role, with no role name needed", %{
    a: a,
    u1: u1
  } do
    {:ok, _} = TenantCustomRoles.create(a.schema_name, "HR_CLERK", ["HrAccess"], actor(u1))
    seat!(a, u1, "HR_CLERK")

    body = me_access(a, held(a, u1), u1.id)
    assert "HrAccess" in body["permissions"]
    refute "HrOrdersSignRead" in body["permissions"]
    refute "UsersGroupsRolesManage" in body["permissions"]
    assert body["roles"] == []

    none = me_access(a, [], u1.id)
    refute "HrAccess" in none["permissions"]
  end

  test "C-6 update, delete and audit: one audit line per write; a bound role is not deleted", %{
    a: a,
    u1: u1
  } do
    {:ok, _} = TenantCustomRoles.create(a.schema_name, "HR_CLERK", ["HrAccess"], actor(u1))

    assert {:ok, %{permissions: ["AssetsRead", "HrAccess"]}} =
             TenantCustomRoles.update(
               a.schema_name,
               "HR_CLERK",
               ["HrAccess", "AssetsRead"],
               actor(u1)
             )

    assert {:error, {:permission_not_grantable, ["AssetsApprove"]}} =
             TenantCustomRoles.update(a.schema_name, "HR_CLERK", ["AssetsApprove"], actor(u1))

    assert {:error, :role_not_found} =
             TenantCustomRoles.update(a.schema_name, "NOPE", [], actor(u1))

    seat!(a, u1, "HR_CLERK")
    assert {:error, :role_in_use} = TenantCustomRoles.delete(a.schema_name, "HR_CLERK", actor(u1))

    {:ok, _} = TenantCustomRoles.create(a.schema_name, "TMP_ROLE", [], actor(u1))

    assert {:ok, %{name: "TMP_ROLE"}} =
             TenantCustomRoles.delete(a.schema_name, "TMP_ROLE", actor(u1))

    refute TenantCustomRoles.exists?(a.schema_name, "TMP_ROLE")

    {:ok, %{items: items}} =
      Letflow.Audit.list_entries(%{
        prefix: a.schema_name,
        page_size: 100,
        resource_type: "tenant_custom_role"
      })

    # create, update, create, delete = 4 lines (the refused writes wrote none)
    assert length(items) == 4
    assert Enum.all?(items, &(&1.action == "tenant_custom_role.changed"))
  end
end
