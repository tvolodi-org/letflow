defmodule Letflow.Modules.Stock.MesRoleGrantsTest do
  @moduledoc """
  REQ-936 part 4 (BP-MES-21, D-290): Letflow.Modules.Stock grants StockPost to MES_OPERATOR and StockRead to the
  shift lead, QC analyst and QA releaser. Pure: no database.
  """

  use ExUnit.Case, async: false
  @moduletag :unit

  alias Letflow.Api.Authorization
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.Stock

  @mes [:MES_OPERATOR, :MES_SHIFT_LEAD, :MES_QC_ANALYST, :MES_QA_RELEASER]

  test "G1 StockPost: MES_OPERATOR true, the other three MES roles false" do
    assert Authorization.role_allows?(:MES_OPERATOR, :StockPost)

    for role <- @mes -- [:MES_OPERATOR],
        do: refute(Authorization.role_allows?(role, :StockPost), inspect(role))
  end

  test "G1 StockRead: shift lead, QC analyst, QA releaser true, the operator false" do
    for role <- [:MES_SHIFT_LEAD, :MES_QC_ANALYST, :MES_QA_RELEASER],
        do: assert(Authorization.role_allows?(role, :StockRead), inspect(role))

    refute Authorization.role_allows?(:MES_OPERATOR, :StockRead)
  end

  test "G3 the storekeeper keeps its seven grants; the administrators keep every stock atom" do
    grants = Stock.manifest().role_grants

    assert grants[:STOREKEEPER] ==
             [
               :StockRead,
               :StockPost,
               :StockReverse,
               :StockCountOrder,
               :StockCountRecord,
               :StockQuickCount,
               :StockWithdraw
             ]

    for role <- [:TENANT_ADMIN, :PLATFORM_ADMIN],
        p <- [:StockPost, :StockRead, :StockApprove],
        do: assert(Authorization.role_allows?(role, p), inspect({role, p}))

    refute Authorization.role_allows?(:TENANT_AUDITOR, :StockPost)
  end

  test "G4 the catalog accepts the manifest and the widenings cite D-290" do
    m = Stock.manifest()
    assert Catalog.validate(m) == :ok

    mes = Enum.filter(m.grants_widening, fn {role, _, _, _} -> role in @mes end)
    assert length(mes) == 4
    assert Enum.all?(mes, fn {_, _, v, d} -> v == "0.32.0" and d == "D-290" end)
  end

  test "G4 StockPost and StockRead stay ordinary in access.json" do
    access = "priv/modules/stock/access.json" |> File.read!() |> Jason.decode!()

    for name <- ["StockPost", "StockRead"] do
      assert %{"kind" => "ordinary"} = Enum.find(access["permissions"], &(&1["name"] == name))
    end
  end
end
