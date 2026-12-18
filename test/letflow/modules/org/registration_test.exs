defmodule Letflow.Modules.Org.RegistrationTest do
  @moduledoc """
  GH #2661 / REQ-473 AC2 (spec `test/specs/GH-2661.md`, tests R-01..R-04): the `org` manifest is
  accepted by `Catalog.validate/1` and the entry module is registered with the Catalog.

  Pure: no database. `async: true`.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Modules.Catalog

  @four [
    "org_employee",
    "org_legal_entity",
    "org_position",
    "org_site",
    "org_unit",
    "org_unit_membership"
  ]

  test "R-01: Catalog.validate/1 accepts the org manifest" do
    assert Catalog.validate(Letflow.Modules.Org.manifest()) == :ok
  end

  test "R-02: the manifest is id org, no dependencies, and manages exactly the six types" do
    manifest = Letflow.Modules.Org.manifest()

    assert manifest.id == "org"
    assert manifest.depends_on == []
    assert Enum.sort(manifest.manages_entity_types) == @four
    assert manifest.pack == "modules/org/pack.json"

    assert Letflow.Modules.Catalog.permissions_of(manifest) == [
             :OrgStructureWrite,
             :OrgEmployeesWrite
           ]

    assert manifest.role_grants == %{}
  end

  test "R-03: the manifest's managed list equals the private @types list on_install/3 activates" do
    # `@types` is a private module attribute (defmanifest takes literals, so the manifest list
    # cannot reference it); read its literal from the source, the one place both lists live.
    source = File.read!(Path.join([File.cwd!(), "lib", "letflow", "modules", "org", "org.ex"]))
    [_, types_block] = Regex.run(~r/@types \[(.*?)\]/s, source)
    types = Regex.scan(~r/"([a-z_]+)"/, types_block) |> Enum.map(&List.last/1)

    assert types == Letflow.Modules.Org.manifest().manages_entity_types
  end

  test "R-05: scope_declarations equals exactly the five entries of decision 0051 M4 (REQ-643)" do
    declared = Letflow.Modules.Org.manifest().scope_declarations

    assert declared == %{
             "org_legal_entity" => :tenant_wide,
             "org_site" => :tenant_wide,
             "org_unit" => :tenant_wide,
             "org_position" => {:column, "org_unit_id"},
             "org_employee" => {:column, "org_unit_id"}
           }

    refute Map.has_key?(declared, "org_unit_membership")
    assert Catalog.validate(Letflow.Modules.Org.manifest()) == :ok
    assert Letflow.Modules.Org.manifest().version == "0.3.0"
  end

  test "REQ-665 M1: two write permissions, 17 route policies, the router, no role grants" do
    m = Letflow.Modules.Org.manifest()
    assert Letflow.Modules.Catalog.permissions_of(m) == [:OrgStructureWrite, :OrgEmployeesWrite]
    assert m.role_grants == %{}
    assert Letflow.Modules.Org.router() == Letflow.Modules.Org.Router
    assert length(Letflow.Modules.Catalog.route_policies_of(m)) == 17
    assert length(Enum.uniq(Letflow.Modules.Catalog.route_policies_of(m))) == 17

    structure = ~w(legal-entities sites units)

    for {_method, path, atom} <- Letflow.Modules.Catalog.route_policies_of(m) do
      [resource | _] = path |> String.split("/", trim: true)
      expected = if resource in structure, do: :OrgStructureWrite, else: :OrgEmployeesWrite
      assert atom == expected, path
    end
  end

  test "R-04: Catalog.entry_modules/0 includes the Org module and fetch/1 resolves it" do
    assert Letflow.Modules.Org in Catalog.entry_modules()
    assert Catalog.fetch("org") == {:ok, Letflow.Modules.Org}
  end
end
