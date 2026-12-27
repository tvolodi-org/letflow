defmodule Letflow.KeycloakTenantRealmTemplateV4Test do
  @moduledoc """
  Drift test for the tenant realm template `priv/keycloak/provisioner/v4/tenant-realm.json`
  (REQ-936 part 2). v4 is v3 with the realm role list and the version changed; the role list is
  `Letflow.Api.Authorization.roles/0` minus `PLATFORM_ADMIN`, derived at run time.
  """
  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Api.Authorization
  alias Letflow.TenantProvisioner.RealmRequest

  @dir Path.expand("../../priv/keycloak/provisioner/v4", __DIR__)
  @template Path.join(@dir, "tenant-realm.json")
  @v3 Path.expand("../../priv/keycloak/provisioner/v3/tenant-realm.json", __DIR__)
  @request_src Path.expand("../../lib/letflow/tenant_provisioner/realm_request.ex", __DIR__)

  defp load(path), do: path |> File.read!() |> Jason.decode!()
  defp role_names(realm), do: Enum.map(realm["roles"]["realm"], & &1["name"])

  defp expected_roles do
    Authorization.roles() |> Enum.map(&Atom.to_string/1) |> List.delete("PLATFORM_ADMIN")
  end

  test "V4-1 roles of v4 equal Authorization.roles/0 minus PLATFORM_ADMIN (thirteen minus one)" do
    names = role_names(load(@template))
    assert length(Authorization.roles()) == 13
    assert Enum.sort(names) == Enum.sort(expected_roles())
    assert length(names) == 12
    assert length(Enum.uniq(names)) == 12
    refute "PLATFORM_ADMIN" in names

    for r <- ~w(MES_OPERATOR MES_SHIFT_LEAD MES_QC_ANALYST MES_QA_RELEASER),
        do: assert(r in names)
  end

  test "V4-2 v4 is v3 with the version and the role list changed" do
    assert Path.basename(@dir) == "v4"
    assert File.regular?(Path.join(@dir, "README.md"))
    v4 = load(@template)
    assert get_in(v4, ["attributes", "templateVersion"]) == "4"

    v3 = load(@v3)

    stripped =
      v4
      |> put_in(["attributes", "templateVersion"], "3")
      |> put_in(["roles", "realm"], v3["roles"]["realm"])

    assert stripped == v3
  end

  test "V4-3 the template path of realm_request.ex is the v4 file; a new tenant's request carries the MES roles" do
    assert File.read!(@request_src) =~ ~s(provisioner/v4/tenant-realm.json", __DIR__)
    refute File.read!(@request_src) =~ ~s(provisioner/v3/tenant-realm.json", __DIR__)

    names = role_names(RealmRequest.template())

    for r <- ~w(MES_OPERATOR MES_SHIFT_LEAD MES_QC_ANALYST MES_QA_RELEASER),
        do: assert(r in names)
  end
end
