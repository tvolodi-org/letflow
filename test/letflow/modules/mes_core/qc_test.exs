Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)
Code.require_file("../locations/locations_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.QcTest do
  @moduledoc """
  T-3797 (MES M6) Q-01..Q-06: QC sample, result lines with limits and the decision, on a real tenant
  with mes_core installed. `async: false` (committed tenant, DDL).
  """

  use Letflow.DataCase, async: false

  import Letflow.CatalogItemsFixture, only: [uom!: 2, item!: 3]

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit.Entry
  alias Letflow.LocationsFixture, as: Fx
  alias Letflow.Repo
  alias Letflow.Modules.MesCore

  setup do
    t = Fx.installed_tenant!("t3797")

    for id <- ["catalog_items", "codes", "stock", "mes_core"],
        do: Fx.install_module!(t.tenant_id, id)

    uom = uom!(t.schema, "KG-3797")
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

    {:ok, _} = MesCore.approve_version(t.schema, v["record_id"], o())

    {:ok, w} =
      MesCore.create_work_order(
        t.schema,
        %{"recipe_version_id" => v["record_id"], "uom_id" => uom.record_id, "quantity" => "10"},
        o()
      )

    %{s: t.schema, w: w["record_id"]}
  end

  defp o(actor \\ Ecto.UUID.generate()),
    do: %{actor_id: actor, idempotency_key: Ecto.UUID.generate()}

  defp batch!(c) do
    # idempotent: a second call finds the order already running
    for to <- ["released", "in_progress"], do: MesCore.transition(c.s, c.w, to, o())

    {:ok, b} =
      MesCore.record_batch(c.s, c.w, %{"lot_code" => "L-1", "quantity" => "10"}, o())

    b["record_id"]
  end

  defp sample!(c) do
    {:ok, s} = MesCore.draw_sample(c.s, batch!(c), %{}, o())
    s
  end

  defp res(c, s, a),
    do: MesCore.add_result(c.s, s["record_id"], Map.merge(%{"parameter" => "pH"}, a), o())

  test "Q-01: a sample needs a batch of an order in progress or completed; numbers count from 1",
       c do
    assert {:error, :batch_not_found} = MesCore.draw_sample(c.s, c.w, %{}, o())
    b = batch!(c)
    {:ok, s1} = MesCore.draw_sample(c.s, b, %{}, o())
    {:ok, s2} = MesCore.draw_sample(c.s, b, %{}, o())
    assert s1["sample_no"] == 1 and s2["sample_no"] == 2 and s1["status"] == "open"
    assert s1["batch_record_id"] == b

    {:ok, _} = MesCore.transition(c.s, c.w, "completed", o())
    assert {:ok, _} = MesCore.draw_sample(c.s, b, %{}, o())
  end

  test "Q-01b: a sample of a batch whose order was cancelled is refused", c do
    b = batch!(c)
    {:ok, _} = MesCore.transition(c.s, c.w, "cancelled", o())
    assert {:error, :order_not_sampleable} = MesCore.draw_sample(c.s, b, %{}, o())
  end

  test "Q-02: a result line computes in_limits against the limits", c do
    s = sample!(c)

    {:ok, a} =
      res(c, s, %{"value" => "7.2", "limit_min" => "6.5", "limit_max" => "7.5", "unit" => "pH"})

    {:ok, b} = res(c, s, %{"value" => "8", "limit_max" => "7.5"})
    {:ok, e} = res(c, s, %{"value" => "6.5", "limit_min" => "6.5"})
    {:ok, n} = res(c, s, %{"value" => "-3"})

    assert [a["line_no"], b["line_no"]] == [1, 2]
    assert a["in_limits"] and e["in_limits"] and n["in_limits"] and not b["in_limits"]
    assert a["unit"] == "pH" and a["recorded_by"]
  end

  test "Q-03: bad numbers, swapped limits, blank parameter, unknown sample are refused", c do
    s = sample!(c)
    assert {:error, :value_invalid} = res(c, s, %{"value" => "abc"})
    assert {:error, :value_invalid} = res(c, s, %{"value" => nil})
    assert {:error, :value_invalid} = res(c, s, %{"value" => String.duplicate("9", 21)})
    assert {:error, :value_invalid} = res(c, s, %{"value" => "0.0000001"})
    assert {:error, :limit_invalid} = res(c, s, %{"value" => "1", "limit_min" => "x"})

    assert {:error, :limit_invalid} =
             res(c, s, %{"value" => "1", "limit_min" => "5", "limit_max" => "4"})

    assert {:error, :parameter_invalid} = res(c, s, %{"value" => "1", "parameter" => " "})

    assert {:error, :parameter_invalid} =
             res(c, s, %{"value" => "1", "parameter" => String.duplicate("x", 101)})

    assert {:error, :unit_invalid} =
             res(c, s, %{"value" => "1", "unit" => String.duplicate("u", 21)})

    assert {:error, :limit_invalid} =
             res(c, s, %{"value" => "1", "limit_max" => String.duplicate("9", 21)})

    assert {:error, :value_invalid} = res(c, s, %{"value" => "999999999999999"})
    assert {:error, :sample_not_found} = MesCore.add_result(c.s, c.w, %{}, o())
  end

  test "Q-04: release needs lines, all in limits; the decider is stored", c do
    s = sample!(c)
    me = Ecto.UUID.generate()
    assert {:error, :no_results} = MesCore.decide(c.s, s["record_id"], "release", %{}, o(me))
    {:ok, _} = res(c, s, %{"value" => "7", "limit_min" => "6", "limit_max" => "8"})
    {:ok, _} = res(c, s, %{"parameter" => "moisture", "value" => "15", "limit_max" => "14"})

    assert {:error, :results_out_of_limits} =
             MesCore.decide(c.s, s["record_id"], "release", %{}, o(me))

    s2 = sample!(c)
    {:ok, _} = res(c, s2, %{"value" => "7", "limit_min" => "6", "limit_max" => "8"})
    {:ok, d} = MesCore.decide(c.s, s2["record_id"], "release", %{"note" => " ok "}, o(me))
    assert d["status"] == "released" and d["decided_by"] == me and d["decision_note"] == "ok"
    assert {:ok, _, _} = DateTime.from_iso8601(d["decided_at"])

    # one audit entry per decision; the refused decisions above wrote none
    entries =
      Repo.all(from(e in Entry, where: e.action == "mes_qc_sample.release"), prefix: c.s)

    assert [%{resource_id: rid, actor_id: ^me}] = entries
    assert to_string(rid) == s2["record_id"]
  end

  test "Q-05: hold and reject need a note; hold can become release or reject; the rest is final",
       c do
    s = sample!(c)
    id = s["record_id"]
    {:ok, _} = res(c, s, %{"value" => "7", "limit_min" => "6", "limit_max" => "8"})
    assert {:error, :note_invalid} = MesCore.decide(c.s, id, "hold", %{}, o())
    assert {:error, :note_invalid} = MesCore.decide(c.s, id, "reject", %{"note" => " "}, o())
    assert {:error, :decision_invalid} = MesCore.decide(c.s, id, "maybe", %{}, o())

    assert {:error, :note_invalid} =
             MesCore.decide(c.s, id, "hold", %{"note" => String.duplicate("n", 501)}, o())

    assert {:ok, %{"status" => "held"}} =
             MesCore.decide(c.s, id, "hold", %{"note" => "retest"}, o())

    assert {:error, :sample_decided} = res(c, s, %{"value" => "1"})
    assert {:ok, %{"status" => "released"}} = MesCore.decide(c.s, id, "release", %{}, o())
    assert {:error, :sample_decided} = MesCore.decide(c.s, id, "reject", %{"note" => "x"}, o())

    s2 = sample!(c)

    assert {:ok, %{"status" => "held"}} =
             MesCore.decide(c.s, s2["record_id"], "hold", %{"note" => "w"}, o())

    assert {:ok, %{"status" => "rejected"}} =
             MesCore.decide(c.s, s2["record_id"], "reject", %{"note" => "bad"}, o())

    assert {:error, :sample_decided} = MesCore.decide(c.s, s2["record_id"], "release", %{}, o())
  end

  test "Q-06: a reject is allowed with out-of-limit lines; a work order id is not a sample id",
       c do
    s = sample!(c)
    {:ok, _} = res(c, s, %{"value" => "99", "limit_max" => "10"})

    assert {:ok, %{"status" => "rejected"}} =
             MesCore.decide(c.s, s["record_id"], "reject", %{"note" => "oos"}, o())

    assert {:error, :sample_not_found} = MesCore.decide(c.s, c.w, "hold", %{"note" => "x"}, o())
  end
end
