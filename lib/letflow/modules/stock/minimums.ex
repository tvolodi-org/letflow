defmodule Letflow.Modules.Stock.Minimums do
  @moduledoc """
  T-4225 / BP-STOCK-56 / owner D-269: one minimum quantity per item AND place, and the low-stock list.

  The minimum is master data of the pair `(item, place)` in the per-tenant table `stock_minimum`; it is
  in the item's base unit. Nothing is posted: the on-hand quantity is only READ from the stock ledger
  (all balance pages at one cutoff, summed per pair over org unit, responsible and lot; the sum is
  unit-agnostic: a pair held in more than one unit sums the quantities as they are booked). A pair without a row has no minimum and is never listed.

  All queries are schemaless Ecto with `prefix:` (INV-1); no SQL string is built. The routes serve
  tenant-wide holders only (the rows carry no org-unit scope).

  Refusals: `{:error, :not_found}` (an item or place that does not exist in this tenant, INV-5),
  `{:error, :field_invalid}`, `{:error, :minimum_invalid}`, `{:error, :master_inactive}`,
  `{:error, :too_many_minimums}`.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Locations
  alias Letflow.Modules.Stock.StockWorkbook
  alias Letflow.Repo

  @max_rows 10_000
  @max_bytes 20
  @max_int_digits 12
  @max_scale 6
  @keys ["sku", "location", "minimum"]

  @doc "Sets (creates or replaces) the minimum of one pair. Returns the row view."
  @spec put(String.t(), term(), String.t()) :: {:ok, map()} | {:error, atom()}
  def put(prefix, body, actor_id) when is_map(body) and not is_struct(body) do
    with :ok <- keys_ok(body),
         {:ok, item_id} <- uuid(Map.get(body, "sku")),
         {:ok, loc_id} <- uuid(Map.get(body, "location")),
         {:ok, minimum} <- parse_minimum(Map.get(body, "minimum")),
         :ok <- masters(prefix, item_id, loc_id),
         {:ok, id} <- upsert(prefix, item_id, loc_id, minimum, actor_id),
         %{} = stored <- row(prefix, id) do
      {:ok, prefix |> view(stored, nil, %{}) |> Map.drop(["on_hand", "shortfall", "below"])}
    else
      nil -> {:error, :not_found}
      other -> other
    end
  end

  def put(_prefix, _body, _actor), do: {:error, :field_invalid}

  @doc "Deletes one minimum by id."
  @spec delete(String.t(), term()) :: :ok | {:error, :not_found}
  def delete(prefix, id) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         {1, _} <-
           Repo.delete_all(from(m in "stock_minimum", where: m.id == type(^uuid, :binary_id)),
             prefix: prefix
           ) do
      :ok
    else
      _ -> {:error, :not_found}
    end
  end

  @doc """
  The minimums with `on_hand` and `below`; `below_only?` keeps the pairs whose on-hand is under the
  minimum. `authorized` is the tenant-wide ledger read authorization.
  """
  @spec list(map(), boolean()) :: {:ok, map()} | {:error, atom()}
  def list(%{prefix: prefix, scope: :all} = authorized, below_only?) do
    with {:ok, cutoff, raw} <- StockWorkbook.read_all_balances(authorized) do
      on_hand = on_hand_by_pair(raw)

      rows =
        from(m in "stock_minimum",
          select: %{
            id: type(m.id, :string),
            item_id: type(m.item_id, :string),
            location_id: type(m.location_id, :string),
            minimum: m.minimum,
            updated_at: m.updated_at
          },
          # `on_hand` comes from the ledger, so `below` cannot be filtered in SQL. The table never holds
          # more than @max_rows rows (`put/3` checks the cap under a per-tenant advisory lock, so
          # concurrent writers cannot overshoot it), so this limit is a safety bound that is not
          # reached; the order makes any truncation deterministic.
          order_by: [m.item_id, m.location_id, m.id],
          limit: ^@max_rows
        )
        |> Repo.all(prefix: prefix)
        |> Enum.map(&view(prefix, &1, nil, on_hand))
        |> Enum.filter(&(not below_only? or &1["below"]))
        |> Enum.sort_by(&{&1["item_code"] || "", &1["location_code"] || "", &1["id"]})

      {:ok, %{"rows" => rows, "cutoff_seq" => cutoff, "count" => length(rows)}}
    end
  end

  def list(_authorized, _below_only?), do: {:error, :not_found}

  # --- validation -------------------------------------------------------------------------------

  defp keys_ok(body),
    do: if(Enum.all?(Map.keys(body), &(&1 in @keys)), do: :ok, else: {:error, :field_invalid})

  defp uuid(v) when is_binary(v) and byte_size(v) == 36 do
    case Ecto.UUID.cast(v) do
      {:ok, u} -> {:ok, u}
      :error -> {:error, :field_invalid}
    end
  end

  defp uuid(_), do: {:error, :field_invalid}

  defp parse_minimum(v) when is_integer(v) and v >= 0 and v < 1_000_000_000_000,
    do: check_decimal(Decimal.new(v))

  defp parse_minimum(v) when is_integer(v), do: {:error, :minimum_invalid}

  defp parse_minimum(v) when is_float(v), do: parse_minimum(Float.to_string(v))

  defp parse_minimum(v) when is_binary(v) and byte_size(v) <= @max_bytes do
    case Regex.match?(~r/\A-?\d+(\.\d+)?\z/, v) and Decimal.parse(v) do
      {d, ""} -> check_decimal(d)
      _ -> {:error, :minimum_invalid}
    end
  end

  defp parse_minimum(_), do: {:error, :minimum_invalid}

  defp check_decimal(d) do
    d = Decimal.normalize(d)
    {int_digits, scale} = digits(d)

    cond do
      Decimal.compare(d, 0) == :lt -> {:error, :minimum_invalid}
      scale > @max_scale or int_digits > @max_int_digits -> {:error, :minimum_invalid}
      true -> {:ok, d}
    end
  end

  defp digits(%Decimal{coef: coef, exp: exp}) do
    n = coef |> Integer.to_string() |> byte_size()
    scale = max(-exp, 0)
    {max(n + exp, 0), scale}
  end

  defp masters(prefix, item_id, loc_id) do
    with {:ok, _} <- CatalogItems.lookup(prefix, item_id),
         {:ok, _} <- Locations.lookup(prefix, loc_id) do
      if CatalogItems.active?(prefix, item_id) and Locations.active?(prefix, loc_id),
        do: :ok,
        else: {:error, :master_inactive}
    else
      _ -> {:error, :not_found}
    end
  end

  # --- storage ----------------------------------------------------------------------------------

  defp upsert(prefix, item_id, loc_id, minimum, actor_id) do
    now = DateTime.utc_now()
    {:ok, actor} = Ecto.UUID.cast(actor_id)

    Repo.transaction(fn ->
      existing =
        Repo.one(
          from(m in "stock_minimum",
            where:
              m.item_id == type(^item_id, :binary_id) and
                m.location_id == type(^loc_id, :binary_id),
            select: type(m.id, :string),
            lock: "FOR UPDATE"
          ),
          prefix: prefix
        )

      cond do
        existing ->
          Repo.update_all(
            from(m in "stock_minimum", where: m.id == type(^existing, :binary_id)),
            [set: [minimum: minimum, updated_by: Ecto.UUID.dump!(actor), updated_at: now]],
            prefix: prefix
          )

          existing

        cap_reached?(prefix) ->
          Repo.rollback(:too_many_minimums)

        true ->
          # A concurrent PUT of the same new pair finds no row to lock above; the unique index
          # arbitrates and the later writer updates the winner's row (INV-8: no 500).
          {_n, [%{id: row_id}]} =
            Repo.insert_all(
              "stock_minimum",
              [
                %{
                  id: Ecto.UUID.dump!(Ecto.UUID.generate()),
                  item_id: Ecto.UUID.dump!(item_id),
                  location_id: Ecto.UUID.dump!(loc_id),
                  minimum: minimum,
                  updated_by: Ecto.UUID.dump!(actor),
                  inserted_at: now,
                  updated_at: now
                }
              ],
              prefix: prefix,
              on_conflict: {:replace, [:minimum, :updated_by, :updated_at]},
              conflict_target: [:item_id, :location_id],
              returning: [:id]
            )

          {:ok, row_uuid} = Ecto.UUID.load(row_id)
          row_uuid
      end
    end)
    |> case do
      {:ok, id} -> {:ok, id}
      {:error, reason} -> {:error, reason}
    end
  end

  # Test seam: the cap can only be lowered.
  defp cap do
    case Application.get_env(:letflow, :stock_minimum_cap) do
      n when is_integer(n) and n in 1..@max_rows -> n
      _ -> @max_rows
    end
  end

  defp row(prefix, id) do
    from(m in "stock_minimum",
      where: m.id == type(^id, :binary_id),
      select: %{
        id: type(m.id, :string),
        item_id: type(m.item_id, :string),
        location_id: type(m.location_id, :string),
        minimum: m.minimum,
        updated_at: m.updated_at
      }
    )
    |> Repo.one(prefix: prefix)
  end

  # --- views ------------------------------------------------------------------------------------

  defp on_hand_by_pair(raw_rows) do
    Enum.reduce(raw_rows, %{}, fn row, acc ->
      [sku, loc | _] = row.k
      q = Decimal.new(row.quantity)
      Map.update(acc, {sku, loc}, q, &Decimal.add(&1, q))
    end)
  end

  defp view(prefix, m, _unused, on_hand_map) do
    on_hand = Map.get(on_hand_map, {m.item_id, m.location_id}, Decimal.new(0))
    below = Decimal.compare(on_hand, m.minimum) == :lt
    {item_code, item_name} = names(CatalogItems.lookup(prefix, m.item_id))
    {loc_code, loc_name} = names(Locations.lookup(prefix, m.location_id))

    %{
      "id" => m.id,
      "sku" => m.item_id,
      "item_code" => item_code,
      "item_name" => item_name,
      "location" => m.location_id,
      "location_code" => loc_code,
      "location_name" => loc_name,
      "minimum" => dec(m.minimum),
      "on_hand" => dec(on_hand),
      "shortfall" => if(below, do: dec(Decimal.sub(m.minimum, on_hand)), else: "0"),
      "below" => below,
      "updated_at" => m.updated_at
    }
  end

  defp names({:ok, rec}), do: {rec["code"], rec["name"]}
  defp names(_), do: {nil, nil}

  defp dec(%Decimal{} = d), do: d |> Decimal.normalize() |> Decimal.to_string(:normal)

  # The cap check and the insert of a new pair run under one transaction-scoped advisory lock keyed
  # on the tenant schema, so two concurrent PUTs of different new pairs cannot both pass the count.
  defp cap_reached?(prefix) do
    Repo.one(from(f in fragment("SELECT pg_advisory_xact_lock(hashtext(?))", ^prefix), select: 1))

    Repo.aggregate(from(m in "stock_minimum", select: m.id), :count, prefix: prefix) >= cap()
  end
end
