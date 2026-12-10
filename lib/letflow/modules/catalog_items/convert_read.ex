defmodule Letflow.Modules.CatalogItems.ConvertRead do
  @moduledoc """
  MES plan U3: the read side of the unit converter. `run/2` reads the active conversion rows, the
  unit dimensions and the optional item density of one tenant (by `prefix` alone, INV-1) and hands
  them to the pure `Letflow.Modules.CatalogItems.Conversion`. It writes nothing and posts nothing.

  Params: `"amount"`, `"from"`, `"to"` (unit record ids), optional `"item_id"`; bounded by bytes first
  (SF-01). The density bridge uses the active units coded `kg` and `l`. Answer `{:ok, map}` or
  `{:error, reason}` (the converter refusals, `{:field_invalid, name}`, `:not_found`).
  """

  alias Letflow.Modules.CatalogItems.Conversion
  alias Letflow.Modules.ReadApi

  @max_bytes 64

  @spec run(String.t(), map()) :: {:ok, map()} | {:error, term()}
  def run(prefix, params) when is_binary(prefix) and is_map(params) do
    with {:ok, amount} <- text(params, "amount"),
         {:ok, from} <- uuid(params, "from"),
         {:ok, to} <- uuid(params, "to"),
         {:ok, item_id} <- optional_uuid(params, "item_id"),
         {:ok, uoms} <- ReadApi.list_active(prefix, "catalog_uom"),
         {:ok, rows} <- ReadApi.list_active(prefix, "catalog_uom_conversion"),
         :ok <- known(uoms, [from, to]),
         {:ok, density} <- density(prefix, item_id) do
      opts = [
        item_id: item_id,
        density_kg_per_l: density,
        mass_unit: unit(uoms, "kg"),
        volume_unit: unit(uoms, "l"),
        dimensions: Map.new(uoms, &{&1["record_id"], &1["dimension"]})
      ]

      rows = Enum.map(rows, &Map.put(&1, "id", &1["record_id"]))

      with {:ok, %{amount: a, rounded: r, via: v}} <- convert(amount, from, to, rows, opts) do
        {:ok, %{"amount" => json(Decimal.normalize(a)), "rounded" => r, "via" => via(v)}}
      end
    end
  end

  def run(_prefix, _params), do: {:error, :not_found}

  # The converter raises Decimal.Error for an amount it cannot round (15+ significant digits, or an
  # overflow): a caller error, so a typed 422 and never a 500 (INV-8).
  defp convert(amount, from, to, rows, opts) do
    Conversion.convert(amount, from, to, rows, opts)
  rescue
    Decimal.Error -> {:error, :invalid_amount}
  end

  defp text(params, key) do
    case Map.get(params, key) do
      v when is_binary(v) and byte_size(v) in 1..@max_bytes -> {:ok, v}
      _ -> {:error, {:field_invalid, key}}
    end
  end

  defp uuid(params, key) do
    with {:ok, v} <- text(params, key),
         {:ok, id} <- Ecto.UUID.cast(v),
         do: {:ok, id},
         else: (_ -> {:error, {:field_invalid, key}})
  end

  defp optional_uuid(params, key),
    do: if(Map.has_key?(params, key), do: uuid(params, key), else: {:ok, nil})

  defp known(uoms, ids) do
    have = MapSet.new(uoms, & &1["record_id"])
    if Enum.all?(ids, &MapSet.member?(have, &1)), do: :ok, else: {:error, :not_found}
  end

  defp density(_prefix, nil), do: {:ok, nil}

  defp density(prefix, item_id) do
    case ReadApi.lookup(prefix, item_id, ["catalog_item"]) do
      {:ok, %{"entity_type" => "catalog_item"} = item} -> {:ok, Map.get(item, "density_kg_per_l")}
      _ -> {:error, :not_found}
    end
  end

  defp unit(uoms, code) do
    Enum.find_value(uoms, fn u ->
      if is_binary(u["code"]) and String.downcase(u["code"]) == code, do: u["record_id"]
    end)
  end

  # JSON-safe steps: decimals as strings, atoms as text.
  defp via(steps), do: Enum.map(steps, &Map.new(&1, fn {k, v} -> {to_string(k), json(v)} end))

  defp json(%Decimal{} = d), do: Decimal.to_string(d, :normal)
  defp json(v) when is_atom(v) and not is_nil(v) and not is_boolean(v), do: Atom.to_string(v)
  defp json(v), do: v
end
