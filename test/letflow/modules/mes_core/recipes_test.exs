Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)
Code.require_file("../locations/locations_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.RecipesTest do
  @moduledoc """
  T-3795 (MES M2) R-01..R-10: recipe, version, ingredient lines with unit and tolerance, and the
  approval freeze, on a real tenant with mes_core installed. `async: false` (committed tenant, DDL).
  """

  use Letflow.DataCase, async: false

  import Letflow.CatalogItemsFixture, only: [uom!: 2, item!: 3]

  alias Letflow.LocationsFixture, as: Fx
  alias Letflow.Modules.MesCore

  setup do
    t = Fx.installed_tenant!("t3795")
    # org and locations are in; catalog_items, codes and stock are the rest of the dependencies.
    for id <- ["catalog_items", "codes", "stock", "mes_core"],
        do: Fx.install_module!(t.tenant_id, id)

    uom = uom!(t.schema, "KG-3795")
    flour = item!(t.schema, "FLOUR", uom.record_id)
    bread = item!(t.schema, "BREAD", uom.record_id)
    %{s: t.schema, uom: uom.record_id, flour: flour.record_id, bread: bread.record_id}
  end

  defp o, do: %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}

  defp recipe!(c, code \\ "R-1") do
    {:ok, r} =
      MesCore.create_recipe(
        c.s,
        %{"code" => code, "name" => "Bread", "product_item_id" => c.bread},
        o()
      )

    r
  end

  defp line(c, extra \\ %{}),
    do:
      Map.merge(
        %{"item_id" => c.flour, "uom_id" => c.uom, "quantity" => "12.5", "tolerance_pct" => "2"},
        extra
      )

  test "R-01: a recipe, a draft version 1 and a line are stored and read back", c do
    r = recipe!(c)
    assert r["active"] == true and r["product_item_id"] == c.bread
    assert {:ok, v} = MesCore.create_version(c.s, r["record_id"], o())
    assert v["version_no"] == 1 and v["status"] == "draft"
    assert {:ok, l} = MesCore.add_line(c.s, v["record_id"], line(c), o())
    assert l["line_no"] == 1 and l["quantity"] == "12.5" and l["tolerance_pct"] == "2"
    assert {:ok, v2} = MesCore.create_version(c.s, r["record_id"], o())
    assert v2["version_no"] == 2
  end

  test "R-02: one recipe per product and a unique code", c do
    recipe!(c)

    assert {:error, :recipe_exists} =
             MesCore.create_recipe(
               c.s,
               %{"code" => "R-2", "name" => "x", "product_item_id" => c.bread},
               o()
             )

    assert {:error, :code_taken} =
             MesCore.create_recipe(
               c.s,
               %{"code" => "R-1", "name" => "x", "product_item_id" => c.flour},
               o()
             )
  end

  test "R-03: product, item and unit must be real catalog records", c do
    assert {:error, :product_not_found} =
             MesCore.create_recipe(
               c.s,
               %{"code" => "R", "name" => "x", "product_item_id" => c.uom},
               o()
             )

    assert {:error, :product_not_found} =
             MesCore.create_recipe(
               c.s,
               %{"code" => "R", "name" => "x", "product_item_id" => "nope"},
               o()
             )

    assert {:error, :code_invalid} =
             MesCore.create_recipe(
               c.s,
               %{"code" => " ", "name" => "x", "product_item_id" => c.bread},
               o()
             )

    r = recipe!(c)
    {:ok, v} = MesCore.create_version(c.s, r["record_id"], o())

    assert {:error, :item_not_found} =
             MesCore.add_line(c.s, v["record_id"], line(c, %{"item_id" => c.uom}), o())

    assert {:error, :uom_invalid} =
             MesCore.add_line(c.s, v["record_id"], line(c, %{"uom_id" => c.bread}), o())

    assert {:error, :recipe_not_found} = MesCore.create_version(c.s, c.flour, o())
  end

  test "R-04: quantity above 0 and tolerance 0..100 as bounded decimal text", c do
    r = recipe!(c)
    {:ok, v} = MesCore.create_version(c.s, r["record_id"], o())

    for q <- ["0", "-1", "abc", "NaN", "1e999", String.duplicate("9", 100), 5, nil] do
      assert {:error, :quantity_invalid} =
               MesCore.add_line(c.s, v["record_id"], line(c, %{"quantity" => q}), o()),
             inspect(q)
    end

    for t <- ["-0.1", "100.1", "x", String.duplicate("1", 50)] do
      assert {:error, :tolerance_invalid} =
               MesCore.add_line(c.s, v["record_id"], line(c, %{"tolerance_pct" => t}), o()),
             t
    end

    assert {:ok, %{"tolerance_pct" => "0"}} =
             MesCore.add_line(c.s, v["record_id"], Map.delete(line(c), "tolerance_pct"), o())
  end

  test "R-05: approval needs a line, then freezes the version", c do
    r = recipe!(c)
    {:ok, v} = MesCore.create_version(c.s, r["record_id"], o())
    assert {:error, :no_lines} = MesCore.approve_version(c.s, v["record_id"], o())
    {:ok, _} = MesCore.add_line(c.s, v["record_id"], line(c), o())
    opts = o()
    assert {:ok, a} = MesCore.approve_version(c.s, v["record_id"], opts)

    assert a["status"] == "approved" and a["approved_by"] == opts.actor_id and
             is_binary(a["approved_at"])

    assert {:error, :version_frozen} = MesCore.add_line(c.s, v["record_id"], line(c), o())
    assert {:error, :version_frozen} = MesCore.approve_version(c.s, v["record_id"], o())
  end

  test "R-06: approving a newer version supersedes the approved one", c do
    r = recipe!(c)
    {:ok, v1} = MesCore.create_version(c.s, r["record_id"], o())
    {:ok, _} = MesCore.add_line(c.s, v1["record_id"], line(c), o())
    {:ok, _} = MesCore.approve_version(c.s, v1["record_id"], o())
    {:ok, v2} = MesCore.create_version(c.s, r["record_id"], o())
    {:ok, _} = MesCore.add_line(c.s, v2["record_id"], line(c, %{"quantity" => "13"}), o())
    {:ok, a2} = MesCore.approve_version(c.s, v2["record_id"], o())
    assert a2["status"] == "approved"

    assert {:ok, %{"status" => "superseded"}} =
             Letflow.Modules.ReadApi.lookup(c.s, v1["record_id"], ["mes_recipe_version"])
  end

  test "R-07: a type id is not another type's id, and unknown ids are one refusal", c do
    r = recipe!(c)
    assert {:error, :version_not_found} = MesCore.add_line(c.s, r["record_id"], line(c), o())
    assert {:error, :version_not_found} = MesCore.approve_version(c.s, Ecto.UUID.generate(), o())
    assert {:error, :version_not_found} = MesCore.approve_version(c.s, 42, o())
  end

  test "R-08: a missing actor or key raises, a replayed key answers the stored result", c do
    assert_raise ArgumentError, fn ->
      MesCore.create_version(c.s, c.flour, %{actor_id: "x", idempotency_key: "k"})
    end

    r = recipe!(c)
    opts = o()
    {:ok, v1} = MesCore.create_version(c.s, r["record_id"], opts)

    # a replay of the same request answers the stored version, not a second one
    assert {:ok, %{"version_no" => 1, "record_id" => rid}} =
             MesCore.create_version(c.s, r["record_id"], opts)

    assert rid == v1["record_id"]

    # a different request under the same key stays refused
    assert {:error, :idempotency_key_reuse} =
             MesCore.create_version(c.s, c.flour, opts)

    assert {:ok, %{"version_no" => 2}} = MesCore.create_version(c.s, r["record_id"], o())
  end

  test "R-10: a refused supersede stops the approval and rolls both versions back", c do
    r = recipe!(c)
    {:ok, v1} = MesCore.create_version(c.s, r["record_id"], o())
    {:ok, _} = MesCore.add_line(c.s, v1["record_id"], line(c), o())
    {:ok, _} = MesCore.approve_version(c.s, v1["record_id"], o())
    {:ok, v2} = MesCore.create_version(c.s, r["record_id"], o())
    {:ok, _} = MesCore.add_line(c.s, v2["record_id"], line(c, %{"quantity" => "13"}), o())

    # The superseding write of v1 carries the key with ":sup" appended: a reserved step key is refused
    # by Records, and that refusal must come back as the approval's answer, not as a crash.
    assert {:error, :reserved_idempotency_key} =
             MesCore.approve_version(c.s, v2["record_id"], %{
               actor_id: Ecto.UUID.generate(),
               idempotency_key: "sys:step:R10"
             })

    assert {:ok, %{"status" => "approved"}} =
             Letflow.Modules.ReadApi.lookup(c.s, v1["record_id"], ["mes_recipe_version"])

    assert {:ok, %{"status" => "draft"}} =
             Letflow.Modules.ReadApi.lookup(c.s, v2["record_id"], ["mes_recipe_version"])
  end

  test "R-09: another tenant sees none of it (prefix isolation)", c do
    r = recipe!(c)
    other = Fx.installed_tenant!("t3795b")
    assert {:error, :recipe_not_found} = MesCore.create_version(other.schema, r["record_id"], o())
  end
end
