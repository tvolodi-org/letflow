defmodule Letflow.Api.HrAccessTest do
  @moduledoc """
  T-4373 (HR build slice 1, P-1, D-276 option A): the Chief HR Officer permission `:HrAccess`.

    * H1 the atom: a core permission, tenant scope, resolves to itself;
    * H2 no built-in role holds it: the tenant administrator and the platform administrator are
      carved out of their catch-alls (the second carve-out after `:TasksWorkInScope`);
    * H3 the administrator may grant it: it is grantable to EVERY tenant-assignable role (T-4555,
      owner D-276 point 1, 14 Dec 2026 -- the HR module follows the normal model, there is no
      parallel list of people), the overlay adds it to the role it names, and a platform role is
      never grantable;
    * H4 the carve-out is narrow: every other permission of both admin roles is unchanged.

  Pure (no database): `async: true` is safe.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Api.Authorization

  @perm :HrAccess

  test "H1 a restricted permission of module hr (T-4645), tenant scope, resolves to itself" do
    refute @perm in Authorization.core_permissions()
    assert @perm in Letflow.Modules.Catalog.permissions()
    assert Letflow.Modules.Catalog.restricted_permission?(@perm)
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

  test "H3 with the grant the administrator is allowed to give a role; no platform role" do
    assert %{TENANT_ADMIN: [@perm]} == Authorization.sanitize_overlay(%{TENANT_ADMIN: [@perm]})
    overlay = %{TENANT_ADMIN: [@perm]}

    assert Authorization.has_permission_in_scope?([:TENANT_ADMIN], @perm, false, overlay)
    assert Authorization.role_allows?(:TENANT_ADMIN, @perm, overlay)

    # T-4555 (owner D-276 point 1, 14 Dec 2026): the HR permission follows the NORMAL model --
    # the tenant administrator gives a ROLE a permission and every user who holds that role gets
    # the HR menu, the HR processes and the HR data. So every tenant-assignable role may carry
    # it, and the grant reaches the user through the role he holds.
    for role <-
          Authorization.roles() --
            ([:PLATFORM_ADMIN, :AGENT_RUNNER, :CANDIDATE] ++
               [:MES_OPERATOR, :MES_SHIFT_LEAD, :MES_QC_ANALYST, :MES_QA_RELEASER]) do
      assert Authorization.sanitize_overlay(%{role => [@perm]}) == %{role => [@perm]},
             inspect(role)

      assert Authorization.role_allows?(role, @perm, %{role => [@perm]}), inspect(role)

      assert Authorization.has_permission_in_scope?([role], @perm, false, %{role => [@perm]}),
             inspect(role)
    end

    # a platform role is never grantable (the four MES roles of REQ-936 hold no grantable list
    # yet; their grants come with the later M10 tasks), and a forged overlay is clamped
    for role <-
          [:PLATFORM_ADMIN, :AGENT_RUNNER, :CANDIDATE] ++
            [:MES_OPERATOR, :MES_SHIFT_LEAD, :MES_QC_ANALYST, :MES_QA_RELEASER] do
      assert Authorization.sanitize_overlay(%{role => [@perm]}) == %{}, inspect(role)
      refute Authorization.role_allows?(role, @perm, %{role => [@perm]}), inspect(role)
    end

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
                 :TimeCodesManage,
                 :ProcessBindingsManage
               ],
             inspect(p)
    end

    assert Authorization.role_allows?(:TENANT_ADMIN, :TenantSecurityManage)
    assert Authorization.role_allows?(:TENANT_ADMIN, :DataExport)
    refute Authorization.role_allows?(:TENANT_ADMIN, :TasksWorkInScope)
  end
end
