defmodule Letflow.Api.ApprovalRoutesManageTest do
  @moduledoc """
  T-4219 (BP-PLATFORM-39 part A), P-1: the permission `:ApprovalRoutesManage` is the last core permission,
  tenant scope, held by TENANT_ADMIN only, not grantable, both routes carry its key. Pure: `async: true`.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Api.Authorization

  @perm :ApprovalRoutesManage

  test "P-1 last core permission, tenant scope, both routes carry the key" do
    assert Enum.at(Authorization.core_permissions(), -3) == @perm
    assert Authorization.permission_scope(@perm) == :tenant
    assert Authorization.required_permission(@perm) == @perm
    assert Authorization.endpoint_policy_key("GET", "/approval-routes") == @perm
    assert Authorization.endpoint_policy_key("PUT", "/approval-routes/:module") == @perm
  end

  test "P-1 holders are TENANT_ADMIN only; PLATFORM_ADMIN refused in both tenants; not grantable" do
    holders = for r <- Authorization.roles(), Authorization.role_allows?(r, @perm), do: r
    assert holders == [:TENANT_ADMIN]

    for flag <- [true, false] do
      assert Authorization.has_permission_in_scope?([:TENANT_ADMIN], @perm, flag)
      refute Authorization.has_permission_in_scope?([:PLATFORM_ADMIN], @perm, flag)
      refute Authorization.has_permission_in_scope?([:TENANT_AUDITOR], @perm, flag)
    end

    refute @perm in (Authorization.grantable() |> Map.values() |> List.flatten())
  end
end
