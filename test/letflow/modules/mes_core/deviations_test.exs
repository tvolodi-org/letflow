Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)
Code.require_file("../locations/locations_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.DeviationsTest do
  @moduledoc """
  T-3798 (MES M9) D-01..D-06: deviation and signature on a real tenant with mes_core installed.
  `async: false` (committed tenant, DDL).
  """

  use Letflow.DataCase, async: false

  import Letflow.CatalogItemsFixture, only: [uom!: 2, item!: 3]

  alias Letflow.LocationsFixture, as: Fx
  alias Letflow.Modules.MesCore

  setup do
    t = Fx.installed_tenant!("t3798")

    for id <- ["catalog_items", "codes", "stock", "mes_core"],
        do: Fx.install_module!(t.tenant_id, id)

    uom = uom!(t.schema, "KG-3798")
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

  defp run!(c),
    do:
      for(to <- ["released", "in_progress"], do: {:ok, _} = MesCore.transition(c.s, c.w, to, o()))

  defp dev!(c, extra \\ %{}) do
    {:ok, d} =
      MesCore.raise_deviation(
        c.s,
        c.w,
        Map.merge(%{"category" => "process", "description" => "Oven 5 C too hot"}, extra),
        o()
      )

    d
  end

  test "D-01: a deviation needs an in-progress order; numbers count from 1", c do
    attrs = %{"category" => "process", "description" => "x"}
    assert {:error, :order_not_in_progress} = MesCore.raise_deviation(c.s, c.w, attrs, o())
    run!(c)
    d1 = dev!(c)
    d2 = dev!(c, %{"category" => "material"})

    assert d1["deviation_no"] == 1 and d2["deviation_no"] == 2 and d1["status"] == "open"
    assert d1["work_order_id"] == c.w
  end

  test "D-02: bad category, blank or oversized description, unknown order are refused", c do
    run!(c)
    bad = fn a -> MesCore.raise_deviation(c.s, c.w, a, o()) end
    assert {:error, :category_invalid} = bad.(%{"category" => "x", "description" => "d"})
    assert {:error, :description_invalid} = bad.(%{"category" => "other", "description" => " "})

    assert {:error, :description_invalid} =
             bad.(%{"category" => "other", "description" => String.duplicate("a", 2001)})

    assert {:error, :order_not_found} =
             MesCore.raise_deviation(c.s, Ecto.UUID.generate(), %{}, o())
  end

  test "M9A-01 each of the four keys is accepted and stored as the key; one signature per signer still holds",
       c do
    run!(c)
    d = dev!(c)
    me = Ecto.UUID.generate()
    {:ok, s} = MesCore.sign(c.s, d["record_id"], %{"meaning" => "prepared"}, o(me))

    assert s["signer_id"] == me and s["meaning"] == "prepared" and
             s["deviation_id"] == d["record_id"]

    assert {:ok, _, _} = DateTime.from_iso8601(s["signed_at"])

    assert {:error, :already_signed} =
             MesCore.sign(c.s, d["record_id"], %{"meaning" => "verified"}, o(me))

    for k <- ["verified", "approved", "released"] do
      assert {:ok, %{"meaning" => ^k}} = MesCore.sign(c.s, d["record_id"], %{"meaning" => k}, o())
    end
  end

  test "M9A-02 Reviewed, ' approved ', APPROVED, empty, nil, a number, a 201-byte string: {:error, :meaning_invalid}, no signature row",
       c do
    run!(c)
    d = dev!(c)
    sign = fn m -> MesCore.sign(c.s, d["record_id"], %{"meaning" => m}, o()) end

    for m <- ["Reviewed", " approved ", "APPROVED", "", nil, 7, String.duplicate("m", 201)] do
      assert {:error, :meaning_invalid} = sign.(m)
    end

    assert {:error, :not_signed} = MesCore.close_deviation(c.s, d["record_id"], o())
  end

  test "D-05: closing needs a signature; a closed deviation takes no more signatures", c do
    run!(c)
    d = dev!(c)
    assert {:error, :not_signed} = MesCore.close_deviation(c.s, d["record_id"], o())
    {:ok, _} = MesCore.sign(c.s, d["record_id"], %{"meaning" => "approved"}, o())
    assert {:ok, %{"status" => "closed"}} = MesCore.close_deviation(c.s, d["record_id"], o())
    assert {:error, :deviation_closed} = MesCore.close_deviation(c.s, d["record_id"], o())

    assert {:error, :deviation_closed} =
             MesCore.sign(c.s, d["record_id"], %{"meaning" => "released"}, o())
  end

  # T-5447 (audit T-5436, finding 12): the attacker is ONE operator who raises, signs and closes.
  test "D-07 the raiser cannot sign verified, approved or released, and cannot close alone", c do
    run!(c)
    me = Ecto.UUID.generate()
    attrs = %{"category" => "process", "description" => "Oven too hot"}
    {:ok, d} = MesCore.raise_deviation(c.s, c.w, attrs, o(me))
    id = d["record_id"]

    for k <- ["verified", "approved", "released"] do
      assert {:error, :raiser_cannot_approve} = MesCore.sign(c.s, id, %{"meaning" => k}, o(me))
    end

    assert {:ok, _} = MesCore.sign(c.s, id, %{"meaning" => "prepared"}, o(me))
    assert {:error, :not_approved} = MesCore.close_deviation(c.s, id, o(me))

    for k <- ["prepared", "verified", "released"] do
      assert {:ok, _} = MesCore.sign(c.s, id, %{"meaning" => k}, o())
    end

    assert {:error, :not_approved} = MesCore.close_deviation(c.s, id, o(me))
    assert {:ok, _} = MesCore.sign(c.s, id, %{"meaning" => "approved"}, o())
    assert {:ok, %{"status" => "closed"}} = MesCore.close_deviation(c.s, id, o(me))
  end

  test "D-06: a work order id is not a deviation id", c do
    run!(c)

    assert {:error, :deviation_not_found} =
             MesCore.sign(c.s, c.w, %{"meaning" => "approved"}, o())

    assert {:error, :deviation_not_found} = MesCore.close_deviation(c.s, c.w, o())
  end
end
