defmodule Letflow.Modules.Procurement.RequestList do
  @moduledoc """
  The collection read behind `GET /purchase-requests` (D-251, requisition list with segregation of
  duties). A pure read: no write, no audit row.

  Data path (INV-1): every query runs with the caller's tenant `:prefix`; nothing takes a tenant
  from the request. A row is a purchase-request document with its newest non-discarded version, so the
  `status` agrees with `Decisions.status/2` (`draft`, `submitted`, `approved`, `rejected`,
  `returned`, `cancelled`), computed in SQL so the filter and the paging see it.

  Visibility is filtered in the query, before paging: unless `all?` is true (the caller holds
  `ProcurementRequestDecide`) only requests whose newest version names the caller as requester are
  selected.

  Paging: newest first by `(updated_at, document_id)`; `updated_at` is the insert time of the newest
  version. The cursor is an opaque base64url token of that pair. The page size defaults to 25 and is
  capped at 100. A bad cursor, a bad limit or an unknown status is `{:error, :invalid_params}`.
  """

  import Ecto.Query

  alias Letflow.Documents.Document
  alias Letflow.Documents.DocumentVersion
  alias Letflow.Modules.Procurement.Decision
  alias Letflow.Repo

  @type_key "purchase_request"
  @statuses ~w(draft submitted approved rejected returned cancelled)
  @default_limit 25
  @max_limit 100
  @max_cursor_bytes 128

  # Mirrors `Decisions.state_of/2`: a draft or cancelled version wins, then the newest decision.
  defmacrop status_sql(version_status, decision) do
    quote do
      fragment(
        "CASE WHEN ?::text = 'draft' THEN 'draft' WHEN ?::text = 'cancelled' THEN 'cancelled' WHEN ?::text = 'approve' THEN 'approved' WHEN ?::text = 'reject' THEN 'rejected' WHEN ?::text = 'return' THEN 'returned' ELSE 'submitted' END",
        unquote(version_status),
        unquote(version_status),
        unquote(decision),
        unquote(decision),
        unquote(decision)
      )
    end
  end

  @doc "The accepted status filter values."

  def statuses, do: @statuses

  @doc "The page size cap."
  def max_limit, do: @max_limit

  @spec list(String.t(), String.t(), boolean(), map()) ::
          {:ok, %{items: [map()], next_cursor: String.t() | nil}} | {:error, :invalid_params}
  def list(prefix, actor, all?, params)
      when is_binary(prefix) and is_binary(actor) and is_map(params) do
    with {:ok, limit} <- limit(Map.get(params, "limit")),
         {:ok, status} <- status(Map.get(params, "status")),
         {:ok, cursor} <- cursor(Map.get(params, "cursor")) do
      rows =
        actor
        |> query(all?, status, cursor, limit + 1)
        |> Repo.all(prefix: prefix)

      {page, rest} = Enum.split(rows, limit)

      next =
        case {rest, List.last(page)} do
          {[_ | _], %{updated_at: at, document_id: id}} -> encode_cursor(at, id)
          _other -> nil
        end

      {:ok, %{items: page, next_cursor: next}}
    end
  end

  def list(_prefix, _actor, _all?, _params), do: {:error, :invalid_params}

  defp query(actor, all?, status, cursor, take) do
    latest =
      from(v2 in DocumentVersion,
        where: v2.status != :discarded,
        group_by: v2.document_id,
        select: %{document_id: v2.document_id, version_no: max(v2.version_no)}
      )

    decision =
      from(d in Decision,
        where:
          d.document_id == parent_as(:ver).document_id and
            d.version_no == parent_as(:ver).version_no,
        order_by: [desc: d.decided_at, desc: d.inserted_at, desc: d.id],
        limit: 1,
        select: %{decision: d.decision}
      )

    from(d in Document,
      as: :doc,
      join: l in subquery(latest),
      on: l.document_id == d.id,
      join: v in DocumentVersion,
      as: :ver,
      on: v.document_id == d.id and v.version_no == l.version_no,
      left_lateral_join: dec in subquery(decision),
      as: :dec,
      on: true,
      where: d.type_key == ^@type_key,
      order_by: [desc: v.inserted_at, desc: d.id],
      limit: ^take,
      select: %{
        document_id: d.id,
        number: d.number,
        period: d.period,
        status: status_sql(v.status, dec.decision),
        requester: fragment("?->>'requester'", v.content),
        version_no: v.version_no,
        line_count: fragment("coalesce(jsonb_array_length(?->'lines'), 0)", v.content),
        updated_at: v.inserted_at
      }
    )
    |> visible(actor, all?)
    |> by_status(status)
    |> after_cursor(cursor)
  end

  defp visible(query, _actor, true), do: query

  defp visible(query, actor, false),
    do: where(query, [ver: v], fragment("?->>'requester' = ?", v.content, ^actor))

  defp by_status(query, nil), do: query

  defp by_status(query, status),
    do: where(query, [ver: v, dec: dec], status_sql(v.status, dec.decision) == ^status)

  defp after_cursor(query, nil), do: query

  defp after_cursor(query, {at, id}) do
    where(
      query,
      [doc: d, ver: v],
      v.inserted_at < ^at or (v.inserted_at == ^at and d.id < ^id)
    )
  end

  defp limit(nil), do: {:ok, @default_limit}

  defp limit(value) when is_binary(value) do
    case Integer.parse(value) do
      {n, ""} when n >= 1 and n <= @max_limit -> {:ok, n}
      _other -> {:error, :invalid_params}
    end
  end

  defp limit(_value), do: {:error, :invalid_params}

  defp status(nil), do: {:ok, nil}
  defp status(value) when value in @statuses, do: {:ok, value}
  defp status(_value), do: {:error, :invalid_params}

  defp cursor(nil), do: {:ok, nil}

  defp cursor(value) when is_binary(value) and byte_size(value) <= @max_cursor_bytes do
    with {:ok, raw} <- Base.url_decode64(value, padding: false),
         [at, id] <- String.split(raw, "|"),
         {:ok, at, 0} <- DateTime.from_iso8601(at),
         {:ok, id} <- Ecto.UUID.cast(id) do
      {:ok, {at, id}}
    else
      _error -> {:error, :invalid_params}
    end
  end

  defp cursor(_value), do: {:error, :invalid_params}

  defp encode_cursor(at, id),
    do: Base.url_encode64(DateTime.to_iso8601(at) <> "|" <> id, padding: false)
end
