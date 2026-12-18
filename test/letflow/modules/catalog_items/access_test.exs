defmodule Letflow.Modules.CatalogItems.AccessTest do
  @moduledoc """
  T-4685 (owner D-286, follow-up 2): the module's fast access test, the one the mapped selection
  names for a change of `priv/modules/catalog_items/access.json` or of the module's router. Compiled code
  and the checked-in file only, no database. The trunk's lists (the baseline) are in
  `test/letflow/modules/access_files_baseline_test.exs`; this file proves the file, the router, the
  catalog and the core agree: every route the router serves is a row of the file with the same
  permission, the manifest declares none of them, and each route classifies through
  `Authorization.endpoint_policy_key/2` to the permission the file names.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Api.Authorization
  alias Letflow.Modules.AccessFile
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.CatalogItems.Router

  defp declared do
    {:ok, access} = AccessFile.parse(File.read!("priv/modules/catalog_items/access.json"))

    for r <- access.routes, do: {r.method, r.path, String.to_existing_atom(r.permission)}
  end

  test "every route the router serves is a row of the file, with the same permission" do
    assert Enum.sort(Router.__authz_routes__()) == Enum.sort(declared())
  end

  test "the catalog serves the file's routes and the manifest declares none" do
    manifest = CatalogItems.manifest()

    assert manifest.route_policies == []
    assert Enum.sort(Catalog.route_policies_of(manifest)) == Enum.sort(declared())
  end

  test "each route classifies to the permission the file names" do
    for {method, path, permission} <- declared() do
      assert Authorization.endpoint_policy_key(method, "/modules/catalog_items" <> path) ==
               permission
    end
  end

  test "an unlisted route is Unknown" do
    for {method, path} <- [{"GET", "/made-up"}, {"TRACE", "/"}, {"GET", "/made-up/:id/x"}] do
      assert Authorization.endpoint_policy_key(method, "/modules/catalog_items" <> path) ==
               :Unknown
    end
  end

  test "the core names no route of the module" do
    refute File.read!("lib/letflow/api/authorization.ex") =~ ~s("/modules/catalog_items/)
  end
end
