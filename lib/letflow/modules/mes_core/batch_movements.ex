defmodule Letflow.Modules.MesCore.BatchMovements do
  @moduledoc """
  MES M4b (REQ-929): consume recipe ingredients out of stock and produce the output lot of a work order
  that is `in_progress`, and list what the order moved.

  Practice followed: ISA-95 material consumed and produced, ISO 9001 clause 8.5.2 traceability. The
  customisation points are the recipe lines, the lots, the locations and `lot_hold_enabled` (REQ-920).

  Every movement belongs to the order's LATEST batch record (highest `batch_no`; `:no_batches` when the
  order has none): its id is the posting's `related_document_id`, and the order id is its
  `correlation_id` (the read route selects by it). The posting is the one task of the `mes_batch_movement`
  process of the pack (`Letflow.Modules.MesCore.Handlers` line plus the `stock` batch line, decision
  0082), completed here as the calling user, so the engine's own rules apply: the completer needs
  `MesBatchPost` AND the stock post permission, the composed posting guard (freeze, lot hold) and the
  balance check decide. The task is a `module_task`, so My Tasks cannot complete it with other values.

  One call is ONE transaction under the recipes advisory lock: the output lot (born `quarantine`), the
  instance, its completion (the ledger entries) and the `mes_core` audit entry commit together or not
  at all. A refusal writes nothing, and it leaves the `Idempotency-Key` unclaimed; a key that was
  claimed by a committed call answers `:idempotency_key_reuse`.

  Stock is held per responsible employee (every receipt names one), so a line, and the output, may
  name the holder in `responsible_id` (a live `org_employee`); without it the movement is on the
  unassigned stock of the place. The server does not guess a holder.

  `prefix` comes from the authenticated tenant on the server side. `opts` (a map): `:actor_id`,
  `:idempotency_key` and `:credential` (the caller's own sign-in credential).
  """

  import Ecto.Query, only: [from: 2]

  require Logger

  alias Letflow.Audit
  alias Letflow.Definitions
  alias Letflow.Definitions.OwnerStamp
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Engine
  alias Letflow.Engine.IdempotentReplay
  alias Letflow.Engine.Task
  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Locations
  alias Letflow.Modules.MesCore.Recipes
  alias Letflow.Modules.ProcessActivator
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @definition "mes_batch_movement"
  @order "mes_work_order"
  @batch "mes_batch_record"
  @version "mes_recipe_version"
  @line "mes_recipe_line"
  @max_lines 20
  @max_lot_code 50
  @document_type "mes.batch"
  @causes ["batch_consume", "batch_produce"]

  @doc "The process key of the movement process of the pack."
  @spec definition() :: String.t()
  def definition, do: @definition

  @doc "Consumes `lines` (`lot_id`, `location_id`, `quantity`, optional `uom_id`, `responsible_id`)."
  @spec consume(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def consume(prefix, order_id, attrs, opts) when is_binary(prefix) and is_map(attrs) do
    run(prefix, opts, "consume/4", fn actor, key ->
      with {:ok, order} <- running_order(prefix, order_id),
           :ok <- unused_key(prefix, key),
           {:ok, lines} <- consume_lines(prefix, order, attrs["lines"]),
           :ok <- hold_stock(prefix),
           {:ok, moved} <- move(prefix, order, "consume", lines, actor, key, opts),
           :ok <- audit(prefix, actor, "mes_batch_record.consumed", order, lines) do
        {:ok, moved}
      end
    end)
  end

  @doc "Creates the output lot (`quarantine`) of the order's product and posts it to `location_id`."
  @spec produce(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def produce(prefix, order_id, attrs, opts) when is_binary(prefix) and is_map(attrs) do
    run(prefix, opts, "produce/4", fn actor, key ->
      with {:ok, order} <- running_order(prefix, order_id),
           :ok <- unused_key(prefix, key),
           {:ok, code} <- lot_code(attrs["lot_code"]),
           {:ok, qty} <- Recipes.decimal(attrs["quantity"], :quantity_invalid, :gt),
           {:ok, place} <- place(prefix, attrs["location_id"]),
           {:ok, place} <- held_by(prefix, place, attrs["responsible_id"]),
           :ok <- hold_stock(prefix),
           {:ok, lot} <- output_lot(prefix, order, code, actor, key),
           line = %{
             sku: order.product,
             lot: lot["record_id"],
             uom: order.uom,
             qty: qty,
             place: place
           },
           {:ok, moved} <- move(prefix, order, "produce", [line], actor, key, opts),
           :ok <- audit(prefix, actor, "mes_batch_record.produced", order, [line]) do
        {:ok, Map.put(moved, "lot_id", lot["record_id"])}
      end
    end)
  end

  @doc """
  The consume and produce legs of one order, oldest first. `authorized` is the read value of the
  `stock` ledger for the caller; `{:error, :order_not_found}` for an unknown or foreign order.
  """
  @spec movements(String.t(), term(), term()) ::
          {:ok, [map()]} | {:error, term()}
  def movements(prefix, order_id, authorized) when is_binary(prefix) do
    with {:ok, oid} <- Recipes.fetch(prefix, order_id, @order, :order_not_found) do
      read_entries(authorized, oid, %{limit: 100}, [])
    end
  end

  defp read_entries(authorized, order_id, page, acc) do
    case Letflow.Ledger.entries(authorized, %{"correlation_id" => order_id}, page) do
      {:ok, %{rows: rows, next_cursor: nil}} ->
        {:ok, Enum.flat_map(acc ++ rows, &legs(&1, authorized.slot_names))}

      {:ok, %{rows: rows, next_cursor: cursor}} ->
        read_entries(authorized, order_id, %{limit: 100, cursor: cursor}, acc ++ rows)

      {:error, reason} ->
        {:error, reason}
    end
  end

  # One row per leg. A leg's balance key `k` is in the slot order of the stock registration; a leg of
  # a scoped reader that the reader may not see carries no key and is left out.
  defp legs(%{cause: cause} = entry, slot_names) when cause in @causes do
    Enum.flat_map(entry.legs, fn
      %{k: values} = leg ->
        slots = slot_names |> Enum.zip(values) |> Map.new()

        [
          %{
            "cause" => cause,
            "batch_record_id" => entry.related_document_id,
            "item_id" => slots["sku"],
            "lot_id" => slots["lot"],
            "location_id" => slots["location"],
            "responsible_id" => if(slots["responsible"] != "", do: slots["responsible"]),
            "quantity" => leg.quantity,
            "uom_id" => leg.unit_ref,
            "posted_at" => DateTime.to_iso8601(entry.posting_time)
          }
        ]

      _masked ->
        []
    end)
  end

  defp legs(_other, _slot_names), do: []

  # -- the transaction --------------------------------------------------------------------------

  defp run(prefix, opts, fname, fun) do
    with :ok <- ensure_active(prefix),
         :ok <- prepare_writes(prefix) do
      Recipes.run(prefix, opts, fname, fun)
    end
  end

  # The start and the completion run inside `Recipes.run`'s transaction, where the engine cannot
  # create the handler targets' type instances: without this a company's first posting is refused.
  defp prepare_writes(prefix) do
    case Engine.prepare_definition_writes(@definition, prefix) do
      :ok -> :ok
      {:error, reason} -> {:error, {:completion, reason}}
    end
  end

  defp running_order(prefix, order_id) do
    with {:ok, oid} <- Recipes.fetch(prefix, order_id, @order, :order_not_found),
         {:ok, %{"status" => status} = fv} <- ReadApi.lookup(prefix, oid, [@order]),
         :ok <-
           if(status == "in_progress", do: :ok, else: {:error, :order_not_in_progress}),
         {:ok, %{"status" => "approved"}} <-
           ReadApi.lookup(prefix, fv["recipe_version_id"], [@version]),
         {:ok, batch} <- latest_batch(prefix, oid) do
      {:ok,
       %{
         id: oid,
         batch: batch,
         version: fv["recipe_version_id"],
         product: fv["product_item_id"],
         uom: fv["uom_id"]
       }}
    else
      {:ok, %{}} -> {:error, :version_not_approved}
      {:error, :not_found} -> {:error, :order_not_found}
      other -> other
    end
  end

  defp latest_batch(prefix, order_id) do
    case Recipes.rows(prefix, @batch, "work_order_id", order_id) do
      [] -> {:error, :no_batches}
      rows -> {:ok, rows |> Enum.max_by(fn {_, fv} -> fv["batch_no"] end) |> elem(0)}
    end
  end

  # A claimed key is one committed movement: nothing is posted twice.
  defp unused_key(prefix, key) do
    case IdempotentReplay.lookup(start_key(key), prefix) do
      :none -> :ok
      {:ok, _original} -> {:error, :idempotency_key_reuse}
      {:error, _} = error -> error
    end
  end

  defp start_key(key), do: "mes-movement:" <> key

  # MES-S2 (decision 0087), the engine's lock order: the stock ledger hold comes before any lot lock
  # and before the audit chain (the movement's instance writes audit rows), the order stock postings
  # and lot quality changes take them in, so they cannot deadlock. Both writes take it first.
  defp hold_stock(prefix) do
    Letflow.Ledger.hold_exclusive!(prefix, "stock")
    :ok
  end

  # -- the inputs -------------------------------------------------------------------------------

  defp consume_lines(prefix, order, lines) when is_list(lines) and lines != [] do
    if length(lines) > @max_lines do
      {:error, :lines_invalid}
    else
      items =
        prefix
        |> Recipes.rows(@line, "version_id", order.version)
        |> MapSet.new(fn {_, fv} -> fv["item_id"] end)

      lines
      |> Enum.reduce_while({:ok, []}, fn line, {:ok, acc} ->
        case consume_line(prefix, items, line) do
          {:ok, built} -> {:cont, {:ok, [built | acc]}}
          error -> {:halt, error}
        end
      end)
      |> case do
        {:ok, built} -> {:ok, Enum.reverse(built)}
        error -> error
      end
    end
  end

  defp consume_lines(_prefix, _order, _lines), do: {:error, :lines_invalid}

  defp consume_line(prefix, items, %{} = line) do
    with {:ok, lot} <- lot(prefix, line["lot_id"]),
         {:ok, place} <- place(prefix, line["location_id"]),
         {:ok, place} <- held_by(prefix, place, line["responsible_id"]),
         item = lot["item_id"],
         :ok <-
           if(MapSet.member?(items, item), do: :ok, else: {:error, :item_not_in_recipe}),
         {:ok, uom} <- unit(prefix, item, line["uom_id"]),
         {:ok, qty} <- Recipes.decimal(line["quantity"], :quantity_invalid, :gt) do
      {:ok, %{sku: item, lot: lot["record_id"], uom: uom, qty: qty, place: place}}
    end
  end

  defp consume_line(_prefix, _items, _line), do: {:error, :lines_invalid}

  # An unknown, malformed or foreign id is one answer (INV-5).
  defp lot(prefix, id) do
    with true <- is_binary(id),
         {:ok, uuid} <- Ecto.UUID.cast(id),
         {:ok, %{"entity_type" => "catalog_lot"} = lot} <- CatalogItems.lookup(prefix, uuid) do
      {:ok, lot}
    else
      _ -> {:error, :lot_not_found}
    end
  end

  # The unit of a movement is the item's base unit (no conversion); a named other unit is refused.
  defp unit(prefix, item, given) do
    case CatalogItems.lookup(prefix, item) do
      {:ok, %{"base_uom_id" => base}} when is_binary(base) ->
        cond do
          is_nil(given) -> {:ok, base}
          is_binary(given) and String.downcase(given) == String.downcase(base) -> {:ok, base}
          true -> {:error, :unit_mismatch}
        end

      _ ->
        {:error, :lot_not_found}
    end
  end

  # A location of this tenant plus the org unit it is linked to (the server fixes the org unit: the
  # first active linked unit, the same rule as `Stock.OldAppWrites`).
  defp place(prefix, id) do
    with true <- is_binary(id),
         {:ok, uuid} <- Ecto.UUID.cast(id),
         {:ok, %{"record_id" => location}} <- Locations.lookup(prefix, uuid) do
      case Locations.org_unit_ids_for_location(prefix, location) do
        [unit | _] -> {:ok, %{"org_unit" => unit, "location" => location}}
        [] -> {:error, :location_not_linked}
      end
    else
      _ -> {:error, :location_not_found}
    end
  end

  defp held_by(_prefix, place, nil), do: {:ok, place}

  defp held_by(prefix, place, id) do
    with true <- is_binary(id),
         {:ok, uuid} <- Ecto.UUID.cast(id),
         {:ok, _} <- ReadApi.lookup(prefix, uuid, ["org_employee"]) do
      {:ok, Map.put(place, "responsible", uuid)}
    else
      _ -> {:error, :responsible_not_found}
    end
  end

  defp lot_code(v) when is_binary(v) and byte_size(v) <= @max_lot_code do
    if String.valid?(v) and String.trim(v) != "",
      do: {:ok, String.trim(v)},
      else: {:error, :lot_invalid}
  end

  defp lot_code(_), do: {:error, :lot_invalid}

  defp output_lot(prefix, order, code, actor, key) do
    attrs = %{"item_id" => order.product, "code" => code, "quality_status" => "quarantine"}
    opts = %{actor_id: actor, idempotency_key: start_key(key) <> ":lot"}

    case CatalogItems.create_lot(prefix, attrs, opts) do
      {:ok, lot} -> {:ok, lot}
      {:error, {:record_payload_invalid, _}} -> {:error, :lot_code_taken}
      {:error, :item_inactive} -> {:error, :item_inactive}
      {:error, :item_not_found} -> {:error, :item_inactive}
      {:error, {:field_invalid, _}} -> {:error, :lot_invalid}
      {:error, reason} -> {:error, {:lot, reason}}
    end
  end

  # -- the posting ------------------------------------------------------------------------------

  defp move(prefix, order, event, lines, actor, key, opts) do
    document_id = "mes-" <> Ecto.UUID.generate()
    side = if event == "consume", do: "from", else: "to"

    posting = %{
      "cause" => "batch_" <> event,
      "document_type" => @document_type,
      "document_id" => document_id,
      "related_document_id" => order.batch,
      "correlation_id" => order.id,
      "client_op_id" => Ecto.UUID.generate(),
      "lines" =>
        Enum.map(lines, fn line ->
          %{
            "line_id" => Ecto.UUID.generate(),
            "sku" => line.sku,
            "lot" => line.lot,
            "unit" => line.uom,
            "quantity" => line.qty,
            side => line.place
          }
        end)
    }

    variables = %{
      "batch_record_id" => order.batch,
      "batch_event" => event,
      "document_type" => @document_type,
      "document_id" => document_id,
      "version_no" => 1,
      "org_unit_id" => hd(lines).place["org_unit"],
      "mark" => "posted",
      "posting" => posting
    }

    with {:ok, instance_id} <- start(prefix, variables, actor, key),
         :ok <- complete(prefix, instance_id, actor, opts) do
      {:ok,
       %{
         "work_order_id" => order.id,
         "batch_record_id" => order.batch,
         "document_id" => document_id
       }}
    end
  end

  defp start(prefix, variables, actor, key) do
    attrs = %{
      definition_name: @definition,
      initial_variables: variables,
      actor_id: actor,
      idempotency_key: start_key(key)
    }

    case Engine.create(attrs, prefix: prefix, module_start: true) do
      {:ok, %{instance_id: instance_id}} -> {:ok, instance_id}
      {:error, :definition_not_active} -> {:error, :definition_not_active}
      {:error, reason} -> start_refused(reason)
    end
  end

  defp start_refused(reason) do
    Logger.warning("mes batch movement start refused: #{inspect(tag(reason))}")
    {:error, :start_failed}
  end

  defp complete(prefix, instance_id, actor, opts) do
    task =
      Repo.one(
        from(t in Task, where: t.instance_id == ^instance_id and t.status == :pending, limit: 1),
        prefix: prefix
      )

    attrs = %{
      output_variables: %{},
      actor_id: actor,
      idempotency_key: "mes-movement-post:" <> instance_id
    }

    case task do
      nil ->
        {:error, :start_failed}

      %Task{id: task_id} ->
        case Engine.complete_task(task_id, attrs,
               prefix: prefix,
               credential: Map.get(opts, :credential)
             ) do
          {:ok, _} -> :ok
          {:error, reason} -> {:error, {:completion, reason}}
        end
    end
  end

  defp audit(prefix, actor, action, order, lines) do
    entry = %{
      actor_id: actor,
      action: action,
      resource_type: @batch,
      resource_id: order.batch,
      before_state: nil,
      after_state: %{
        "work_order_id" => order.id,
        "lines" =>
          Enum.map(lines, fn line ->
            %{
              "lot_id" => line.lot,
              "location_id" => line.place["location"],
              "responsible_id" => line.place["responsible"],
              "quantity" => line.qty
            }
          end)
      }
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :audit_failed}
    end
  rescue
    _ -> {:error, :audit_failed}
  end

  # -- lazy activation of the pack process ------------------------------------------------------

  defp ensure_active(prefix) do
    case Definitions.get_active_by_name(@definition, prefix: prefix) do
      {:ok, row} -> if stamped?(row), do: :ok, else: {:error, :definition_not_active}
      {:error, :not_found} -> activate_draft(prefix)
      _ -> {:error, :definition_not_active}
    end
  end

  defp activate_draft(prefix) do
    rows =
      Repo.all(
        from(d in ProcessDefinition,
          where: d.name == ^@definition,
          order_by: [desc: d.created_at, desc: d.id]
        ),
        prefix: prefix
      )

    with [%{status: :draft} = draft | _] <- rows,
         true <- Enum.all?(rows, &stamped?/1),
         true <- OwnerStamp.graph_hash(draft.graph) == draft.owner_body_hash,
         {:ok, authority} <- ProcessActivator.system_authority(prefix),
         {:ok, _} <- Definitions.activate(draft.id, prefix: prefix, activator: authority) do
      :ok
    else
      refused ->
        # A concurrent first movement may have activated it.
        case Definitions.get_active_by_name(@definition, prefix: prefix) do
          {:ok, _} ->
            :ok

          _ ->
            Logger.warning("mes batch definition not activated: #{inspect(tag(refused))}")
            {:error, :definition_not_active}
        end
    end
  end

  defp stamped?(row), do: match?({:ok, %{module_id: "mes_core"}}, OwnerStamp.from_row(row))

  defp tag({:error, reason}), do: tag(reason)
  defp tag(reason) when is_tuple(reason) and tuple_size(reason) > 0, do: elem(reason, 0)
  defp tag(reason) when is_atom(reason), do: reason
  defp tag(_), do: :not_activatable
end
