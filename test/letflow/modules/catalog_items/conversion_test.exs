defmodule Letflow.Modules.CatalogItems.ConversionTest do
  use ExUnit.Case, async: true

  alias Letflow.Modules.CatalogItems.Conversion

  # 1 big bag = 2 middle bags; 1 big bag = 1 tonne; 1 tonne = 1000 kg; 1 l-unit pair for density.
  @rows [
    %{"from_uom_id" => "big", "to_uom_id" => "mid", "factor" => "2"},
    %{"from_uom_id" => "big", "to_uom_id" => "t", "factor" => "1"},
    %{"from_uom_id" => "t", "to_uom_id" => "kg", "factor" => "1000"}
  ]

  @dims %{"kg" => "mass", "t" => "mass", "g" => "mass", "l" => "volume", "m3" => "volume"}

  defp d(s), do: Decimal.new(s)
  defp ok(r), do: elem(r, 1).amount |> Decimal.normalize() |> Decimal.to_string(:normal)

  test "same unit returns the amount" do
    assert {:ok, %{amount: a, via: [], rounded: false}} = Conversion.convert("5", "kg", "kg", [])
    assert Decimal.equal?(a, d("5"))
  end

  test "direct row, inverse row and a multi-hop path" do
    assert "2" = ok(Conversion.convert("1", "big", "mid", @rows))
    assert "0.5" = ok(Conversion.convert("1", "mid", "big", @rows))
    assert "1000" = ok(Conversion.convert(1, "big", "kg", @rows))
    # mid -> big -> t -> kg
    assert "500" = ok(Conversion.convert(d("1"), "mid", "kg", @rows))
  end

  test "no path and no density are refused" do
    assert {:error, :no_path} = Conversion.convert("1", "big", "l", @rows)
  end

  test "density path in both directions" do
    opts = [density_kg_per_l: "0.8", mass_unit: "kg", volume_unit: "l", dimensions: @dims]
    rows = [%{"from_uom_id" => "m3", "to_uom_id" => "l", "factor" => "1000"} | @rows]
    # 1 t = 1000 kg = 1250 l
    assert "1250" = ok(Conversion.convert("1", "t", "l", rows, opts))
    # 1 m3 = 1000 l = 800 kg
    assert "800" = ok(Conversion.convert("1", "m3", "kg", rows, opts))
    assert "1.25" = ok(Conversion.convert("1", "kg", "l", rows, opts))
  end

  test "density is required when only the bridge could connect" do
    rows = [%{"from_uom_id" => "m3", "to_uom_id" => "l", "factor" => "1000"} | @rows]

    assert {:error, :density_required} =
             Conversion.convert("1", "t", "l", rows,
               mass_unit: "kg",
               volume_unit: "l",
               dimensions: @dims
             )

    assert {:error, :invalid_row} =
             Conversion.convert("1", "t", "l", rows,
               density_kg_per_l: "0",
               mass_unit: "kg",
               volume_unit: "l",
               dimensions: @dims
             )
  end

  test "an item-specific row overrides the general row; inactive rows are ignored" do
    rows =
      @rows ++
        [
          %{"from_uom_id" => "big", "to_uom_id" => "mid", "factor" => "3", "item_id" => "i1"},
          %{"from_uom_id" => "big", "to_uom_id" => "pcs", "factor" => "9", "active" => false}
        ]

    assert "3" = ok(Conversion.convert("1", "big", "mid", rows, item_id: "i1"))
    assert "2" = ok(Conversion.convert("1", "big", "mid", rows, item_id: "other"))
    assert "2" = ok(Conversion.convert("1", "big", "mid", rows))
    assert {:error, :no_path} = Conversion.convert("1", "big", "pcs", rows)
  end

  test "bad amounts and bad rows are refused, never raised" do
    assert {:error, :invalid_amount} = Conversion.convert("-1", "big", "mid", @rows)
    assert {:error, :invalid_amount} = Conversion.convert("abc", "big", "mid", @rows)
    assert {:error, :invalid_amount} = Conversion.convert(nil, "big", "mid", @rows)
    assert {:error, :invalid_row} = Conversion.convert("1", "a", "b", [%{"from_uom_id" => "a"}])

    zero = [%{"from_uom_id" => "a", "to_uom_id" => "b", "factor" => "0"}]
    assert {:error, :invalid_row} = Conversion.convert("1", "a", "b", zero)
    self_row = [%{"from_uom_id" => "a", "to_uom_id" => "a", "factor" => "1"}]
    assert {:error, :invalid_row} = Conversion.convert("1", "a", "b", self_row)
  end

  test "paths longer than four rows are not followed" do
    chain =
      for {f, t} <- [{"a", "b"}, {"b", "c"}, {"c", "d"}, {"d", "e"}, {"e", "f"}],
          do: %{"from_uom_id" => f, "to_uom_id" => t, "factor" => "2"}

    assert "16" = ok(Conversion.convert("1", "a", "e", chain))
    assert {:error, :no_path} = Conversion.convert("1", "a", "f", chain)
  end

  test "item-specific packaging rows connect through a general tonne row (mixed scopes)" do
    rows = [
      %{"from_uom_id" => "big", "to_uom_id" => "t", "factor" => "1", "item_id" => "i1"},
      %{"from_uom_id" => "big", "to_uom_id" => "mid", "factor" => "2", "item_id" => "i1"},
      %{"from_uom_id" => "t", "to_uom_id" => "kg", "factor" => "1000"}
    ]

    assert "1000" = ok(Conversion.convert("1", "big", "kg", rows, item_id: "i1"))
    assert "500" = ok(Conversion.convert("1", "mid", "kg", rows, item_id: "i1"))
    # without the item the packaging rows are not part of the table
    assert {:error, :no_path} = Conversion.convert("1", "big", "kg", rows)
  end

  test "three small tanks per big tank" do
    rows = [%{"from_uom_id" => "big_tank", "to_uom_id" => "small_tank", "factor" => "3"}]
    assert "3" = ok(Conversion.convert("1", "big_tank", "small_tank", rows))
    assert "0.333333333" = ok(Conversion.convert("1", "small_tank", "big_tank", rows))
    assert "10" = ok(Conversion.convert("30", "small_tank", "big_tank", rows))
    assert "6" = ok(Conversion.convert("2", "big_tank", "small_tank", rows))
  end

  test "results are rounded half up to nine decimals and flagged" do
    rows = [%{"from_uom_id" => "a", "to_uom_id" => "b", "factor" => "3"}]
    assert {:ok, %{amount: a, rounded: true}} = Conversion.convert("1", "b", "a", rows)
    assert Decimal.to_string(a) == "0.333333333"
    assert {:ok, %{amount: b, rounded: true}} = Conversion.convert("2", "b", "a", rows)
    assert Decimal.to_string(b) == "0.666666667"
    assert {:ok, %{rounded: false}} = Conversion.convert("3", "b", "a", rows)

    opts = [density_kg_per_l: "3", mass_unit: "kg", volume_unit: "l", dimensions: @dims]
    assert {:ok, %{amount: c, rounded: true}} = Conversion.convert("1", "kg", "l", [], opts)
    assert Decimal.to_string(c) == "0.333333333"
    assert {:ok, %{rounded: false}} = Conversion.convert("1", "l", "kg", [], opts)
  end

  test "conflicting paths are refused; consistent alternative paths are accepted" do
    bad = [
      %{"from_uom_id" => "a", "to_uom_id" => "c", "factor" => "7"},
      %{"from_uom_id" => "a", "to_uom_id" => "b", "factor" => "2"},
      %{"from_uom_id" => "b", "to_uom_id" => "c", "factor" => "3"}
    ]

    assert {:error, :conversion_ambiguous} = Conversion.convert("1", "a", "c", bad)

    good = List.replace_at(bad, 0, %{"from_uom_id" => "a", "to_uom_id" => "c", "factor" => "6"})
    assert "6" = ok(Conversion.convert("1", "a", "c", good))
  end

  test "a stored loop (a->b and b->a rows) is finite; inconsistent loops are refused" do
    bad = [
      %{"from_uom_id" => "a", "to_uom_id" => "b", "factor" => "2"},
      %{"from_uom_id" => "b", "to_uom_id" => "a", "factor" => "3"}
    ]

    assert {:error, :conversion_ambiguous} = Conversion.convert("1", "a", "b", bad)
    assert {:error, :conversion_ambiguous} = Conversion.convert("1", "b", "a", bad)

    good = [
      %{"from_uom_id" => "a", "to_uom_id" => "b", "factor" => "2"},
      %{"from_uom_id" => "b", "to_uom_id" => "a", "factor" => "0.5"}
    ]

    assert "2" = ok(Conversion.convert("1", "a", "b", good))
  end

  test "density refuses two mass units and unknown dimensions" do
    opts = [density_kg_per_l: "0.8", mass_unit: "kg", volume_unit: "l", dimensions: @dims]
    assert {:error, :dimension_mismatch} = Conversion.convert("1", "kg", "g", [], opts)

    opts2 = [density_kg_per_l: "0.8", mass_unit: "kg", volume_unit: "g", dimensions: @dims]
    assert {:error, :dimension_mismatch} = Conversion.convert("1", "kg", "l", [], opts2)

    no_dims = Keyword.delete(opts, :dimensions)
    assert {:error, :dimension_mismatch} = Conversion.convert("1", "kg", "l", [], no_dims)
  end

  test "via carries the rows used: direct, inverse, multi-hop and density" do
    rows = Enum.with_index(@rows, fn r, i -> Map.put(r, "id", "r#{i}") end)

    assert {:ok, %{via: [%{row_id: "r0", inverse: false, from: "big", to: "mid"}]}} =
             Conversion.convert("1", "big", "mid", rows)

    assert {:ok, %{via: [%{row_id: "r0", inverse: true, from: "mid", to: "big"}]}} =
             Conversion.convert("1", "mid", "big", rows)

    assert {:ok, %{via: via}} = Conversion.convert("1", "mid", "kg", rows)
    assert Enum.map(via, & &1.row_id) == ["r0", "r1", "r2"]

    opts = [density_kg_per_l: "0.8", mass_unit: "kg", volume_unit: "l", dimensions: @dims]

    rows =
      rows ++ [%{"from_uom_id" => "m3", "to_uom_id" => "l", "factor" => "1000", "id" => "r3"}]

    assert {:ok, %{via: via}} = Conversion.convert("1", "t", "l", rows, opts)
    assert [%{row_id: "r2"}, %{kind: :density}] = via
  end

  # The rule is about POSTING paths (conversion is never applied at posting). The one allowed
  # caller besides the converter is the read-only route's reader `convert_read.ex` (MES U3): it
  # writes nothing, and `convert_route_test.exs` (C5) pins that.
  test "the converter is not called from any posting path (source scan)" do
    hits =
      "lib/**/*.ex"
      |> Path.wildcard()
      |> Enum.reject(
        &(&1 in [
            "lib/letflow/modules/catalog_items/conversion.ex",
            "lib/letflow/modules/catalog_items/convert_read.ex"
          ])
      )
      |> Enum.filter(&(&1 |> File.read!() |> String.contains?("CatalogItems.Conversion")))

    assert hits == []
  end
end
