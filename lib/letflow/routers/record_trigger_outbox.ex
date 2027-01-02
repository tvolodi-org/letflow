defmodule Letflow.Routers.RecordTriggerOutbox do
  @moduledoc """
  REQ-638 slice T-5 part B (GH #3561, decision 0067 D2/D7/D8): the tenant's dead record-trigger
  rows, mounted at `/record-trigger-outbox` by `Letflow.Plugs.ApiPipeline` over
  `Letflow.RecordTriggers.DeadRows`.

  | Route | Policy key | Permission |
  |---|---|---|
  | `GET /` (dead rows, newest first, `{items, next_cursor}`) | `:RecordTriggerOutboxList` | `:ScriptsPublish` |
  | `GET /count` | `:RecordTriggerOutboxCount` | `:ScriptsPublish` |
  | `POST /:id/requeue` | `:RecordTriggerOutboxRequeue` | `:ScriptsPublish` |

  ## Feature flag

  The same test as `Letflow.Routers.RecordTriggerBindings`: while
  `Letflow.RecordTriggers.enabled?/0` is false every caller gets the pipeline's own not-found,
  before any permission is looked at.

  The tenant comes only from `conn.assigns.scoped_opts` (INV-1); the path, query and body carry no
  tenant and the body is not read. An unknown id, an id that is not a uuid and another tenant's id
  answer the same 404 (INV-5, INV-10); a row that is not dead answers 409 `not_dead`. Rows are
  built by the allowlist `row_map/1` (INV-2): no script hash, no chain, no actor, no record value.
  """

  use Letflow.Api.AuthorizedRouter

  alias Letflow.Api.Pagination
  alias Letflow.Api.Response
  alias Letflow.RecordTriggers
  alias Letflow.RecordTriggers.DeadRows

  def call(conn, opts) do
    if RecordTriggers.enabled?(), do: super(conn, opts), else: Response.not_found(conn)
  end

  authz_get "/", :RecordTriggerOutboxList do
    handle_list(fetch_query_params(conn))
  end

  authz_get "/count", :RecordTriggerOutboxCount do
    Response.ok(conn, %{"count" => DeadRows.count(prefix(conn))})
  end

  authz_post "/:id/requeue", :RecordTriggerOutboxRequeue do
    handle_requeue(conn)
  end

  authz_unmatched(:ordinary)

  defp handle_list(conn) do
    with {:ok, raw_page_size} <- page_size_param(conn.query_params["page_size"]),
         {:ok, page_size} <- Pagination.validate_page_size(raw_page_size),
         {:ok, cursor} <- cursor_param(conn.query_params["cursor"]),
         {:ok, page} <- DeadRows.list(prefix(conn), %{cursor: cursor, page_size: page_size}) do
      Response.ok(conn, %{
        "items" => Enum.map(page.items, &row_map/1),
        "next_cursor" => page.next_cursor
      })
    else
      {:error, :invalid_page_size} -> Response.bad_request(conn, "invalid page_size")
      {:error, :page_size_too_large} -> Response.bad_request(conn, "page_size out of range")
      {:error, :invalid_cursor} -> Response.bad_request(conn, "invalid cursor")
    end
  end

  # A list or map value (`page_size[]=1`) is a refusal, not a crash (INV-8).
  defp page_size_param(raw) when is_nil(raw) or is_binary(raw),
    do: Pagination.parse_page_size_param(raw)

  defp page_size_param(_raw), do: {:error, :invalid_page_size}

  defp cursor_param(raw) when raw in [nil, ""], do: {:ok, nil}
  defp cursor_param(raw) when is_binary(raw), do: {:ok, raw}
  defp cursor_param(_raw), do: {:error, :invalid_cursor}

  defp handle_requeue(conn) do
    context = conn.assigns.auth_context
    actor = %{user_id: context.user_id, trace_id: conn.assigns[:trace_id]}

    case DeadRows.requeue(prefix(conn), conn.params["id"], actor) do
      {:ok, row} ->
        Response.ok(conn, %{
          "id" => row.id,
          "status" => Atom.to_string(row.status),
          "attempt" => row.attempt
        })

      {:error, :not_found} ->
        Response.not_found(conn)

      {:error, :not_dead} ->
        Response.conflict(conn, "not_dead")

      {:error, :transaction_failed} ->
        Response.internal_error(conn)
    end
  end

  # ── allowlist builder (INV-2) ──────────────────────────────────────────────

  defp row_map(%{row: row, dlq_entry_id: dlq_entry_id}) do
    %{
      "id" => row.id,
      "entity_type" => row.entity_type,
      "record_id" => row.record_id,
      "event" => Atom.to_string(row.event),
      "source_seq" => row.source_seq,
      "script_key" => row.script_key,
      "script_version" => row.script_version,
      "attempt" => row.attempt,
      "last_code" => row.last_code,
      "occurred_at" => row.occurred_at,
      "claimed_at" => row.claimed_at,
      "done_at" => row.done_at,
      "depth" => row.depth,
      "dlq_entry_id" => dlq_entry_id
    }
  end

  defp prefix(conn), do: Keyword.fetch!(conn.assigns.scoped_opts, :prefix)
end
