defmodule Letflow.Modules.CatalogItems.MesRoleGrantsTest do
  @moduledoc """
  REQ-936 part 4 (BP-MES-21, D-290): Letflow.Modules.CatalogItems grants CatalogLotQuality to MES_QA_RELEASER.
  Pure: no database.
  """

  use ExUnit.Case, async: false
  @moduletag :unit

  alias Letflow.Api.Authorization
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.CatalogItems

  test "G2 CatalogLotQuality: MES_QA_RELEASER true, the other three MES roles false" do
    assert Authorization.role_allows?(:MES_QA_RELEASER, :CatalogLotQuality)

    for role <- [:MES_OPERATOR, :MES_SHIFT_LEAD, :MES_QC_ANALYST],
        do: refute(Authorization.role_allows?(role, :CatalogLotQuality), inspect(role))
  end

  test "G3 the administrators keep it, the storekeeper and the auditor do not" do
    for role <- [:TENANT_ADMIN, :PLATFORM_ADMIN],
        do: assert(Authorization.role_allows?(role, :CatalogLotQuality))

    refute Authorization.role_allows?(:STOREKEEPER, :CatalogLotQuality)
    refute Authorization.role_allows?(:TENANT_AUDITOR, :CatalogLotQuality)
  end

  test "G4 the catalog accepts the manifest; the signed widening cites D-290; the atom stays ordinary" do
    m = CatalogItems.manifest()
    assert Catalog.validate(m) == :ok
    assert m.grants_widening == [{:MES_QA_RELEASER, :CatalogLotQuality, "0.9.0", "D-290"}]

    access = "priv/modules/catalog_items/access.json" |> File.read!() |> Jason.decode!()

    assert %{"kind" => "ordinary"} =
             Enum.find(access["permissions"], &(&1["name"] == "CatalogLotQuality"))
  end
end
