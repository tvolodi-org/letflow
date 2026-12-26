Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)
Code.require_file("../locations/locations_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.CertificateTest do
  @moduledoc """
  REQ-937 part 1 (MES M11): `Letflow.Modules.MesCore.Certificate.read/2`, the certificate read model of one
  lot, on real tenants with mes_core installed. `async: false` (committed tenants, DDL).
  """

  use Letflow.DataCase, async: false

  import Letflow.CatalogItemsFixture, only: [uom!: 2, item!: 3]

  alias Letflow.LocationsFixture, as: Fx
  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.MesCore
  alias Letflow.Modules.MesCore.BatchReport
  alias Letflow.Modules.MesCore.Certificate

  setup do
    t = tenant!("t5142a")
    other = tenant!("t5142b")
    uom = uom!(t.schema, "KG-5142")
    flour = item!(t.schema, "FLOUR", uom.record_id)
    bread = item!(t.schema, "BREAD", uom.record_id)
    cake = item!(t.schema, "CAKE", uom.record_id)

    %{
      s: t.schema,
      other: other.schema,
      uom: uom.record_id,
      flour: flour.record_id,
      bread: bread.record_id,
      cake: cake.record_id
    }
  end

  defp tenant!(slug) do
    t = Fx.installed_tenant!(slug)

    for id <- ["catalog_items", "codes", "stock", "mes_core"],
        do: Fx.install_module!(t.tenant_id, id)

    t
  end

  defp o(actor \\ Ecto.UUID.generate()),
    do: %{actor_id: actor, idempotency_key: Ecto.UUID.generate()}

  defp lot!(c, item, extra \\ %{}) do
    {:ok, l} =
      CatalogItems.create_lot(c.s, Map.merge(%{"item_id" => item, "code" => "L-1"}, extra), o())

    l["record_id"]
  end

  # An in-progress work order of `product`, returned as its id.
  defp order!(c, product) do
    {:ok, r} =
      MesCore.create_recipe(
        c.s,
        %{
          "code" => "R-#{System.unique_integer([:positive])}",
          "name" => "R",
          "product_item_id" => product
        },
        o()
      )

    {:ok, v} = MesCore.create_version(c.s, r["record_id"], o())

    {:ok, _} =
      MesCore.add_line(
        c.s,
        v["record_id"],
        %{"item_id" => c.flour, "uom_id" => c.uom, "quantity" => "5"},
        o()
      )

    {:ok, _} = MesCore.approve_version(c.s, v["record_id"], o())

    {:ok, w} =
      MesCore.create_work_order(
        c.s,
        %{"recipe_version_id" => v["record_id"], "uom_id" => c.uom, "quantity" => "10"},
        o()
      )

    for to <- ["released", "in_progress"], do: MesCore.transition(c.s, w["record_id"], to, o())
    w["record_id"]
  end

  defp batch!(c, order, code \\ "L-1") do
    {:ok, b} = MesCore.record_batch(c.s, order, %{"lot_code" => code, "quantity" => "10"}, o())
    b["record_id"]
  end

  defp sample!(c, batch, param \\ "pH") do
    {:ok, s} = MesCore.draw_sample(c.s, batch, %{}, o())

    {:ok, _} =
      MesCore.add_result(
        c.s,
        s["record_id"],
        %{"parameter" => param, "value" => "7", "limit_min" => "6", "limit_max" => "8"},
        o()
      )

    s["record_id"]
  end

  defp deviation!(c, order, actor \\ Ecto.UUID.generate()) do
    {:ok, d} =
      MesCore.raise_deviation(c.s, order, %{"category" => "equipment", "description" => "x"}, o())

    {:ok, _} = MesCore.sign(c.s, d["record_id"], %{"meaning" => "prepared"}, o(actor))
    d["record_id"]
  end

  test "C1 shape: the six keys; lists in the stated order; a decided sample gives the release with the lot's quality_status",
       c do
    lot = lot!(c, c.bread, %{"quality_status" => "quarantine"})
    w = order!(c, c.bread)
    b = batch!(c, w)
    s1 = sample!(c, b)
    s2 = sample!(c, b, "moisture")
    {:ok, _} = MesCore.decide(c.s, s1, "release", %{}, o())
    {:ok, _} = MesCore.decide(c.s, s2, "hold", %{"note" => "again"}, o())
    deviation!(c, w)

    assert {:ok, doc} = Certificate.read(c.s, lot)

    assert Map.keys(doc) |> Enum.sort() ==
             ~w(batches deviations lot qc_samples release)

    assert %{"id" => ^lot, "code" => "L-1", "quality_status" => "quarantine"} = doc["lot"]
    assert doc["lot"]["item_id"] == c.bread

    assert [%{"batch_no" => 1, "quantity" => "10", "unit" => unit, "work_order_number" => n}] =
             doc["batches"]

    assert unit == c.uom and is_binary(n)

    assert [%{"sample_no" => 1, "batch_no" => 1} = a, %{"sample_no" => 2, "status" => "held"}] =
             doc["qc_samples"]

    assert [%{"parameter" => "pH", "in_limits" => true}] = a["results"]

    assert [%{"deviation_no" => 1, "signatures" => [%{"meaning" => "prepared"}]}] =
             doc["deviations"]

    assert %{"quality_status" => "quarantine", "decided_at" => at} = doc["release"]
    assert at == Enum.max([a["decided_at"], Enum.at(doc["qc_samples"], 1)["decided_at"]])
  end

  test "C2 two catalog items share one lot code: the certificate of one names nothing of the other",
       c do
    lot_bread = lot!(c, c.bread)
    lot_cake = lot!(c, c.cake)
    wb = order!(c, c.bread)
    wc = order!(c, c.cake)
    bb = batch!(c, wb)
    bc = batch!(c, wc)
    sample!(c, bb)
    sample!(c, bc, "cake-param")
    deviation!(c, wb)
    deviation!(c, wc)
    deviation!(c, wc)

    assert {:ok, doc} = Certificate.read(c.s, lot_bread)
    assert length(doc["batches"]) == 1
    assert [%{"results" => [%{"parameter" => "pH"}]}] = doc["qc_samples"]
    assert length(doc["deviations"]) == 1

    assert {:ok, other} = Certificate.read(c.s, lot_cake)
    assert [%{"results" => [%{"parameter" => "cake-param"}]}] = other["qc_samples"]
    assert length(other["deviations"]) == 2
  end

  test "C3 lot with no batch and lot with undecided samples only: release nil", c do
    lot = lot!(c, c.bread)
    assert {:ok, doc} = Certificate.read(c.s, lot)
    assert %{"batches" => [], "qc_samples" => [], "deviations" => [], "release" => nil} = doc

    b = batch!(c, order!(c, c.bread))
    sample!(c, b)
    assert {:ok, doc} = Certificate.read(c.s, lot)
    assert [_] = doc["qc_samples"]
    assert doc["release"] == nil
  end

  test "C4 release is the sample with the greatest decided_at; absent quality_status reads released",
       c do
    lot = lot!(c, c.bread)
    b = batch!(c, order!(c, c.bread))
    s1 = sample!(c, b)
    s2 = sample!(c, b)
    {:ok, _} = MesCore.decide(c.s, s2, "release", %{"note" => "first in time"}, o())
    {:ok, _} = MesCore.decide(c.s, s1, "release", %{"note" => "last in time"}, o())

    assert {:ok, doc} = Certificate.read(c.s, lot)
    assert doc["release"]["decision_note"] == "last in time"
    assert doc["release"]["quality_status"] == "released"
    assert doc["lot"]["quality_status"] == "released"
  end

  test "C4b two batches of one lot: samples carry batch_no and sort by (batch_no, sample_no)",
       c do
    lot = lot!(c, c.bread)
    w = order!(c, c.bread)
    b1 = batch!(c, w)
    b2 = batch!(c, w)
    sample!(c, b2)
    sample!(c, b1)
    sample!(c, b1)

    assert {:ok, doc} = Certificate.read(c.s, lot)

    assert Enum.map(doc["qc_samples"], &{&1["batch_no"], &1["sample_no"]}) == [
             {1, 1},
             {1, 2},
             {2, 1}
           ]

    assert Enum.map(doc["batches"], & &1["batch_no"]) == [1, 2]
  end

  test "C5 two batches of one work order: its deviation appears once", c do
    lot = lot!(c, c.bread)
    w = order!(c, c.bread)
    batch!(c, w)
    batch!(c, w)
    deviation!(c, w)
    assert {:ok, doc} = Certificate.read(c.s, lot)
    assert length(doc["batches"]) == 2
    assert [_] = doc["deviations"]
  end

  test "C6 unknown, malformed, other-type id and another company's lot are not found", c do
    lot = lot!(c, c.bread)
    w = order!(c, c.bread)
    assert {:error, :lot_not_found} = Certificate.read(c.s, Ecto.UUID.generate())
    assert {:error, :lot_not_found} = Certificate.read(c.s, "not-a-uuid")
    assert {:error, :lot_not_found} = Certificate.read(c.s, nil)
    assert {:error, :lot_not_found} = Certificate.read(c.s, w)
    assert {:error, :lot_not_found} = Certificate.read(c.other, lot)
  end

  test "C7 source scan and idempotence: no schema name as text, no tenant id, same document twice",
       c do
    src = File.read!("lib/letflow/modules/mes_core/certificate.ex")
    refute src =~ ~r/tenant_id|"tenant_|<>\s*prefix|#\{prefix\}/
    refute src =~ ~r/DateTime\.utc_now|Repo\.(insert|update|delete)/

    lot = lot!(c, c.bread)
    b = batch!(c, order!(c, c.bread))
    sample!(c, b)
    before = count(c.s)
    assert Certificate.read(c.s, lot) == Certificate.read(c.s, lot)
    assert count(c.s) == before
  end

  defp count(schema) do
    for t <- ["audit_entries", "events"], into: %{} do
      r = Letflow.Repo.query!("SELECT count(*) FROM \"#{schema}\".\"#{t}\"")
      {t, r.rows}
    end
  end

  test "C8 the shared builders give the batch report the same lists as before", c do
    w = order!(c, c.bread)
    b = batch!(c, w)
    sample!(c, b)
    deviation!(c, w)
    assert {:ok, r} = BatchReport.read(c.s, b)
    assert [%{"sample_no" => 1, "results" => [_]}] = r["qc_samples"]
    refute Map.has_key?(hd(r["qc_samples"]), "batch_no")
    assert [%{"deviation_no" => 1}] = r["deviations"]
  end
end
