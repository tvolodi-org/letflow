defmodule Letflow.Modules.MesCore.Handlers do
  @moduledoc """
  REQ-928 (MES M4a, decision 0087 D1a): the one posting handler of `mes_core`,
  `post_batch_event`. It records that a batch record consumed or produced material, as one leg of
  the `mes_core` batch event register (`Letflow.Modules.MesCore.LedgerPolicy`); it holds no stock
  quantity and writes no entity record. Its line is the "own posting line" that decision 0082 (c)
  needs next to the `stock` batch line on the same node.

  Arguments: `batch_record_id`, `event` (`"consume"` or `"produce"`), `document_type` and
  `document_id`. The last two name the document of the posting: the ledger refuses two postings
  of one node whose document type or id differ, so a node that also carries a `stock` line names
  the same document in both lines. The tenant is the context's prefix, never an argument (INV-1,
  INV-10). All four values must be what the instance was STARTED with (start variables
  `batch_record_id`, `batch_event`, `document_type`, `document_id`), so a completer cannot
  redirect the event to another batch, and the batch record must exist in this tenant (INV-5:
  unknown and foreign answer the same `invalid_arguments`). The authority check (the completing
  principal needs `MesBatchPost`, and the stock post permission for the stock line) is the core's,
  at run time. A dry build skips the reads.
  """

  alias Letflow.Entities.HandlerWrites

  @causes %{"consume" => "consumed", "produce" => "produced"}

  @spec post_batch_event(Ecto.Multi.t(), Letflow.Entities.HandlerContext.t(), map()) ::
          {:ok, Ecto.Multi.t()} | {:error, :invalid_arguments | :not_permitted}
  def post_batch_event(
        multi,
        ctx,
        %{
          "batch_record_id" => batch_id,
          "event" => event,
          "document_type" => document_type,
          "document_id" => document_id
        }
      )
      when is_binary(batch_id) and is_binary(event) and is_binary(document_type) and
             is_binary(document_id) do
    start_values = %{
      "batch_record_id" => batch_id,
      "batch_event" => event,
      "document_type" => document_type,
      "document_id" => document_id
    }

    with {:ok, cause} <- Map.fetch(@causes, event),
         :ok <- check_start(ctx, start_values),
         :ok <- check_batch(ctx, batch_id) do
      command = %{
        ledger_id: "mes_core:batch",
        cause: cause,
        batch_record_id: batch_id,
        document_type: document_type,
        document_id: document_id,
        # one event per instance: a replay of the same instance posts nothing twice
        client_op_id: "mes:" <> ctx.instance_id
      }

      case HandlerWrites.post(multi, ctx, command) do
        {:ok, multi} -> {:ok, multi}
        {:error, _contract_error} -> {:error, :not_permitted}
      end
    else
      :error -> {:error, :invalid_arguments}
      {:error, _reason} = error -> error
    end
  end

  def post_batch_event(_multi, _ctx, _args), do: {:error, :invalid_arguments}

  defp check_start(ctx, values) do
    case HandlerWrites.read_instance_start(ctx) do
      {:ok, start} ->
        if Enum.all?(values, fn {key, value} -> Map.get(start, key) == value end),
          do: :ok,
          else: {:error, :invalid_arguments}

      {:error, :dry_build} ->
        :ok

      {:error, :invalid_write_command} ->
        {:error, :not_permitted}

      {:error, _not_found} ->
        {:error, :invalid_arguments}
    end
  end

  defp check_batch(ctx, batch_id) do
    case HandlerWrites.read(ctx, "mes_batch_record", batch_id) do
      {:ok, _record} -> :ok
      {:error, :dry_build} -> :ok
      {:error, :not_found} -> {:error, :invalid_arguments}
      {:error, _other} -> {:error, :not_permitted}
    end
  end
end
