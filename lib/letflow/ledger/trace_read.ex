defmodule Letflow.Ledger.TraceRead do
  @moduledoc """
  MES M7 (REQ-932): the read of the legs of the entries that stand, for the lot trace of
  `Letflow.Modules.MesCore.Trace`. It lives here because only `lib/letflow/ledger*` may name a ledger
  table (REQ-620 criterion 12, the T-SEC-3 tripwire). Read only: a SELECT built with Ecto composition,
  typed binds, the prefix and the ledger id of the `Letflow.Ledger.Authorized` value, no lock, no
  write. A scoped value filters on its scope column inside the statement; a scoped value without a
  scope column sees nothing. An entry with a later reversal and a reversal entry are left out.
  `cols` maps `:sku`, `:lot` and `:location` to the key columns of the registration; `filters` take
  `lot:`, `batch:` and `cause:`.
  """

  import Ecto.Query

  alias Letflow.Repo

  @doc "The standing legs, oldest first, narrowed by `lot:`, `batch:` and `cause:`."
  # The legs of the entries that stand, oldest first. `lot:` and `batch:` narrow the read; `cause:` too.
  def legs(%{} = a, cols, filters) do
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
