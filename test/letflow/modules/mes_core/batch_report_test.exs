Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)
Code.require_file("../locations/locations_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.BatchReportTest do
  @moduledoc """
  T-3800 (MES M8) B-01..B-04: the batch report read model on a real tenant with mes_core installed.
  `async: false` (committed tenants, DDL).
  """

  use Letflow.DataCase, async: false

  import Letflow.CatalogItemsFixture, only: [uom!: 2, item!: 3]

  alias Letflow.LocationsFixture, as: Fx
  alias Letflow.Modules.MesCore
  alias Letflow.Modules.MesCore.BatchReport

  setup do
    t = tenant!("t3800a")
    other = tenant!("t3800b")
    %{s: t.schema, other: other.schema, w: order!(t.schema)}
  end

  defp tenant!(slug) do
    t = Fx.installed_tenant!(slug)

    for id <- ["catalog_items", "codes", "stock", "mes_core"],
        do: Fx.install_module!(t.tenant_id, id)

    t
  end

  defp o(actor \\ Ecto.UUID.generate()),
    do: %{actor_id: actor, idempotency_key: Ecto.UUID.generate()}

  defp order!(schema) do
    uom = uom!(schema, "KG-3800")
    flour = item!(schema, "FLOUR", uom.record_id)
    bread = item!(schema, "BREAD", uom.record_id)

    {:ok, r} =
      MesCore.create_recipe(
        schema,
        %{"code" => "R-1", "name" => "B", "product_item_id" => bread.record_id},
        o()
      )

    {:ok, v} = MesCore.create_version(schema, r["record_id"], o())

    {:ok, _} =
      MesCore.add_line(
        schema,
        v["record_id"],
        %{"item_id" => flour.record_id, "uom_id" => uom.record_id, "quantity" => "5"},
        o()
      )

    {:ok, _} = MesCore.approve_version(schema, v["record_id"], o())

    {:ok, w} =
      MesCore.create_work_order(
        schema,
        %{"recipe_version_id" => v["record_id"], "uom_id" => uom.record_id, "quantity" => "10"},
        o()
      )

    w["record_id"]
  end

  defp batch!(c) do
    for to <- ["released", "in_progress"], do: MesCore.transition(c.s, c.w, to, o())

    {:ok, b} = MesCore.record_batch(c.s, c.w, %{"lot_code" => "L-1", "quantity" => "10"}, o())
    b["record_id"]
  end

  test "B-01: the report holds the header, the recipe version, the QC samples with results and the deviations with signatures",
       c do
    b = batch!(c)
    {:ok, s1} = MesCore.draw_sample(c.s, b, %{}, o())

    {:ok, _} =
      MesCore.add_result(
        c.s,
        s1["record_id"],
        %{
          "parameter" => "pH",
          "value" => "7",
          "limit_min" => "6.5",
          "limit_max" => "7.5",
          "unit" => "pH"
        },
        o()
      )

    {:ok, _} =
      MesCore.add_result(c.s, s1["record_id"], %{"parameter" => "moisture", "value" => "9"}, o())

    {:ok, _} = MesCore.decide(c.s, s1["record_id"], "release", %{}, o())
    {:ok, s2} = MesCore.draw_sample(c.s, b, %{}, o())
    {:ok, _} = MesCore.decide(c.s, s2["record_id"], "hold", %{"note" => "re-test"}, o())

    actor = Ecto.UUID.generate()

    {:ok, d} =
      MesCore.raise_deviation(
        c.s,
        c.w,
        %{"category" => "equipment", "description" => "mixer stopped"},
        o()
      )

    {:ok, _} = MesCore.sign(c.s, d["record_id"], %{"meaning" => "Reviewed"}, o(actor))

    assert {:ok, r} = BatchReport.read(c.s, b)
    assert r["batch"]["batch_no"] == 1 and r["batch"]["lot_code"] == "L-1"
    assert r["work_order"]["quantity"] == "10" and r["work_order"]["status"] == "in_progress"
    assert r["recipe_version"]["version_no"] == 1 and r["recipe_version"]["status"] == "approved"

    [first, second] = r["qc_samples"]
    assert first["sample_no"] == 1 and first["status"] == "released"

    assert [%{"parameter" => "pH", "in_limits" => true}, %{"parameter" => "moisture"}] =
             first["results"]

    assert second["sample_no"] == 2 and second["status"] == "held"
    assert second["decision_note"] == "re-test" and second["results"] == []

    [dev] = r["deviations"]
    assert dev["deviation_no"] == 1 and dev["category"] == "equipment"
    assert [%{"signer_id" => ^actor, "meaning" => "Reviewed"}] = dev["signatures"]
  end

  test "B-02: a batch with no QC sample has an empty QC section (not a pass)", c do
    b = batch!(c)
    assert {:ok, r} = BatchReport.read(c.s, b)
    assert r["qc_samples"] == []
    assert r["deviations"] == []
  end

  test "B-03: an unknown batch and another tenant's batch are not found", c do
    b = batch!(c)
    assert {:error, :batch_not_found} = BatchReport.read(c.s, Ecto.UUID.generate())
    assert {:error, :batch_not_found} = BatchReport.read(c.s, "not-a-uuid")
    assert {:error, :batch_not_found} = BatchReport.read(c.other, b)
    assert {:error, :batch_not_found} = BatchReport.read(c.s, c.w)
  end

  test "B-04: the pure assembly keeps samples and results in their numbering order" do
    batch = %{id: "b", fields: %{"batch_no" => 2, "lot_code" => "L", "work_order_id" => "w"}}
    order = %{id: "w", fields: %{"number" => "WO-1", "status" => "completed"}}
    version = %{"version_no" => 3, "status" => "approved"}

    samples = [
      {"s2", %{"sample_no" => 2, "status" => "open"}},
      {"s1", %{"sample_no" => 1, "status" => "released"}}
    ]

    results = %{
      "s1" => [
        {"r2", %{"line_no" => 2, "parameter" => "b", "value" => "1", "secret" => "x"}},
        {"r1", %{"line_no" => 1, "parameter" => "a", "value" => "2"}}
      ]
    }

    r = BatchReport.build(batch, order, version, samples, results, [])
    assert Enum.map(r["qc_samples"], & &1["sample_no"]) == [1, 2]
    [s1, _] = r["qc_samples"]
    assert Enum.map(s1["results"], & &1["parameter"]) == ["a", "b"]
    refute Map.has_key?(hd(s1["results"]), "secret")
  end
end
