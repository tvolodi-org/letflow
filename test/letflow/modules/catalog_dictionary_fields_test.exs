defmodule Letflow.Modules.CatalogDictionaryFieldsTest do
  @moduledoc """
  T-4788: the manifest key `:dictionary_fields` (Catalog rule 21) and `Letflow.Dictionaries.usage_in/2`.
  Pure, no database.
  """

  use ExUnit.Case, async: true

  alias Letflow.Dictionaries
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.ManifestHash

  defp manifest do
    %{
      id: "probe",
      version: "0.1.0",
      depends_on: [],
      pack: nil,
      permissions: [],
      role_grants: %{},
      required_roles: [],
      settings_schema: nil,
      route_policies: [],
      manages_entity_types: ["probe_a"]
    }
  end

  defp decl(over \\ %{}),
    do: Map.merge(%{entity_type: "probe_a", field: "nationality", dictionary: "countries"}, over)

  defp with_fields(value), do: Map.put(manifest(), :dictionary_fields, value)

  test "valid: absent, empty and a declared field; the hash is unchanged" do
    assert Catalog.validate(manifest()) == :ok
    assert Catalog.validate(with_fields([])) == :ok
    assert Catalog.validate(with_fields([decl()])) == :ok
    assert ManifestHash.compute(with_fields([decl()])) == ManifestHash.compute(manifest())
  end

  test "an unknown dictionary code is a clear manifest error" do
    assert Catalog.validate(with_fields([decl(%{dictionary: "planets"})])) ==
             {:error, {:unknown_dictionary, "planets"}}
  end

  test "a malformed value is refused without raising" do
    for bad <- [
          [decl(%{entity_type: "other"})],
          [decl(%{field: ""})],
          [Map.delete(decl(), :field)],
          [Map.put(decl(), :extra, 1)],
          ["countries"]
        ] do
      assert Catalog.validate(with_fields(bad)) ==
               {:error, {:invalid_dictionary_fields, hd(bad)}}
    end

    assert Catalog.validate(with_fields("x")) == {:error, {:invalid_dictionary_fields, "x"}}
  end

  test "usage_in lists only the fields of the asked dictionary, sorted; unknown code refused" do
    other = %{manifest() | id: "aaa"} |> Map.put(:dictionary_fields, [decl()])

    mine =
      with_fields([
        decl(%{field: "z"}),
        decl(%{field: "citizenship"}),
        decl(%{dictionary: "education_levels", field: "edu"})
      ])

    assert {:ok, %{fields: fields, countries: countries}} =
             Dictionaries.usage_in("countries", [mine, other])

    assert fields == [
             %{module: "aaa", entity_type: "probe_a", field: "nationality"},
             %{module: "probe", entity_type: "probe_a", field: "citizenship"},
             %{module: "probe", entity_type: "probe_a", field: "z"}
           ]

    assert "KZ" in countries

    assert {:ok, %{fields: [_], countries: []}} =
             Dictionaries.usage_in("education_levels", [mine])

    assert {:ok, %{fields: []}} = Dictionaries.usage_in("state_organizations", [mine])
    assert {:error, {:dictionary_unknown, _}} = Dictionaries.usage_in("nope", [mine])
  end
end
