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

  describe "the real modules keep their document types closed" do
    test "every managed type that carries a lifecycle, and every part of one, is closed" do
      checked =
        for entry_module <- Catalog.entry_modules(),
            manifest = entry_module.manifest(),
            pack_path = Map.get(manifest, :pack),
            is_binary(pack_path),
            # the platform modules under priv/modules; the test fixtures under priv/module_fixtures
            String.starts_with?(pack_path, "modules/"),
            {entity_type, _definition} <- document_types(pack_definitions(pack_path)),
            do: {manifest.id, entity_type}

      assert checked != []

      for {module_id, entity_type} <- checked do
        assert Catalog.extensible?(module_id, entity_type) == false,
               "#{module_id} leaves #{entity_type} extensible"
      end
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

  # The rule the owner took (C2, 2 January 2027): a type that carries a lifecycle freezes with
  # its document, and every part of a document freezes with it, so a tenant may not add `x_`
  # fields to them until the module gives the freeze predicate (slice I2b). The rule is read
  # from the module's own pack, so the check does not depend on the manifest it tests.
  @lifecycle_fields ~w(status state)
  @lifecycle_stamps ~w(closed_at approved_at signed_at issued_at released_at submitted_at
                       archived_at cancelled_at posted_at decided_at sheet_signed_at
                       freeze_started_at)
  @internal_markers ~w(signer_id signer_role event_type action_taken)

  defp lifecycle?(fields) do
    Enum.any?(@lifecycle_fields ++ @lifecycle_stamps, &(&1 in fields)) or
      "document_id" in fields or "header_id" in fields or internal?(fields)
  end

  defp internal?(fields) do
    ("document_id" in fields and "mark" in fields) or
      Enum.any?(@internal_markers, &(&1 in fields)) or
      ("changed_at" in fields and "old_value" in fields)
  end

  defp pack_definitions(pack_path) do
    path = Path.join(Application.app_dir(:letflow, "priv"), pack_path)

    with {:ok, contents} <- File.read(path),
         {:ok, %{"entity_definitions" => definitions}} when is_list(definitions) <-
           Jason.decode(contents) do
      for %{"name" => name, "definition_json" => json} <- definitions,
          is_binary(name),
          is_map(json),
          do: {name, field_names(json)}
    else
      _other -> []
    end
  end

  defp field_names(json) do
    for %{"name" => name} <- Map.get(json, "fields", []), is_binary(name), do: name
  end

  # The document types of a pack: the types that carry a lifecycle and the types that are part
  # of one (a line, a mark, a signature). The second rule is a fixpoint, because a type that
  # names a document is part of it.
  defp document_types(definitions) do
    fields = Map.new(definitions)
    names = Map.keys(fields)

    closed =
      Enum.reduce(1..length(names), MapSet.new(), fn _, closed ->
        Enum.reduce(names, closed, fn name, acc ->
          if MapSet.member?(acc, name) do
            acc
          else
            own = Map.fetch!(fields, name)

            parts =
              Enum.filter(names, fn other ->
                MapSet.member?(acc, other) and (other <> "_id") in own
              end)

            if lifecycle?(own) or parts != [] do
              MapSet.put(acc, name)
            else
              acc
            end
          end
        end)
      end)

    for {name, own} <- definitions, MapSet.member?(closed, name), do: {name, own}
  end
end
