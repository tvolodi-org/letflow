defmodule Letflow.Modules.CatalogItems.Conversion do
  @moduledoc """
  The pure unit converter of the conversion table (MES plan U2, owner A.6). No database, no
  clock: the caller reads the `catalog_uom_conversion` rows and passes them in.

  Practice followed: ISO 80000 / SI style unit relations, one table of ratios between named
  units ("1 big bag = 2 middle bags", "1 big bag = 1 tonne"); density is the only bridge between
  a mass unit and a volume unit. Installation customisation points: the rows of the table
  (tenant admin, per tenant), an item-specific row (`item_id`) that overrides the general row,
  and the `catalog_item` density. Nothing here is applied at posting.

  A row is a map with string keys `"from_uom_id"`, `"to_uom_id"`, `"factor"` (a positive
  decimal or its string: 1 `from` = `factor` `to`), optional `"item_id"`, optional `"active"`
  (false rows are ignored), optional `"id"` (the record id, echoed in `via.row_id`). Every row is usable both ways (the inverse is `1 / factor`).

  Effective table: the general rows plus the item-specific rows of `:item_id`; an item-specific
  row replaces the general row of the same unit pair (either direction), so packaging rows of one
  item and a general `tonne -> kg` row connect in one path. All simple paths of up to 4 rows are
  enumerated; the shortest is used, and when another path gives a different factor (compared to
  12 decimals) the conversion is refused as `:conversion_ambiguous`.

  The density path (`:density_kg_per_l`, `:mass_unit`, `:volume_unit`, `:dimensions`) is tried
  only when no table path exists. `:dimensions` maps unit id to its U1 dimension ("mass",
  "volume", ...): `from` and `to` must be one mass and one volume unit and the two bridge units
  must be a mass and a volume unit, else `:dimension_mismatch`.

  Refusal atoms (the plan's names in brackets): `:no_path` ["conversion_not_found"],
  `:density_required` ["density_missing"], `:conversion_ambiguous`. The path cap is 4 rows (the
  plan's 3 is an unconfirmed [G] assumption).

  The result is a map: `amount` (rounded half up to 9 decimals), `rounded` (true when rounding
  changed the value) and `via`, the steps used (`%{from, to, factor, row_id, inverse}`; the
  density step is `%{kind: :density, density: d, from, to, factor}`).
  """

  @max_hops 4
  @scale 9

  @type row :: map()
  @type error ::
          :invalid_amount
          | :invalid_row
          | :no_path
          | :density_required
          | :conversion_ambiguous
          | :dimension_mismatch
  @type result :: %{amount: Decimal.t(), rounded: boolean(), via: [map()]}

  @doc """
  Convert `amount` from unit id `from` to unit id `to` through `rows`.

  Options: `:item_id`, `:density_kg_per_l` (positive), `:mass_unit` (id of the kg unit),
  `:volume_unit` (id of the litre unit), `:dimensions` (unit id => dimension string).
  """
  @spec convert(term(), String.t(), String.t(), [row()], keyword()) ::
          {:ok, result()} | {:error, error()}
  def convert(amount, from, to, rows, opts \\ []) when is_list(rows) do
    with {:ok, amount} <- positive_or_zero(amount),
         {:ok, edges} <- edges(rows, Keyword.get(opts, :item_id)),
         {:ok, factor, via} <- factor(from, to, edges, opts) do
      # 20 decimals absorb the noise of an inverse factor (1/3 * 3); rounding is judged after that.
      exact = amount |> Decimal.mult(factor) |> Decimal.round(20, :half_up)
      amount = Decimal.round(exact, @scale, :half_up)
      {:ok, %{amount: amount, rounded: not Decimal.equal?(amount, exact), via: via}}
    end
  end

  defp factor(from, to, edges, opts) do
    case ratio(from, to, edges) do
      {:ok, _, _} = ok -> ok
      {:error, _} = e -> e
      :error -> via_density(from, to, edges, opts)
    end
  end

  defp via_density(from, to, edges, opts) do
    mass = Keyword.get(opts, :mass_unit)
    vol = Keyword.get(opts, :volume_unit)

    if is_nil(mass) or is_nil(vol) do
      {:error, :no_path}
    else
      dims = Keyword.get(opts, :dimensions) || %{}

      case {dim(dims, from), dim(dims, to), dim(dims, mass), dim(dims, vol)} do
        {"mass", "volume", "mass", "volume"} -> bridge(from, to, mass, vol, :down, edges, opts)
        {"volume", "mass", "mass", "volume"} -> bridge(from, to, vol, mass, :up, edges, opts)
        _ -> {:error, :dimension_mismatch}
      end
    end
  end

  # from -> a (table), a -> b (density), b -> to (table). `:down` is kg -> l (divide).
  defp bridge(from, to, a, b, dir, edges, opts) do
    with {:ok, leg1, via1} <- leg(ratio(from, a, edges)),
         {:ok, leg2, via2} <- leg(ratio(b, to, edges)),
         {:ok, d} <- density(Keyword.get(opts, :density_kg_per_l)) do
      step = if dir == :down, do: Decimal.div(1, d), else: d

      mid = %{kind: :density, density: d, from: a, to: b, factor: step}
      {:ok, leg1 |> Decimal.mult(step) |> Decimal.mult(leg2), via1 ++ [mid] ++ via2}
    end
  end

  defp leg({:ok, _, _} = ok), do: ok
  defp leg({:error, _} = e), do: e
  defp leg(:error), do: {:error, :no_path}

  defp density(nil), do: {:error, :density_required}

  defp density(v) do
    case positive(v) do
      {:ok, d} -> {:ok, d}
      _ -> {:error, :invalid_row}
    end
  end

  defp dim(dims, id) do
    case Map.get(dims, id) do
      d when is_binary(d) -> d
      _ -> nil
    end
  end

  # {:ok, factor, via} of the shortest path, :error when none, {:error, :conversion_ambiguous}.
  defp ratio(same, same, _edges), do: {:ok, Decimal.new(1), []}

  defp ratio(from, to, edges) do
    case paths(from, to, edges, [from], Decimal.new(1), [], @max_hops) do
      [] ->
        :error

      found ->
        {f, via} = Enum.min_by(found, fn {_f, via} -> length(via) end)
        key = &Decimal.round(elem(&1, 0), 12, :half_up)

        if Enum.all?(found, &Decimal.equal?(key.(&1), key.({f, via}))),
          do: {:ok, f, via},
          else: {:error, :conversion_ambiguous}
    end
  end

  defp paths(_node, _to, _edges, _seen, _acc, _via, 0), do: []

  defp paths(node, to, edges, seen, acc, via, hops) do
    for e <- edges, e.from == node, e.to not in seen, reduce: [] do
      found ->
        f = Decimal.mult(acc, e.factor)
        v = via ++ [step(e)]

        if e.to == to,
          do: [{f, v} | found],
          else: paths(e.to, to, edges, [e.to | seen], f, v, hops - 1) ++ found
    end
  end

  defp step(e),
    do: %{from: e.from, to: e.to, factor: e.factor, row_id: e.row_id, inverse: e.inverse}

  # Item-specific rows replace the general row of the same unordered pair.
  defp edges(rows, item) do
    Enum.reduce_while(rows, {:ok, []}, fn row, {:ok, acc} ->
      case edge(row) do
        :skip -> {:cont, {:ok, acc}}
        {:ok, es} -> {:cont, {:ok, es ++ acc}}
        :error -> {:halt, {:error, :invalid_row}}
      end
    end)
    |> case do
      {:ok, all} -> {:ok, effective(all, item)}
      error -> error
    end
  end

  defp effective(all, item) do
    mine = Enum.filter(all, &(not is_nil(item) and &1.item == item))
    pairs = MapSet.new(mine, &Enum.sort([&1.from, &1.to]))

    generic =
      Enum.filter(
        all,
        &(is_nil(&1.item) and not MapSet.member?(pairs, Enum.sort([&1.from, &1.to])))
      )

    mine ++ generic
  end

  # Each row becomes two directed edges.
  defp edge(%{"active" => false}), do: :skip

  defp edge(%{"from_uom_id" => f, "to_uom_id" => t, "factor" => factor} = row)
       when is_binary(f) and is_binary(t) and f != t do
    case positive(factor) do
      {:ok, fac} ->
        item = Map.get(row, "item_id")
        item = if is_binary(item) and item != "", do: item, else: nil

        {:ok,
         [
           %{from: f, to: t, factor: fac, item: item, row_id: Map.get(row, "id"), inverse: false},
           %{
             from: t,
             to: f,
             factor: Decimal.div(1, fac),
             item: item,
             row_id: Map.get(row, "id"),
             inverse: true
           }
         ]}

      _ ->
        :error
    end
  end

  defp edge(_), do: :error

  defp positive_or_zero(v) do
    case to_decimal(v) do
      {:ok, d} -> if Decimal.negative?(d), do: {:error, :invalid_amount}, else: {:ok, d}
      :error -> {:error, :invalid_amount}
    end
  end

  defp positive(v) do
    case to_decimal(v) do
      {:ok, d} -> if Decimal.positive?(d), do: {:ok, d}, else: {:error, :invalid_row}
      :error -> {:error, :invalid_row}
    end
  end

  defp to_decimal(%Decimal{} = d),
    do: if(Decimal.nan?(d) or Decimal.inf?(d), do: :error, else: {:ok, d})

  defp to_decimal(i) when is_integer(i), do: {:ok, Decimal.new(i)}

  defp to_decimal(s) when is_binary(s) and byte_size(s) <= 40 do
    case Decimal.parse(s) do
      {d, ""} -> to_decimal(d)
      _ -> :error
    end
  end

  defp to_decimal(_), do: :error
end
