defmodule Letflow.Modules.CatalogItems.ConversionTest do
  use ExUnit.Case, async: true

  alias Letflow.Modules.CatalogItems.Conversion

  # 1 big bag = 2 middle bags; 1 big bag = 1 tonne; 1 tonne = 1000 kg; 1 l-unit pair for density.
  @rows [
    %{"from_uom_id" => "big", "to_uom_id" => "mid", "factor" => "2"},
    %{"from_uom_id" => "big", "to_uom_id" => "t", "factor" => "1"},
    %{"from_uom_id" => "t", "to_uom_id" => "kg", "factor" => "1000"}
  ]

  defp d(s), do: Decimal.new(s)
  defp ok(r), do: elem(r, 1) |> Decimal.normalize() |> Decimal.to_string(:normal)

  test "same unit returns the amount" do
    assert {:ok, a} = Conversion.convert("5", "kg", "kg", [])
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
    opts = [density_kg_per_l: "0.8", mass_unit: "kg", volume_unit: "l"]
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
             Conversion.convert("1", "t", "l", rows, mass_unit: "kg", volume_unit: "l")

    assert {:error, :invalid_row} =
             Conversion.convert("1", "t", "l", rows,
               density_kg_per_l: "0",
               mass_unit: "kg",
               volume_unit: "l"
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
end
