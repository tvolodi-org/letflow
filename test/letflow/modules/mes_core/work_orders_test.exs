Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)
Code.require_file("../locations/locations_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.WorkOrdersTest do
  @moduledoc """
  T-3796 (MES M3) W-01..W-08: work order, number scheme, status flow and batch record, on a real tenant with
  mes_core installed. `async: false` (committed tenant, DDL).
  """

  use Letflow.DataCase, async: false

  import Letflow.CatalogItemsFixture, only: [uom!: 2, item!: 3]

  alias Letflow.LocationsFixture, as: Fx
  alias Letflow.Modules.MesCore

  setup do
    t = Fx.installed_tenant!("t3796")

    for id <- ["catalog_items", "codes", "stock", "mes_core"],
        do: Fx.install_module!(t.tenant_id, id)

    uom = uom!(t.schema, "KG-3796")
    flour = item!(t.schema, "FLOUR", uom.record_id)
    bread = item!(t.schema, "BREAD", uom.record_id)

    {:ok, r} =
      MesCore.create_recipe(
        t.schema,
        %{"code" => "R-1", "name" => "B", "product_item_id" => bread.record_id},
        o()
      )

    {:ok, v} = MesCore.create_version(t.schema, r["record_id"], o())

    {:ok, _} =
      MesCore.add_line(
        t.schema,
        v["record_id"],
        %{"item_id" => flour.record_id, "uom_id" => uom.record_id, "quantity" => "5"},
        o()
      )

    %{s: t.schema, uom: uom.record_id, v: v["record_id"]}
  end

  defp o, do: %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}

  defp order!(c, extra \\ %{}, opts \\ nil) do
    {:ok, w} =
      MesCore.create_work_order(
        c.s,
        Map.merge(%{"recipe_version_id" => c.v, "uom_id" => c.uom, "quantity" => "100"}, extra),
        opts || o()
      )

    w
  end

  defp approve!(c), do: {:ok, _} = MesCore.approve_version(c.s, c.v, o())

  test "W-00 (T-5571): the year of the number is the year on the tenant's wall clock", c do
    approve!(c)

    # 20:00 UTC on 31 December is 1 January in the default tenant zone (Asia/Almaty, UTC+5).
    w = order!(c, %{}, Map.put(o(), :now, ~U[2026-12-31 20:00:00Z]))
    assert w["number"] == "WO-2027-000001"

    before = order!(c, %{}, Map.put(o(), :now, ~U[2026-12-31 18:00:00Z]))
    assert before["number"] == "WO-2026-000001"
  end

  test "W-01: an order needs an approved version; then it is draft with number WO-<year>-000001",
       c do
    assert {:error, :version_not_approved} =
             MesCore.create_work_order(
               c.s,
               %{"recipe_version_id" => c.v, "uom_id" => c.uom, "quantity" => "1"},
               o()
             )

    approve!(c)
    w = order!(c)
    year = Integer.to_string(Letflow.Identity.TenantTimezone.fallback_year(DateTime.utc_now()))

    assert w["number"] == "WO-#{year}-000001" and w["status"] == "draft" and
             w["quantity"] == "100"
  end

  test "W-02: numbers count up, and the prefix is a setting of the call", c do
    approve!(c)
    assert order!(c)["number_seq"] == 1
    assert order!(c)["number_seq"] == 2
    assert order!(c, %{}, Map.put(o(), :number_prefix, "PR"))["number"] =~ ~r/\APR-\d{4}-000003\z/

    assert {:error, :number_prefix_invalid} =
             MesCore.create_work_order(
               c.s,
               %{"recipe_version_id" => c.v, "uom_id" => c.uom, "quantity" => "1"},
               Map.put(o(), :number_prefix, "A-B")
             )
  end

  test "W-03: quantity, unit and version are checked", c do
    approve!(c)
    base = %{"recipe_version_id" => c.v, "uom_id" => c.uom}

    assert {:error, :quantity_invalid} =
             MesCore.create_work_order(c.s, Map.put(base, "quantity", "0"), o())

    assert {:error, :uom_invalid} =
             MesCore.create_work_order(
               c.s,
               Map.merge(base, %{"quantity" => "1", "uom_id" => "nope"}),
               o()
             )

    assert {:error, :version_not_found} =
             MesCore.create_work_order(
               c.s,
               %{base | "recipe_version_id" => Ecto.UUID.generate()} |> Map.put("quantity", "1"),
               o()
             )
  end

  test "W-04: the status flow runs draft -> released -> in_progress -> completed", c do
    approve!(c)
    w = order!(c)
    id = w["record_id"]
    assert {:error, :transition_refused} = MesCore.transition(c.s, id, "in_progress", o())
    assert {:ok, %{"status" => "released"}} = MesCore.transition(c.s, id, "released", o())
    assert {:ok, %{"status" => "in_progress"}} = MesCore.transition(c.s, id, "in_progress", o())
    assert {:error, :no_batches} = MesCore.transition(c.s, id, "completed", o())

    assert {:ok, _} =
             MesCore.record_batch(c.s, id, %{"lot_code" => "L1", "quantity" => "40"}, o())

    assert {:ok, %{"status" => "completed"}} = MesCore.transition(c.s, id, "completed", o())
    assert {:error, :transition_refused} = MesCore.transition(c.s, id, "cancelled", o())
  end

  test "W-05: cancel from an open state; a cancelled order is final; unknown status refused", c do
    approve!(c)
    id = order!(c)["record_id"]
    assert {:error, :status_invalid} = MesCore.transition(c.s, id, "done", o())
    assert {:ok, %{"status" => "cancelled"}} = MesCore.transition(c.s, id, "cancelled", o())
    assert {:error, :transition_refused} = MesCore.transition(c.s, id, "released", o())

    assert {:error, :order_not_found} =
             MesCore.transition(c.s, Ecto.UUID.generate(), "released", o())
  end

  test "W-06: batches count from 1 and only on an order in progress", c do
    approve!(c)
    id = order!(c)["record_id"]
    attrs = %{"lot_code" => " L-7 ", "quantity" => "10.5"}
    assert {:error, :order_not_in_progress} = MesCore.record_batch(c.s, id, attrs, o())
    {:ok, _} = MesCore.transition(c.s, id, "released", o())
    {:ok, _} = MesCore.transition(c.s, id, "in_progress", o())
    assert {:ok, b1} = MesCore.record_batch(c.s, id, attrs, o())
    assert b1["batch_no"] == 1 and b1["lot_code"] == "L-7" and b1["work_order_id"] == id
    assert is_binary(b1["recorded_by"]) and is_binary(b1["recorded_at"])
    assert {:ok, %{"batch_no" => 2}} = MesCore.record_batch(c.s, id, attrs, o())
  end

  test "W-07: batch input is checked", c do
    approve!(c)
    id = order!(c)["record_id"]
    {:ok, _} = MesCore.transition(c.s, id, "released", o())
    {:ok, _} = MesCore.transition(c.s, id, "in_progress", o())

    assert {:error, :lot_invalid} =
             MesCore.record_batch(c.s, id, %{"lot_code" => "  ", "quantity" => "1"}, o())

    assert {:error, :lot_invalid} =
             MesCore.record_batch(
               c.s,
               id,
               %{"lot_code" => String.duplicate("x", 51), "quantity" => "1"},
               o()
             )

    assert {:error, :quantity_invalid} =
             MesCore.record_batch(c.s, id, %{"lot_code" => "L", "quantity" => "-1"}, o())
  end

  test "W-08: the options are required", c do
    assert_raise ArgumentError, fn ->
      MesCore.transition(c.s, Ecto.UUID.generate(), "released", %{})
    end
  end
end
