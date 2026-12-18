defmodule Letflow.Modules.Hr.SignatureOrders do
  @moduledoc """
  T-4443 (HR slice H7, build task H7-2; design `docs/bp/hr/h7-bonus-director-open-processes.md`
  D2 and D3): the director's read of the HR orders that wait for a signature.

  Called by `Letflow.Modules.Hr.Router` after `:HrOrdersSignRead` passed at the request edge. The
  caller reads three things and changes nothing:

  * `list/1`: the orders of every kind that has a print form (`leave` has one since H5-4, so a
    leave order waits for the signature too) in the states `approved` and `printed`, oldest first
    (the one waiting longest on top). Never a draft, an executed, a closed or a cancelled order.
  * `get/2`: ONE such order with the fields its print carries (kind, number, date, title, basis,
    the body lines with the short names and amounts, the printed signer and the fields of the kind
    of the order) and nothing of the employee card (no birth date, no IIN, no document number, no
    address). An id that is not an order of this tenant, or an order in another state, is
    `{:error, :not_found}` (INV-5).
  * `print/2` and `log_print/4`: the data of the printed form (the same template the Chief HR
    Officer prints, `Letflow.Modules.Hr.OrderPrint`) and the print log line. The director's print
    does NOT move the order to `printed`; that is the Chief HR Officer's action (`controls.md`
    section 3).

  `prefix` comes from the authenticated tenant on the server side only (INV-1). No masking,
  encryption, reveal action or read log of personal data (D-277, postponed); the print log line is
  the audit entry `hr.order_printed_by_signer`, user and order ids only.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit
  alias Letflow.Entities.Record.Latest
  alias Letflow.Modules.Hr.OrderKinds
  alias Letflow.Modules.Hr.OrderPrint
  alias Letflow.Modules.Hr.Orders
  alias Letflow.NumberSequences
  alias Letflow.Repo

  @type_name "hr_order"
  @states ["approved", "printed"]
  @list_cap 500

  @doc """
  The orders waiting for signature, oldest first, at most #{@list_cap} (`truncated` says when more
  exist). Each item: `id`, `kind`, `number`, `order_date`, `employee` (the first short name of the
  order, and "+N more" when it has several lines) and `state`.
  """
  @spec list(String.t()) :: {:ok, %{items: [map()], truncated: boolean()}}
  def list(prefix) when is_binary(prefix) do
    rows =
      from(r in Latest,
        where:
          r.entity_type == ^@type_name and not r.deleted and
            fragment("?->>'state' = ANY(?)", r.field_values, ^@states) and
            fragment("?->>'kind' = ANY(?)", r.field_values, ^OrderKinds.printable_kinds()),
        order_by: [asc: fragment("?->>'order_date'", r.field_values), asc: r.record_id],
        limit: ^(@list_cap + 1)
      )
      |> Repo.all(prefix: prefix)

    items =
      rows
      |> Enum.take(@list_cap)
      |> Enum.map(&row(prefix, Map.put(&1.field_values, "record_id", &1.record_id)))

    {:ok, %{items: items, truncated: length(rows) > @list_cap}}
  end

  @doc """
  The printed fields of one order waiting for signature, or `{:error, :not_found}`.

  The fields are the ones the printed form carries: the common ones of every kind and the ones of
  the kind of the order (the hiring order prints the position, the unit, the start date, the
  salary, the probation and the legal basis, so the director sees them too; the leave order
  prints the type of the leave, the span, the counted days and the typed pay month, so the
  director sees them too since H5-4 gives the leave kind its print form).
  """
  @spec get(String.t(), term(), String.t()) :: {:ok, map()} | {:error, term()}
  def get(prefix, id, lang \\ "ru") when is_binary(prefix) do
    with {:ok, order} <- waiting(prefix, id),
         {:ok, _form, data} <- OrderPrint.data(prefix, order, lang) do
      {:ok,
       data
       |> Map.take(
         ~w(org_name number order_date basis reason employees lines signer signer_position
            place employee position unit start_date salary salary_words probation legal_basis
            acquaintance leave_type date_from date_to days pay_month termination_date
            contract_number contract_date compensation_days compensation_amount
            compensation_amount_words)
       )
       |> Map.merge(%{
         "id" => order["record_id"],
         "kind" => order["kind"],
         "state" => order["state"],
         "title" => order["title"]
       })}
    end
  end

  @doc "The form name, its data and the order of the director's print; the state is not touched."
  @spec print(String.t(), term(), String.t()) ::
          {:ok, String.t(), map(), map()} | {:error, term()}
  def print(prefix, id, lang \\ "ru") when is_binary(prefix) do
    with {:ok, order} <- waiting(prefix, id),
         {:ok, form, data} <- OrderPrint.data(prefix, order, lang) do
      {:ok, form, data, order}
    end
  end

  @doc """
  Writes the print log line of the director's print: who printed which order, when (the audit
  entry's own instant). Ids only; the state of the order is not written.
  """
  @spec log_print(String.t(), map(), String.t(), String.t() | nil) :: :ok | {:error, term()}
  def log_print(prefix, order, actor_id, trace_id) when is_binary(prefix) and is_map(order) do
    attrs = %{
      actor_id: actor_id,
      action: "hr.order_printed_by_signer",
      resource_type: "hr_order",
      resource_id: order["record_id"],
      before_state: %{"state" => order["state"]},
      after_state: %{"state" => order["state"], "kind" => order["kind"], "trace_id" => trace_id},
      trace_id: trace_id
    }

    case Audit.insert_entry(Repo, attrs, prefix) do
      {:ok, _entry} -> :ok
      {:error, reason} -> {:error, {:audit_failed, reason}}
    end
  end

  # The order of this tenant in a waiting state; every other id and state is "not found".
  defp waiting(prefix, id) do
    case Orders.get(prefix, id) do
      {:ok, %{"state" => state, "kind" => kind} = order} when state in @states ->
        if kind in OrderKinds.printable_kinds(), do: {:ok, order}, else: {:error, :not_found}

      _ ->
        {:error, :not_found}
    end
  end

  defp row(prefix, order) do
    %{
      "id" => order["record_id"],
      "kind" => order["kind"],
      "number" => number(prefix, order),
      "order_date" => order["order_date"],
      "employee" => employee(prefix, order),
      "state" => order["state"]
    }
  end

  defp number(prefix, %{"series" => series, "register_row_id" => row_id})
       when is_binary(row_id) do
    case OrderKinds.register_type(series) do
      {:ok, type} -> NumberSequences.number_for(type, row_id, prefix)
      _ -> nil
    end
  end

  defp number(_prefix, _order), do: nil

  defp employee(prefix, order) do
    ids = ids_in_line_order(order)

    case ids do
      [] ->
        ""

      [first | rest] ->
        name = Orders.short_names(prefix, [first])
        if rest == [], do: name, else: "#{name} +#{length(rest)}"
    end
  end

  # The employees of the order in the order of its lines (a bonus), else of `employees`.
  defp ids_in_line_order(%{"body" => %{"lines" => lines}}) when is_list(lines) and lines != [] do
    lines |> Enum.map(&Map.get(&1, "employee_id")) |> Enum.filter(&is_binary/1) |> Enum.uniq()
  end

  defp ids_in_line_order(%{"employees" => ids}) when is_list(ids),
    do: Enum.filter(ids, &is_binary/1)

  defp ids_in_line_order(_order), do: []
end
