defmodule Letflow.Modules.CatalogExtensibleTest do
  @moduledoc """
  REQ-550 slice I6 (decision 0067 OP-1 and R0): the catalog flag that closes a managed type to
  the tenant `x_` layer (`:non_extensible_entity_types`, rule 22) and the rule that a module may
  not use an `x_` field or validation key (rule 23 of `Catalog.validate/2`).

  Pure, no database: `Catalog` reads only the compiled manifests and the module's own pack file.
  """

  use ExUnit.Case, async: true

  alias Letflow.Modules.Catalog

  defp manifest(overrides) do
    Map.merge(
      %{
        id: "x_key_probe",
        version: "0.1.0",
        depends_on: [],
        pack: nil,
        permissions: [],
        role_grants: %{},
        required_roles: [],
        settings_schema: nil,
        route_policies: [],
        manages_entity_types: ["x_key_type"]
      },
      overrides
    )
  end

  describe "rule 22: the opt-OUT list of the module" do
    test "absent, empty and a name the module manages are accepted" do
      assert Catalog.validate(manifest(%{})) == :ok
      assert Catalog.validate(manifest(%{non_extensible_entity_types: []})) == :ok

      assert Catalog.validate(manifest(%{non_extensible_entity_types: ["x_key_type"]})) == :ok
    end

    test "a name the module does not manage is refused with the whole list" do
      assert Catalog.validate(manifest(%{non_extensible_entity_types: ["other_type"]})) ==
               {:error, {:invalid_non_extensible_entity_types, ["other_type"]}}
    end

    test "a name outside the managed-name format, a duplicate and a non-list are refused" do
      assert Catalog.validate(manifest(%{non_extensible_entity_types: ["X-Bad"]})) ==
               {:error, {:invalid_non_extensible_entity_types, ["X-Bad"]}}

      assert Catalog.validate(
               manifest(%{non_extensible_entity_types: ["x_key_type", "x_key_type"]})
             ) ==
               {:error, {:invalid_non_extensible_entity_types, ["x_key_type", "x_key_type"]}}

      assert Catalog.validate(manifest(%{non_extensible_entity_types: "x_key_type"})) ==
               {:error, {:invalid_non_extensible_entity_types, "x_key_type"}}
    end

    test "extensible?/2 closes one type of the module and leaves the others open" do
      assert Catalog.extensible?("fixture_managed", "fxm_uom") == false
      assert Catalog.extensible?("fixture_managed", "fxm_site") == true
      assert Catalog.extensible?("no_such_module", "fxm_uom") == true
    end
  end

  describe "rule 23: modules may not use x_ keys" do
    test "the x_ field and validation keys of a definition are found" do
      definitions = [
        %{
          "name" => "x_key_type",
          "definition_json" => %{
            "fields" => [%{"name" => "code"}, %{"name" => "x_tenant_field"}],
            "constraints" => [%{"name" => "x_tenant_constraint"}]
          }
        }
      ]

      assert Catalog.extension_keys(definitions) == [
               {"x_key_type", "x_tenant_field"},
               {"x_key_type", "x_tenant_constraint"}
             ]

      assert Catalog.validate_extension_keys(definitions) ==
               {:error, {:module_uses_extension_key, "x_key_type", "x_tenant_field"}}
    end

    test "a definition with no x_ key is accepted" do
      definitions = [
        %{"name" => "x_key_type", "definition_json" => %{"fields" => [%{"name" => "code"}]}}
      ]

      assert Catalog.extension_keys(definitions) == []
      assert Catalog.validate_extension_keys(definitions) == :ok
    end

    test "a malformed definition is skipped, never raised on" do
      assert Catalog.extension_keys([%{"name" => "t", "definition_json" => "not a map"}]) == []

      assert Catalog.extension_keys([%{"name" => "t", "definition_json" => %{"fields" => "x"}}]) ==
               []

      assert Catalog.extension_keys(["not a map"]) == []
    end

    test "a module whose pack uses an x_ key is refused" do
      assert Catalog.validate(manifest(%{pack: "module_fixtures/x_key_pack.json"})) ==
               {:error, {:module_uses_extension_key, "x_key_type", "x_tenant_field"}}
    end

    test "no registered module uses an x_ key" do
      for entry_module <- Catalog.entry_modules() do
        assert Catalog.validate(entry_module.manifest()) == :ok, inspect(entry_module)
      end
    end
  end
end
