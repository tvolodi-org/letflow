defmodule Letflow.Modules.Hr.Dismissal do
  @moduledoc """
  T-4451 (HR slice H4, build task H4-1; design `docs/bp/hr/h4-dismissal.md` sections 1 and 2): the
  dismissal types, the refusal rules R1 to R6 and the body of the `dismissal` order kind.

  A type is a row of `@types` (a later type is a new row, D10): `agreement` rests on the employee's
  application, which may be marked not needed with a typed reason; `probation_failed` rests on the
  employer's notice, which is never skipped. The basis documents are
  `Letflow.Modules.Hr.DismissalDocuments`.

  The order body the officer sends is `type`, `last_working_day`, the basis (`application_id` or
  `application_not_needed_reason`, or `notice_id`) and the typed `compensation_days` and
  `compensation_amount`. H5-5 closes D1: an absent `compensation_days` is PROPOSED from the leave
  balance at the ORDER DATE (the whole days of it, the floor; the officer may change the number),
  and the approval writes the `compensation` movement of that many days (D1: the movement closes
  the balance). The days are at most the days one movement of the register holds
  (`Letflow.Modules.Hr.LeaveMovements.max_days/0`).

  `expand/3` checks the rules and copies position,
  unit and contract from the open assignment of the employee (empty for a card entered without a
  hiring). The R4 check counts live, not cancelled dismissal ORDERS; the caller holds the card
  lock so two drafts cannot both pass.

  The effects of the approval and their reversal by the cancelling order are
  `Letflow.Modules.Hr.DismissalEffects`.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Entities.Record.Latest
  alias Letflow.Modules.Hr.LeaveMovements
  alias Letflow.Modules.ReadApi
  alias Letflow.NumberSequences
  alias Letflow.Repo

  @types %{
    "agreement" => %{basis: "application", ref: "application_id", skippable: true},
    "probation_failed" => %{basis: "notice", ref: "notice_id", skippable: false}
  }
  @skip_key "application_not_needed_reason"
  @typed ~w(type last_working_day compensation_days compensation_amount)
  @copied ~w(position_id unit_id contract_id contract_date contract_number)
  @card "hr_employee_card"
  @text_max 500

  @doc "The dismissal types, sorted."
  @spec types() :: [String.t()]
  def types, do: @types |> Map.keys() |> Enum.sort()

  @doc "The body of a stored order without the copied fields (the start of an edit)."
  @spec typed_body(map()) :: map()
  def typed_body(body), do: Map.drop(body, @copied)

  @doc """
  Checks the body of a dismissal draft of the order `self_id` (`nil` for a new one) and fills the
  copied fields. Refusals: `{:field_invalid, key}` (R6 included), `:not_working` (R1),
  `:no_probation`, `:already_passed`, `:probation_over` (R2), `:date_before_assignment` (R3),
  `:dismissal_open` (R4), `:basis_missing` (R5).
  """
  @spec expand(String.t(), map(), String.t() | nil) :: {:ok, map()} | {:error, term()}
  def expand(prefix, %{"body" => %{} = body, "employees" => [emp]} = fv, self_id) do
    with {:ok, type} <- type_row(body["type"]),
         :ok <- check_keys(body, type),
         {:ok, last_day} <- last_day(body["last_working_day"]),
         :ok <- check_compensation(body),
         {:ok, card} <- working_card(prefix, emp),
         :ok <- check_probation(body["type"], card, last_day),
         assignment = assignment(prefix, emp),
         :ok <- check_start(assignment, last_day),
         :ok <- check_no_open(prefix, emp, self_id),
         :ok <- check_basis(prefix, type, body, emp) do
      body = propose_days(prefix, emp, body, fv["order_date"])
      {:ok, %{fv | "body" => Map.merge(body, copied(prefix, assignment, emp, last_day))}}
    end
  end

  def expand(_prefix, _fv, _self_id), do: {:error, {:field_invalid, "body"}}

  @doc "The live card `id` when it is `working` (R1): `:not_working` or `:employees_invalid`."
  @spec working_card(String.t(), term()) :: {:ok, map()} | {:error, atom()}
  def working_card(prefix, id) do
    case ReadApi.lookup(prefix, id, [@card]) do
      {:ok, %{"status" => "working"} = card} -> {:ok, card}
      {:ok, _} -> {:error, :not_working}
      _ -> {:error, :employees_invalid}
    end
  end

  @doc """
  R2 for the type `probation_failed`: the card has a probation, it is not marked passed and (when
  `last_day` is known) it has not ended before that day.
  """
  @spec check_probation(String.t(), map(), Date.t() | nil) :: :ok | {:error, atom()}
  def check_probation("probation_failed", card, last_day) do
    cond do
      is_nil(card["probation_end_date"]) ->
        {:error, :no_probation}

      not is_nil(card["probation_passed_date"]) ->
        {:error, :already_passed}

      is_nil(last_day) ->
        :ok

      true ->
        probation_covers(card["probation_end_date"], last_day)
    end
  end

  def check_probation(_type, _card, _last_day), do: :ok

  defp probation_covers(value, last_day) do
    case stored_date(value) do
      {:ok, ends} ->
        if Date.compare(ends, last_day) == :lt, do: {:error, :probation_over}, else: :ok

      :error ->
        {:error, {:field_invalid, "probation_end_date"}}
    end
  end

  defp stored_date(value) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, day} -> {:ok, day}
      _ -> :error
    end
  end

  defp stored_date(_), do: :error

  @doc "R4: no live, not cancelled dismissal order (other than `self_id`) names the employee."
  @spec check_no_open(String.t(), String.t(), String.t() | nil) :: :ok | {:error, :dismissal_open}
  def check_no_open(prefix, emp, self_id) do
    as_employee = [emp]

    q =
      from(r in Latest,
        where:
          r.entity_type == "hr_order" and not r.deleted and
            fragment("?->>'kind' = 'dismissal'", r.field_values) and
            fragment("?->>'state' <> 'cancelled'", r.field_values) and
            fragment("?->'employees' @> ?::jsonb", r.field_values, ^as_employee),
        select: r.record_id
      )

    case Repo.all(q, prefix: prefix) -- [self_id] do
      [] -> :ok
      _ -> {:error, :dismissal_open}
    end
  end

  @doc "The open assignment row of the employee (the latest start), or `nil`."
  @spec assignment(String.t(), String.t()) :: map() | nil
  def assignment(prefix, emp) do
    q =
      from(r in Latest,
        where:
          r.entity_type == "hr_assignment" and not r.deleted and
            fragment("?->>'employee_id' = ?", r.field_values, ^emp) and
            fragment("?->>'to_date' is null", r.field_values),
        order_by: [desc: fragment("?->>'from_date'", r.field_values)],
        limit: 1,
        select: r.field_values
      )

    Repo.one(q, prefix: prefix)
  end

  defp type_row(type) do
    case is_binary(type) && Map.fetch(@types, type) do
      {:ok, row} -> {:ok, row}
      _ -> {:error, {:field_invalid, "type"}}
    end
  end

  defp check_keys(body, %{ref: ref, skippable: skippable}) do
    allowed = @typed ++ [ref] ++ if(skippable, do: [@skip_key], else: [])

    case Map.keys(body) -- allowed do
      [] -> :ok
      _ -> {:error, {:field_invalid, "body"}}
    end
  end

  defp last_day(value) when is_binary(value) and byte_size(value) <= 10 do
    case Date.from_iso8601(value) do
      {:ok, day} -> {:ok, day}
      _ -> {:error, {:field_invalid, "last_working_day"}}
    end
  end

  defp last_day(_), do: {:error, {:field_invalid, "last_working_day"}}

  # R6: whole days of zero or more; an amount of zero or more in tenge with at most two decimals
  # (a digit-bounded text, so no huge number reaches a parser). Both may be left empty. The days
  # are at most the days one movement of the leave register holds (H5-5): an order that could not
  # be stored would be approved into a 500, so the draft refuses it with the plain field refusal.
  defp check_compensation(body) do
    days = body["compensation_days"]
    amount = body["compensation_amount"]

    cond do
      not (is_nil(days) or (is_integer(days) and days >= 0 and days <= LeaveMovements.max_days())) ->
        {:error, {:field_invalid, "compensation_days"}}

      not (is_nil(amount) or amount?(amount)) ->
        {:error, {:field_invalid, "compensation_amount"}}

      true ->
        :ok
    end
  end

  # H5-5 (closes D1): a body that leaves `compensation_days` out gets the whole unused days of
  # the balance at the ORDER DATE (the day the order is issued: the movement of the approval
  # closes the balance of that day). The officer changes it by sending the key (0 included).
  defp propose_days(prefix, emp, body, date) do
    with false <- Map.has_key?(body, "compensation_days"),
         {:ok, day} <- order_date(date),
         days when is_integer(days) <- LeaveMovements.proposed_days(prefix, emp, day) do
      Map.put(body, "compensation_days", days)
    else
      _ -> body
    end
  end

  defp order_date(value) when is_binary(value) and byte_size(value) <= 10 do
    case Date.from_iso8601(value) do
      {:ok, day} -> {:ok, day}
      _ -> :error
    end
  end

  defp order_date(_value), do: :error

  defp amount?(a),
    do: is_binary(a) and byte_size(a) <= 18 and a =~ ~r/\A(0|[1-9]\d{0,14})(\.\d{1,2})?\z/

  @doc false
  # R3. Public so the refusal of an unreadable stored date is testable on its own.
  def check_start(%{"from_date" => from}, last_day) do
    case stored_date(from) do
      {:ok, start} ->
        if Date.compare(last_day, start) == :lt, do: {:error, :date_before_assignment}, else: :ok

      :error ->
        {:error, {:field_invalid, "from_date"}}
    end
  end

  def check_start(nil, _last_day), do: :ok

  # R5: the basis is an APPROVED document of the type's kind for this employee, or (application
  # only) a typed reason why it is not needed; never both.
  defp check_basis(prefix, %{ref: ref, basis: basis}, body, emp) do
    case {body[ref], body[@skip_key]} do
      {id, nil} when is_binary(id) ->
        case ReadApi.lookup(prefix, id, ["hr_dismissal_document"]) do
          {:ok, %{"kind" => ^basis, "employee_id" => ^emp, "state" => "approved"}} -> :ok
          _ -> {:error, :basis_missing}
        end

      {nil, reason} when is_binary(reason) and byte_size(reason) <= @text_max ->
        if String.trim(reason) == "", do: {:error, :basis_missing}, else: :ok

      _ ->
        {:error, :basis_missing}
    end
  end

  # Position and unit of the open assignment; the contract of the hiring order that opened it. An
  # assignment that names no order (the contract was written from the employee card) takes the
  # contract from the employee's register row in force at the last working day.
  defp copied(_prefix, nil, _emp, _day), do: %{}

  defp copied(prefix, assignment, emp, day) do
    contract_fields(prefix, assignment["opening_order_id"], emp, day)
    |> Map.merge(Map.take(assignment, ["position_id", "unit_id"]))
    |> Map.reject(fn {_key, value} -> is_nil(value) end)
  end

  defp contract_fields(prefix, order_id, _emp, _day) when is_binary(order_id) do
    with {:ok, %{"body" => %{"contract_id" => cid}}} <-
           ReadApi.lookup(prefix, order_id, ["hr_order"]),
         {:ok, contract} <- ReadApi.lookup(prefix, cid, ["hr_contract"]) do
      %{
        "contract_id" => cid,
        "contract_date" => contract["contract_date"],
        "contract_number" => contract_number(prefix, cid)
      }
    else
      _ -> %{}
    end
  end

  defp contract_fields(prefix, _no_order, emp, day) do
    case register_in_force(prefix, emp, day) do
      nil ->
        %{}

      row ->
        %{
          "contract_id" => row.field_values["contract_id"],
          "contract_date" => row.field_values["contract_date"],
          "contract_number" => register_number(prefix, row.record_id)
        }
    end
  end

  # The register row of the employee in force at `day`: state valid, start_date <= day, end_date
  # empty or >= day. When several match, the one that started last wins, then the lower record id
  # (a stable order, so the same input always gives the same contract).
  defp register_in_force(prefix, emp, day) when is_binary(emp) do
    from(r in Latest,
      where:
        r.entity_type == "hr_contract_register" and not r.deleted and
          fragment("?->>'employee_id' = ?", r.field_values, ^emp)
    )
    |> Repo.all(prefix: prefix)
    |> Enum.filter(&in_force?(&1.field_values, day))
    |> Enum.sort_by(&{start_key(&1.field_values), &1.record_id}, fn {sa, ia}, {sb, ib} ->
      if sa == sb, do: ia <= ib, else: sa > sb
    end)
    |> List.first()
  end

  defp register_in_force(_prefix, _emp, _day), do: nil

  defp in_force?(fv, day) do
    with "valid" <- fv["state"],
         {:ok, start} <- stored_date(fv["start_date"]) do
      Date.compare(start, day) != :gt and ended_after?(fv["end_date"], day)
    else
      _ -> false
    end
  end

  defp ended_after?(value, _day) when value in [nil, ""], do: true

  defp ended_after?(value, day) do
    case stored_date(value) do
      {:ok, last} -> Date.compare(last, day) != :lt
      :error -> false
    end
  end

  defp start_key(fv), do: fv["start_date"]

  defp register_number(prefix, row_id) do
    NumberSequences.number_for("hr_contract_register", row_id, prefix)
  end

  defp contract_number(prefix, contract_id) do
    q =
      from(r in Latest,
        where:
          r.entity_type == "hr_contract_register" and not r.deleted and
            fragment("?->>'contract_id' = ?", r.field_values, ^contract_id),
        limit: 1,
        select: r.record_id
      )

    case Repo.one(q, prefix: prefix) do
      nil -> nil
      row_id -> NumberSequences.number_for("hr_contract_register", row_id, prefix)
    end
  end
end
