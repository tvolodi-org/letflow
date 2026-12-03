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
  (false rows are ignored). Every row is usable both ways (the inverse is `1 / factor`).

  Order of the search: an item-specific rows alone first (when `:item_id` is given), then the general
  rows alone; paths of up to 4 rows; the shortest path wins. The density path
  (`:density_kg_per_l`, `:mass_unit`, `:volume_unit`) converts `from` to the kg unit, applies
  the density, and continues from the litre unit; it is tried only when no direct path exists.
  """

  @max_hops 4

  @type row :: map()
  @type error :: :invalid_amount | :invalid_row | :no_path | :density_required

  @doc """
  Convert `amount` from unit id `from` to unit id `to` through `rows`.

  Options: `:item_id`, `:density_kg_per_l` (positive), `:mass_unit` (id of the kg unit),
  `:volume_unit` (id of the litre unit).
  """
  @spec convert(term(), String.t(), String.t(), [row()], keyword()) ::
          {:ok, Decimal.t()} | {:error, error()}
  def convert(amount, from, to, rows, opts \\ []) when is_list(rows) do
    with {:ok, amount} <- positive_or_zero(amount),
         {:ok, edges} <- edges(rows) do
      item = Keyword.get(opts, :item_id)

      case ratio(from, to, edges, item) do
        {:ok, r} -> {:ok, Decimal.mult(amount, r)}
        :error -> via_density(amount, from, to, edges, item, opts)
      end
    end
  end

  defp via_density(amount, from, to, edges, item, opts) do
    mass = Keyword.get(opts, :mass_unit)
    vol = Keyword.get(opts, :volume_unit)
    density = Keyword.get(opts, :density_kg_per_l)

    cond do
      is_nil(mass) or is_nil(vol) ->
        {:error, :no_path}

      is_nil(density) ->
        if bridge?(from, to, mass, vol, edges, item),
          do: {:error, :density_required},
          else: {:error, :no_path}

      true ->
        with {:ok, d} <- positive(density),
             {:ok, a} <- try_bridge(from, to, mass, vol, d, edges, item) do
          {:ok, Decimal.mult(amount, a)}
        end
    end
  end

  # from -> kg -> litre -> to, or from -> litre -> kg -> to.
  defp try_bridge(from, to, mass, vol, d, edges, item) do
    # kg -> l divides by the density; l -> kg multiplies by it.
    with :error <- bridge_ratio(from, to, mass, vol, Decimal.div(1, d), edges, item),
         :error <- bridge_ratio(from, to, vol, mass, d, edges, item) do
      {:error, :no_path}
    end
  end

  # `factor` converts one `a` unit to `b` units (the density step).
  defp bridge_ratio(from, to, a, b, factor, edges, item) do
    with {:ok, r1} <- ratio(from, a, edges, item),
         {:ok, r2} <- ratio(b, to, edges, item) do
      {:ok, r1 |> Decimal.mult(factor) |> Decimal.mult(r2)}
    end
  end

  defp bridge?(from, to, mass, vol, edges, item) do
    (ratio(from, mass, edges, item) != :error and ratio(vol, to, edges, item) != :error) or
      (ratio(from, vol, edges, item) != :error and ratio(mass, to, edges, item) != :error)
  end

  # Shortest path ratio; item-specific rows first, then the general rows.
  defp ratio(same, same, _edges, _item), do: {:ok, Decimal.new(1)}

  defp ratio(from, to, edges, item) do
    scopes = if item, do: [item, nil], else: [nil]

    Enum.find_value(scopes, :error, fn scope ->
      graph = Enum.filter(edges, &(&1.item == scope))

      case search([{from, Decimal.new(1)}], MapSet.new([from]), to, graph, @max_hops) do
        {:ok, _} = ok -> ok
        :error -> nil
      end
    end)
  end

  defp search([], _seen, _to, _graph, _hops), do: :error
  defp search(_frontier, _seen, _to, _graph, 0), do: :error

  defp search(frontier, seen, to, graph, hops) do
    next =
      for {node, acc} <- frontier, e <- graph, e.from == node, not MapSet.member?(seen, e.to) do
        {e.to, Decimal.mult(acc, e.factor)}
      end

    case Enum.find(next, fn {n, _} -> n == to end) do
      {_, r} ->
        {:ok, r}

      nil ->
        seen = Enum.reduce(next, seen, fn {n, _}, s -> MapSet.put(s, n) end)
        search(Enum.uniq_by(next, &elem(&1, 0)), seen, to, graph, hops - 1)
    end
  end

  # Each row becomes two directed edges.
  defp edges(rows) do
    Enum.reduce_while(rows, {:ok, []}, fn row, {:ok, acc} ->
      case edge(row) do
        :skip -> {:cont, {:ok, acc}}
        {:ok, es} -> {:cont, {:ok, es ++ acc}}
        :error -> {:halt, {:error, :invalid_row}}
      end
    end)
  end

  defp edge(%{"active" => false}), do: :skip

  defp edge(%{"from_uom_id" => f, "to_uom_id" => t, "factor" => factor} = row)
       when is_binary(f) and is_binary(t) and f != t do
    case positive(factor) do
      {:ok, fac} ->
        item = Map.get(row, "item_id")
        item = if is_binary(item) and item != "", do: item, else: nil

        {:ok,
         [
           %{from: f, to: t, factor: fac, item: item},
           %{from: t, to: f, factor: Decimal.div(1, fac), item: item}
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
