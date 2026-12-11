defmodule Letflow.Api.HrAccessTest do
  @moduledoc """
  T-4373 (HR build slice 1, P-1, D-276 option A): the Chief HR Officer permission `:HrAccess`.

    * H1 the atom: last core permission, tenant scope, resolves to itself;
    * H2 no built-in role holds it: the tenant administrator and the platform administrator are
      carved out of their catch-alls (the second carve-out after `:TasksWorkInScope`);
    * H3 the administrator may grant it: it is grantable under TENANT_ADMIN, the overlay adds it,
      and the overlay never adds it to another role;
    * H4 the carve-out is narrow: every other permission of both admin roles is unchanged.

  Pure (no database): `async: true` is safe.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Api.Authorization

  @perm :HrAccess

  test "H1 last core permission, tenant scope, resolves to itself" do
    assert List.last(Authorization.core_permissions()) == @perm
    assert Authorization.permission_scope(@perm) == :tenant
    assert Authorization.required_permission(@perm) == @perm
  end

  test "H2 no built-in role holds it; the administrator is refused without a grant" do
    holders = for r <- Authorization.roles(), Authorization.role_allows?(r, @perm), do: r
    assert holders == []

    refute Authorization.has_permission_in_scope?([:TENANT_ADMIN], @perm, false)
    refute Authorization.has_permission_in_scope?([:TENANT_ADMIN], @perm, true)
    refute Authorization.has_permission_in_scope?([:PLATFORM_ADMIN], @perm, true)
    refute Authorization.has_permission_in_scope?([:TENANT_ADMIN], @perm, false, %{})
  end

  test "H3 with the grant the administrator is allowed; other roles cannot be granted it" do
    assert %{TENANT_ADMIN: [@perm]} == Authorization.sanitize_overlay(%{TENANT_ADMIN: [@perm]})
    overlay = %{TENANT_ADMIN: [@perm]}

    assert Authorization.has_permission_in_scope?([:TENANT_ADMIN], @perm, false, overlay)
    assert Authorization.role_allows?(:TENANT_ADMIN, @perm, overlay)

    # the grant does not leak to another role, and a forged overlay is clamped
    for role <- Authorization.roles() -- [:TENANT_ADMIN] do
      refute Authorization.role_allows?(role, @perm, %{role => [@perm]}), inspect(role)
    end

    assert Authorization.sanitize_overlay(%{PLATFORM_ADMIN: [@perm]}) == %{}
    # the admin cannot grant himself anything else through this entry
    assert Authorization.sanitize_overlay(%{TENANT_ADMIN: [:TenantSecurityManage]}) == %{}
  end

  test "H4 the carve-out changes no other permission of the two admin roles" do
    others = Authorization.core_permissions() -- [@perm]

    for p <- others do
      assert Authorization.role_allows?(:PLATFORM_ADMIN, p) ==
               p not in [
                 :TasksWorkInScope,
                 :TenantSecurityManage,
                 :TasksReassignRouted,
                 :ApprovalRulesManage,
                 :ApprovalRoutesManage,
                 :LedgerSettingsManage,
                 :TimeCodesManage
               ],
             inspect(p)
    end

    assert Authorization.role_allows?(:TENANT_ADMIN, :TenantSecurityManage)
    assert Authorization.role_allows?(:TENANT_ADMIN, :DataExport)
    refute Authorization.role_allows?(:TENANT_ADMIN, :TasksWorkInScope)
  end
end
