defmodule Letflow.Modules.Hr.Registers do
  @moduledoc """
  T-4441 (HR slice H3, build task B10; design `docs/bp/hr/h3-hiring.md` 4 and 7; BP-HR-34): the two
  registers of the hiring -- the contract register (`hr_contract_register`) and the assignment
  register (`hr_assignment`).

  Both are plain tables of the HR module, not ledgers (D-225), read by the report screens. This
  module only READS them; it never writes a row. By the design a row is written by the approve event
  of its document. Today only the assignment register has a writer (the approval of a hiring order,
  `Letflow.Modules.Hr.Hiring`); the contract register is written by the approval of a contract
  (`Letflow.Modules.Hr.Hiring.approve_contract/3`, T-4836).

  A row of the contract register carries the number of the contract (the number of its register row,
  allocated at the approval, padded the way the series pads), the date of the contract, the employee,
  the kind of the contract, the dates of the work and the state (`valid` or `ended`; `ended` is
  written by H4). A row of the assignment register carries the employee, the unit, the position, the
  dates of the assignment (`to_date` empty while the employee works) and the orders that opened and
  closed it.

  The names are joined here: a register row holds ids, the report shows the names of the card, of the
  unit and of the position. The register never shows an IIN or a document number (the personal data
  of the card stays on the card; the order register reads the same way, design 6 of
  `docs/bp/hr/h2-order-engine.md`).

  The filter is a period: `from` and `to` (ISO dates). A contract register row is in the period when
  the date of its contract is in it; an assignment register row is in the period when the period of
  the assignment overlaps it (an open assignment is in every period that begins after it began).
  `from` alone is a period that begins at that day, `to` alone a period that ends at that day.

  Refusals: `{:error, {:field_invalid, key}}` for a filter that is not a date. Nothing is written
  here, so a refusal writes nothing.

  No masking, encryption, reveal action or read log (D-277, postponed by the owner).
  """

  import Ecto.Query, only: [from: 2, where: 3]

  alias Letflow.Entities.Record.Latest
  alias Letflow.Modules.ReadApi
  alias Letflow.NumberSequences
  alias Letflow.Repo

  @contract_register "hr_contract_register"
  @assignment "hr_assignment"
  @card "hr_employee_card"
  @unit "org_unit"
  @position "org_position"
  @list_cap 500

  @doc """
  The rows of the contract register, the newest contract first, at most #{@list_cap} (`truncated`
  says when more exist). Every row carries the number of the contract, the date, the employee, the
  kind, the dates of the work and the state.
  """
  @spec contracts(String.t(), map()) ::
          {:ok, %{items: [map()], truncated: boolean()}} | {:error, term()}
  def contracts(prefix, filters) when is_binary(prefix) and is_map(filters) do
    with {:ok, from_date} <- date_filter(filters, "from"),
         {:ok, to_date} <- date_filter(filters, "to") do
      rows =
        from(r in Latest, where: r.entity_type == ^@contract_register and not r.deleted)
        |> in_period(from_date, to_date)
        |> Ecto.Query.order_by([r],
          desc: fragment("?->>'contract_date'", r.field_values),
          asc: r.record_id
        )
        |> Ecto.Query.limit(^(@list_cap + 1))
        |> Repo.all(prefix: prefix)

      items =
        rows
        |> Enum.take(@list_cap)
        |> Enum.map(&contract_row(prefix, &1))

      {:ok, %{items: items, truncated: length(rows) > @list_cap}}
    end
  end

  def contracts(_prefix, _filters), do: {:error, {:field_invalid, "filters"}}

  @doc """
  The rows of the assignment register, the newest assignment first, at most #{@list_cap} (`truncated`
  says when more exist). Every row carries the employee, the unit, the position, the dates and the
  orders that opened and closed it.
  """
  @spec assignments(String.t(), map()) ::
          {:ok, %{items: [map()], truncated: boolean()}} | {:error, term()}
  def assignments(prefix, filters) when is_binary(prefix) and is_map(filters) do
    with {:ok, from_date} <- date_filter(filters, "from"),
         {:ok, to_date} <- date_filter(filters, "to") do
      rows =
        from(r in Latest, where: r.entity_type == ^@assignment and not r.deleted)
        |> overlaps_period(from_date, to_date)
        |> Ecto.Query.order_by([r],
          desc: fragment("?->>'from_date'", r.field_values),
          asc: r.record_id
        )
        |> Ecto.Query.limit(^(@list_cap + 1))
        |> Repo.all(prefix: prefix)

      items =
        rows
        |> Enum.take(@list_cap)
        |> Enum.map(&assignment_row(prefix, &1))

      {:ok, %{items: items, truncated: length(rows) > @list_cap}}
    end
  end

  def assignments(_prefix, _filters), do: {:error, {:field_invalid, "filters"}}

  # --- the rows -------------------------------------------------------------------------------

  defp contract_row(prefix, row) do
    values = row.field_values

    %{
      "record_id" => row.record_id,
      "number" => contract_number(prefix, row.record_id),
      "contract_date" => values["contract_date"],
      "employee_id" => values["employee_id"],
      "employee" => person(prefix, values["employee_id"]),
      "kind" => values["kind"],
      "start_date" => values["start_date"],
      "end_date" => values["end_date"],
      "state" => values["state"],
      "position_id" => values["position_id"],
      "unit_id" => values["unit_id"],
      "salary" => values["salary"],
      "probation_months" => values["probation_months"],
      "probation_from" => values["probation_from"],
      "probation_to" => values["probation_to"],
      "probation_reason" => values["probation_reason"],
      "work_place" => values["work_place"],
      "conclusion_place" => values["conclusion_place"],
      "source" => values["source"]
    }
  end

  defp assignment_row(prefix, row) do
    values = row.field_values

    %{
      "record_id" => row.record_id,
      "employee_id" => values["employee_id"],
      "employee" => person(prefix, values["employee_id"]),
      "unit_id" => values["unit_id"],
      "unit" => name_of(prefix, values["unit_id"], @unit),
      "position_id" => values["position_id"],
      "position" => name_of(prefix, values["position_id"], @position),
      "from_date" => values["from_date"],
      "to_date" => values["to_date"],
      "opening_order_id" => values["opening_order_id"],
      "closing_order_id" => values["closing_order_id"]
    }
  end

  # The number of a contract: the number of its register row, padded the way the series pads it (the
  # same number the printed contract carries). A row without a number shows an empty cell: nothing is
  # invented.
  @doc "The padded number of the contract register row `row_id`, or an empty string."
  @spec contract_number(String.t(), String.t()) :: String.t()
  def contract_number(prefix, row_id) do
    with {:ok, definition} <- NumberSequences.fetch_binding(@contract_register, prefix),
         n when is_integer(n) <- NumberSequences.number_value(@contract_register, row_id, prefix) do
      String.pad_leading(Integer.to_string(n), definition.padding || 0, "0")
    else
      _ -> ""
    end
  end

  # The name of the employee of a row: the three name fields of the card.
  defp person(prefix, id) when is_binary(id) do
    case ReadApi.lookup(prefix, id, [@card]) do
      {:ok, card} ->
        [card["surname"], card["name"], card["patronymic"]]
        |> Enum.filter(fn v -> is_binary(v) and v != "" end)
        |> Enum.join(" ")

      _ ->
        ""
    end
  end

  defp person(_prefix, _id), do: ""

  # The name of a unit or of a position of the org structure.
  defp name_of(prefix, id, type) when is_binary(id) do
    case ReadApi.lookup(prefix, id, [type]) do
      {:ok, row} -> row["name"] || ""
      _ -> ""
    end
  end

  defp name_of(_prefix, _id, _type), do: ""

  # --- the filters ----------------------------------------------------------------------------

  # A contract register row is in the period when the date of its contract is in it.
  defp in_period(query, nil, nil), do: query

  defp in_period(query, from_date, to_date) do
    cond do
      from_date != nil and to_date != nil ->
        query
        |> where([r], fragment("?->>'contract_date' >= ?", r.field_values, ^from_date))
        |> where([r], fragment("?->>'contract_date' <= ?", r.field_values, ^to_date))

      from_date != nil ->
        where(query, [r], fragment("?->>'contract_date' >= ?", r.field_values, ^from_date))

      true ->
        where(query, [r], fragment("?->>'contract_date' <= ?", r.field_values, ^to_date))
    end
  end

  # An assignment register row is in the period when the period of the assignment overlaps it: the
  # assignment began before the period ended and (it is open or) it ends after the period began.
  defp overlaps_period(query, nil, nil), do: query

  defp overlaps_period(query, from_date, to_date) do
    begins = from_date || "0000-01-01"
    ends = to_date || "9999-12-31"

    query
    |> where([r], fragment("?->>'from_date' <= ?", r.field_values, ^ends))
    |> where(
      [r],
      fragment("?->>'from_date' >= ?", r.field_values, ^begins) or
        is_nil(fragment("?->>'to_date'", r.field_values)) or
        fragment("?->>'to_date' >= ?", r.field_values, ^begins)
    )
  end

  defp date_filter(filters, key) do
    case Map.get(filters, key) do
      nil ->
        {:ok, nil}

      "" ->
        {:ok, nil}

      value when is_binary(value) ->
        case Date.from_iso8601(value) do
          {:ok, date} -> {:ok, Date.to_iso8601(date)}
          _ -> {:error, {:field_invalid, key}}
        end

      _ ->
        {:error, {:field_invalid, key}}
    end
  end
end
