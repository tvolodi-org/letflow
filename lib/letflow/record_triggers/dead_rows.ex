defmodule Letflow.RecordTriggers.DeadRows do
  @moduledoc """
  REQ-638 slice T-5 part B (GH #3561, decision 0067 D2/D7/D8): the tenant's view of its dead
  `record_trigger_outbox` rows -- `list/2`, `count/1` and `requeue/3`. The tenant is the schema
  `prefix` on every call (INV-1); no function takes a tenant identifier.

  **Requeue** is one transaction: the dead row is locked, set back to `pending` with a fresh retry
  budget (`attempt` 0, due now, lease cleared) and its original script pin, the newest DLQ entry of
  the row moves to `retrying` through `Letflow.Dlq.retry/2`, and one audit entry records the actor,
  the row and the previous `last_code`. It dispatches nothing: the worker picks the row up on a
  later tick, so a version revoked meanwhile still ends dead with `script_revoked`. A DLQ entry the
  operator already closed (`resolved` or `discarded`) is left as it is. `last_code` stays on the row
  until the next terminal write. The `record_trigger_dead` alert is re-armed after the commit, only
  when no dead row is left.
  """

  import Ecto.Query

  alias Letflow.Api.Pagination
  alias Letflow.Audit
  alias Letflow.Dlq
  alias Letflow.Dlq.Entry, as: DlqEntry
  alias Letflow.Obs.Alerts
  alias Letflow.RecordTriggers.OutboxRow
  alias Letflow.Repo

  @cursor_prefix "RTO:"

  @type item :: %{row: OutboxRow.t(), dlq_entry_id: Ecto.UUID.t() | nil}

  @doc "The number of dead rows of the tenant."
  @spec count(String.t()) :: non_neg_integer()
  def count(prefix) when is_binary(prefix),
    do: Repo.aggregate(dead(), :count, :id, prefix: prefix)

  @doc """
  The dead rows, newest first (`occurred_at`, then id), one page at a time. Each item carries the id
  of the newest DLQ entry of its row, or nil.
  """
  @spec list(String.t(), %{cursor: String.t() | nil, page_size: pos_integer()}) ::
          {:ok, %{items: [item()], next_cursor: String.t() | nil}} | {:error, :invalid_cursor}
  def list(prefix, %{cursor: cursor, page_size: page_size}) when is_binary(prefix) do
    with {:ok, seek} <- decode_cursor(cursor) do
      rows =
        dead()
        |> after_seek(seek)
        |> order_by([r], desc: r.occurred_at, desc: r.id)
        |> limit(^(page_size + 1))
        |> Repo.all(prefix: prefix)

      {page, next_cursor} = split_page(rows, page_size)
      entry_ids = dlq_entry_ids(Enum.map(page, & &1.id), prefix)

      {:ok,
       %{
         items: Enum.map(page, &%{row: &1, dlq_entry_id: Map.get(entry_ids, &1.id)}),
         next_cursor: next_cursor
       }}
    end
  end

  @doc """
  Sets the dead row `id` back to `pending`. `:not_found` for an id that is not a uuid or not a row
  of this tenant, `:not_dead` for a row in any other state; both change nothing.
  """
  @spec requeue(String.t(), term(), %{user_id: Ecto.UUID.t(), trace_id: String.t() | nil}) ::
          {:ok, OutboxRow.t()} | {:error, :not_found | :not_dead | :transaction_failed}
  def requeue(prefix, id, actor) when is_binary(prefix) do
    case Ecto.UUID.cast(id) do
      {:ok, id} -> run_requeue(prefix, id, actor)
      :error -> {:error, :not_found}
    end
  end

  defp run_requeue(prefix, id, actor) do
    case Repo.transaction(fn -> requeue_in_transaction(prefix, id, actor) end) do
      {:ok, row} ->
        rearm_alert(prefix)
        {:ok, row}

      {:error, reason} when reason in [:not_found, :not_dead] ->
        {:error, reason}

      {:error, _reason} ->
        {:error, :transaction_failed}
    end
  rescue
    # INV-8: a database failure rolls everything back; no error text leaves this module.
    _ -> {:error, :transaction_failed}
  end

  defp requeue_in_transaction(prefix, id, actor) do
    locked =
      dead()
      |> where([r], r.id == ^id)
      |> lock("FOR UPDATE")
      |> Repo.one(prefix: prefix)

    case locked do
      nil -> Repo.rollback(missing_reason(prefix, id))
      %OutboxRow{} = before -> reset!(prefix, before, actor)
    end
  end

  defp missing_reason(prefix, id) do
    if Repo.exists?(where(OutboxRow, [r], r.id == ^id), prefix: prefix),
      do: :not_dead,
      else: :not_found
  end

  defp reset!(prefix, before, actor) do
    {1, [row]} =
      from(r in OutboxRow, where: r.id == ^before.id and r.status == :dead, select: r)
      |> Repo.update_all(
        [
          set: [
            status: :pending,
            attempt: 0,
            next_attempt_at: DateTime.utc_now() |> DateTime.truncate(:microsecond),
            claimed_at: nil,
            lease_expires_at: nil
          ]
        ],
        prefix: prefix
      )

    retry_entry!(prefix, row.id)
    audit!(prefix, before, actor)
    row
  end

  defp retry_entry!(prefix, row_id) do
    entry =
      [row_id]
      |> entries_of()
      |> limit(1)
      |> lock("FOR UPDATE")
      |> Repo.one(prefix: prefix)

    case entry do
      %DlqEntry{status: status, id: entry_id} when status in [:pending, :retrying] ->
        case Dlq.retry(entry_id, prefix: prefix) do
          {:ok, _entry} -> :ok
          _failed -> Repo.rollback(:dlq_failed)
        end

      _none_or_closed ->
        :ok
    end
  end

  defp audit!(prefix, before, actor) do
    attrs = %{
      actor_id: actor.user_id,
      action: "record_trigger.requeue",
      resource_type: "record_trigger_outbox",
      resource_id: before.id,
      before_state: %{"status" => "dead", "last_code" => before.last_code},
      after_state: %{"status" => "pending", "outbox_id" => before.id},
      trace_id: actor.trace_id
    }

    case Audit.insert_entry(Repo, attrs, prefix) do
      {:ok, _entry} -> :ok
      _failed -> Repo.rollback(:audit_failed)
    end
  end

  # After the commit: a failure here must not turn a done requeue into an error.
  defp rearm_alert(prefix) do
    if count(prefix) == 0, do: Alerts.clear_record_trigger_dead(prefix), else: :ok
  rescue
    _ -> :ok
  end

  defp dead, do: where(OutboxRow, [r], r.status == :dead)

  # Newest first; entries of one second are told apart by retry_count (an older entry of a
  # requeued row was retried, the newer one was not).
  defp entries_of(row_ids) do
    from(e in DlqEntry,
      where: e.entry_type == "record_trigger" and e.reference_id in ^row_ids,
      order_by: [desc: e.created_at, asc: e.retry_count, desc: e.id]
    )
  end

  defp dlq_entry_ids([], _prefix), do: %{}

  defp dlq_entry_ids(row_ids, prefix) do
    row_ids
    |> entries_of()
    |> select([e], {e.reference_id, e.id})
    |> Repo.all(prefix: prefix)
    |> Enum.reduce(%{}, fn {row_id, entry_id}, acc -> Map.put_new(acc, row_id, entry_id) end)
  end

  # ── cursor ─────────────────────────────────────────────────────────────────

  defp after_seek(query, nil), do: query

  defp after_seek(query, {occurred_at, id}),
    do: where(query, [r], {r.occurred_at, r.id} < {^occurred_at, type(^id, :binary_id)})

  defp decode_cursor(nil), do: {:ok, nil}

  defp decode_cursor(raw) do
    with {:ok, %Pagination.Cursor{inner: inner}} <-
           Pagination.decode_cursor(raw, @cursor_prefix, byte_size(@cursor_prefix)),
         {:ok, [id, occurred_at]} <-
           Pagination.decode_seek_parts(inner, @cursor_prefix, [:skip, :uuid, :datetime_us]) do
      {:ok, {occurred_at, id}}
    else
      _invalid -> {:error, :invalid_cursor}
    end
  end

  defp split_page(rows, page_size) when length(rows) > page_size do
    page = Enum.take(rows, page_size)
    %OutboxRow{id: id, occurred_at: occurred_at} = List.last(page)

    cursor =
      @cursor_prefix
      |> Pagination.build_raw_cursor_timestamp_key(
        System.system_time(:microsecond),
        id,
        DateTime.to_unix(occurred_at, :microsecond)
      )
      |> Pagination.encode_cursor()

    {page, cursor}
  end

  defp split_page(rows, _page_size), do: {rows, nil}
end
