defmodule Letflow.Modules.MesCore.Trace do
  @moduledoc """
  MES M7 (REQ-932, BP-MES-17): the backward and the forward trace of one lot, read from the stock ledger of
  the tenant. No write, no new table, no new column.

  The ledger already carries the trace: the batch record id in `related_document_id`, the item, the lot and
  the place in the slots `sku`, `lot` and `location` of the stock registration, the unit in `unit_ref`, and a
  reversal in `reverses_entry_id`. The read is an Ecto query on the tenant prefix of the `Authorized` value
  (`Letflow.Ledger.authorize/3`, the stock registration, purpose `:read`) with typed binds only: the module
  names no tenant id and builds no schema name as text (INV-1, INV-6, INV-7). A scoped reader's scope
  condition is applied to the legs, so a leg of another unit never leaves the database. The consume and
  produce postings set the `org_unit` slot from the location of the line (`BatchMovements`), so a reader
  narrowed to other units gets an empty chain, no consumed line and no movement of those batches; a reader
  with a scope but no scope column sees nothing.

  An entry that has a later reversal, and a reversal entry itself, is left out of both answers. One level
  of production only: a consumed lot that a batch made carries that batch, the chain is not followed deeper.
  Quantities: `forward/3` carries the signed leg quantity (a consume is negative); `backward/3` carries, per
  consumed lot and unit, the summed magnitude (the sum of the absolute leg quantities), a deliberate reading
  of "how much went into the batch".
  The answers carry no cursor and no limit (the cap is an open item, plan section 13 item 5).

  * `backward/3`: `%{"lot" => lot, "chain" => [%{"batch" => batch, "consumed" => [line]}]}`; a lot that was
    not produced here has an empty chain.
  * `forward/3`: `%{"lot" => lot, "movements" => [movement]}`, oldest first; a lot with no movement has an
    empty list.
  """

  import Ecto.Query

  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @produce "batch_produce"
  @consume "batch_consume"
  @columns [:k1, :k2, :k3, :k4, :k5, :k6, :k7, :k8]

  @doc "What produced `lot_id` and what went into it."
  @spec backward(String.t(), map(), term()) :: {:ok, map()} | {:error, :lot_not_found}
  def backward(prefix, %{} = a, lot_id) when is_binary(prefix) do
    with {:ok, lot} <- lot(prefix, lot_id) do
      cols = columns(a)

      chain =
        a
        |> legs(cols, lot: lot["record_id"], cause: @produce)
        |> Enum.map(& &1.batch_id)
        |> Enum.reject(&is_nil/1)
        |> Enum.uniq()
        |> Enum.map(fn batch_id ->
          %{
            "batch" => batch_ref(prefix, batch_id, true),
            "consumed" => consumed(prefix, a, cols, batch_id)
          }
        end)

      {:ok, %{"lot" => lot_ref(lot), "chain" => chain}}
    end
  end

  @doc "Where `lot_id` went: every movement of it that stands."
  @spec forward(String.t(), map(), term()) :: {:ok, map()} | {:error, :lot_not_found}
  def forward(prefix, %{} = a, lot_id) when is_binary(prefix) do
    with {:ok, lot} <- lot(prefix, lot_id) do
      cols = columns(a)

      movements =
        a
        |> legs(cols, lot: lot["record_id"])
        |> Enum.map(fn leg ->
          batch = if leg.cause in [@consume, @produce], do: batch_ref(prefix, leg.batch_id, false)

          %{
            "cause" => leg.cause,
            "quantity" => leg.quantity,
            "uom_id" => leg.unit_ref,
            "location_id" => leg.location,
            "batch" => batch,
            "posted_at" => DateTime.to_iso8601(leg.posting_time)
          }
        end)

      {:ok, %{"lot" => lot_ref(lot), "movements" => movements}}
    end
  end

  # -- the lot and the batch -------------------------------------------------------------------------

  defp lot(prefix, lot_id) do
    with true <- is_binary(lot_id),
         {:ok, %{"entity_type" => "catalog_lot"} = lot} <-
           ReadApi.lookup(prefix, lot_id, ["catalog_lot"]) do
      {:ok, lot}
    else
      _ -> {:error, :lot_not_found}
    end
  end

  defp lot_ref(lot),
    do: %{
      "lot_id" => lot["record_id"],
      "lot_code" => lot["code"],
      "item_id" => lot["item_id"]
    }

  # The batch record, its work order number and (when asked) the recipe version number.
  defp batch_ref(prefix, batch_id, with_version?) do
    batch = fetch(prefix, batch_id, "mes_batch_record")
    order = fetch(prefix, batch["work_order_id"], "mes_work_order")

    base = %{
      "batch_record_id" => batch_id,
      "batch_no" => batch["batch_no"],
      "work_order_id" => batch["work_order_id"],
      "work_order_number" => order["number"]
    }

    if with_version? do
      version = fetch(prefix, order["recipe_version_id"], "mes_recipe_version")
      Map.put(base, "recipe_version_no", version["version_no"])
    else
      base
    end
  end

  defp fetch(prefix, id, type) when is_binary(id) do
    case ReadApi.lookup(prefix, id, [type]) do
      {:ok, record} -> record
      _ -> %{}
    end
  end

  defp fetch(_prefix, _id, _type), do: %{}

  # The lines the batch consumed, summed per lot and unit; a consumed lot that a batch made carries it.
  defp consumed(prefix, a, cols, batch_id) do
    a
    |> legs(cols, batch: batch_id, cause: @consume)
    |> Enum.group_by(&{&1.lot, &1.sku, &1.unit_ref})
    |> Enum.map(fn {{lot_id, sku, unit}, legs} ->
      record = fetch(prefix, lot_id, "catalog_lot")

      %{
        "lot_id" => lot_id,
        "lot_code" => record["code"],
        "item_id" => sku,
        "quantity" => legs |> Enum.map(&Decimal.abs(&1.quantity)) |> Enum.reduce(&Decimal.add/2),
        "uom_id" => unit,
        "produced_by" => produced_by(prefix, a, cols, lot_id)
      }
    end)
    |> Enum.sort_by(&{&1["lot_code"] || "", &1["lot_id"] || ""})
  end

  defp produced_by(_prefix, _a, _cols, nil), do: nil
  defp produced_by(_prefix, _a, _cols, ""), do: nil

  defp produced_by(prefix, a, cols, lot_id) do
    a
    |> legs(cols, lot: lot_id, cause: @produce)
    |> Enum.map(& &1.batch_id)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> case do
      [] -> nil
      [batch_id | _] -> batch_ref(prefix, batch_id, false)
    end
  end

  # -- the ledger read ------------------------------------------------------------------------------

  defp columns(%{slot_names: names}) do
    col = fn name ->
      case Enum.find_index(names, &(&1 == name)) do
        nil -> nil
        i -> Enum.at(@columns, i)
      end
    end

    %{sku: col.("sku"), lot: col.("lot"), location: col.("location")}
  end

  # The legs of the entries that stand, oldest first. `lot:` and `batch:` narrow the read; `cause:` too.
  defp legs(%{} = a, cols, filters) do
    reversal =
      from(r in "ledger_entry",
        where: r.ledger_id == parent_as(:e).ledger_id and r.reverses_entry_id == parent_as(:e).id,
        select: 1
      )

    query =
      from(l in "ledger_leg",
        as: :l,
        join: e in "ledger_entry",
        as: :e,
        on: e.ledger_id == l.ledger_id and e.posting_seq == l.posting_seq,
        where:
          e.ledger_id == ^a.ledger_id and is_nil(e.reverses_entry_id) and
            not exists(subquery(reversal)),
        order_by: [asc: e.posting_seq, asc: l.leg_no],
        select: %{
          cause: e.cause,
          batch_id: e.related_document_id,
          posting_time: e.posting_time,
          quantity: l.quantity,
          unit_ref: l.unit_ref,
          sku: field(l, ^cols.sku),
          lot: field(l, ^cols.lot),
          location: field(l, ^cols.location)
        }
      )

    query
    |> scope(a)
    |> narrow(cols, filters)
    |> Repo.all(prefix: a.prefix)
  end

  defp scope(query, %{scope: :all}), do: query

  defp scope(query, %{scope: {:nodes, ids}, scope_col: col}) when not is_nil(col) do
    where(query, [l], fragment("? = ANY(?)", field(l, ^col), type(^ids, {:array, :string})))
  end

  # A scoped value without a scope column sees nothing.
  defp scope(query, _other), do: where(query, [l], false)

  defp narrow(query, cols, filters) do
    Enum.reduce(filters, query, fn
      {:lot, id}, q -> where(q, [l], field(l, ^cols.lot) == ^id)
      {:batch, id}, q -> where(q, [e: e], e.related_document_id == ^id)
      {:cause, cause}, q -> where(q, [e: e], e.cause == ^cause)
    end)
  end
end
