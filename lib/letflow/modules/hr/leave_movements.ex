defmodule Letflow.Modules.Hr.LeaveMovements do
  @moduledoc """
  T-4458 (HR slice H5, build task H5-3; design `docs/bp/hr/h5-vacation.md` sections 3 and 8, row
  H5-3): the register of the leave balance.

  One row per movement of the balance of one employee (`hr_leave_movement`): `taken` (the approved
  annual-leave order, the counted days with a minus sign), `returned` (its cancelling order, the
  same days with a plus sign), `compensation` (the dismissal order, H5-5) and `correction` (the
  officer's word, with a reason, either sign). The register is not a ledger (D-225): it only
  grows, a movement is never deleted and a returned leave keeps its `taken` row.

  The one balance function is `balance_at/3`: these movements plus the days earned (on read, D4).

  H5-5: the `compensation` movement is written by the approval of a dismissal order (the days of
  that order with a minus sign, on the day of the order) and written back by the cancelling order
  (the same days with a plus sign). The order proposes the days from the balance at its own date
  (`proposed_days/3`); the officer may change them. The days of a movement are the days one
  movement holds (`max_days/0`): the order and the register share that bound.

  The register starts empty with this version: a leave order approved before it (module version
  below 0.9.0) has no `taken` row and is not counted, because the module has no upgrade hook that
  could write one. The officer records that opening balance with a correction, which is the way
  the design names it (design section 3: the first correction is the opening balance).

  The correction (R7) writes one `correction` row: a reason is required, the days value is
  neither zero nor more than two decimals. The tenant is the `prefix` only (INV-1); no route
  takes a tenant identifier. No masking, encryption, reveal action or read log (D-277).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.CountryPack
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Identity
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.TenantDay
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @type_name "hr_leave_movement"
  @card "hr_employee_card"
  @order "hr_order"
  @reason_max 500
  @reason_bytes_max 2_000
  # The strict decimal of the entity type holds two decimals and three integer digits.
  @max_days 999
  @days_max "#{@max_days}.99"

  @doc """
  The whole days one movement of the register holds: the strict decimal of the entity type takes
  three integer digits (`999.99`). The orders that write a movement refuse a larger number of
  days, so the order and the register share one bound (H5-5).
  """
  @spec max_days() :: pos_integer()
  def max_days, do: @max_days

  @doc """
  The stored balance of a card, its movements and the recalculation (see `recalculated/3`). An id
  that is no card of this tenant is `:not_found`, before the params are read (INV-5, INV-10).
  """
  @spec read(String.t(), term(), map()) :: {:ok, map()} | {:error, term()}
  def read(prefix, card_id, params \\ %{}) when is_binary(prefix) and is_map(params) do
    with {:ok, card} <- card(prefix, card_id), do: recalculated(prefix, card, params)
  end

  @type balance :: %{
          required(:start) => Date.t() | nil,
          required(:earned) => Decimal.t() | nil,
          required(:stored) => Decimal.t(),
          required(:balance) => Decimal.t(),
          optional(atom()) => term()
        }

  @doc """
  The one balance function: earned to `as_of` (D4) plus the sum of the stored movements.
  """
  @spec balance_at(String.t(), term(), Date.t()) :: balance()
  def balance_at(prefix, card_id, %Date{} = as_of) when is_binary(prefix),
    do: compute(prefix, card_id, as_of, prefix |> rows(card_id) |> sum())

  @doc """
  A correction of the balance (R7): one `correction` row with a reason and a signed number of
  days. The days value is neither zero nor more than two decimals. Refusals write nothing:
  `reason_required`, `reason_too_long`, `days_invalid`, `{:field_not_allowed, key}`.
  """
  @spec correct(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def correct(prefix, card_id, attrs, %{actor_id: actor})
      when is_binary(prefix) and is_map(attrs) do
    with :ok <- check_keys(attrs, ~w(days reason)),
         {:ok, card} <- card(prefix, card_id),
         {:ok, reason} <- reason(Map.get(attrs, "reason")),
         {:ok, days} <- days(Map.get(attrs, "days")) do
      fv = %{
        "employee_card_id" => card,
        "date" => Date.to_iso8601(TenantDay.today(prefix)),
        "kind" => "correction",
        "days" => days,
        "source" => "correction",
        "reason" => reason
      }

      with {:ok, row} <- write(prefix, fv, actor, "hr-leave:correction:" <> Ecto.UUID.generate()),
           do: {:ok, view(row)}
    end
  end

  @doc """
  The `taken` movement of an approved annual-leave order: the counted days with a minus sign, on
  the day of the order. A leave without pay and a study leave do not change the balance, so they
  write nothing.
  """
  @spec record_taken(String.t(), map(), map()) :: :ok | {:error, term()}
  def record_taken(prefix, order, %{days: days, actor_id: actor}) when is_binary(prefix) do
    case order do
      %{
        "body" => %{"leave_type" => "annual_leave"},
        "employees" => [emp],
        "order_date" => date,
        "record_id" => id
      } ->
        fv = %{
          "employee_card_id" => emp,
          "date" => date,
          "kind" => "taken",
          "days" => days_string(-days),
          "source" => "order",
          "source_id" => id
        }

        with {:ok, _row} <- write(prefix, fv, actor, "hr-leave:take:" <> id), do: :ok

      _ ->
        :ok
    end
  end

  @doc """
  The `returned` movement of a cancelled leave order: the days of its `taken` movement with a
  plus sign, on the day of the cancelling order. A leave order that never wrote a `taken` row (a
  leave without pay, an order approved before the register) writes nothing: the register only
  grows and the days of that order never left the balance.
  """
  @spec record_returned(String.t(), map(), map()) :: :ok | {:error, term()}
  def record_returned(prefix, order, %{actor_id: actor}) when is_binary(prefix) do
    with %{"record_id" => id, "employees" => [emp]} = order,
         %Latest{} = taken <- taken_of(prefix, id),
         %{"days" => days} = taken.field_values,
         %Latest{} = cancelling <- cancelling_order(prefix, id) do
      fv = %{
        "employee_card_id" => emp,
        "date" => cancelling.field_values["order_date"],
        "kind" => "returned",
        "days" => days_string(Decimal.abs(decimal(days))),
        "source" => "order",
        "source_id" => cancelling.record_id
      }

      with {:ok, _row} <- write(prefix, fv, actor, "hr-leave:return:" <> id), do: :ok
    else
      _ -> :ok
    end
  end

  @doc """
  The `compensation` movement of an approved dismissal order (H5-5): the typed days of the order
  with a minus sign, on the day of the order. An order with no days (or zero) writes nothing.

  The days go through the guard of the register (`days/1`), so a number of days that one movement
  cannot hold is refused with `:days_invalid` and nothing is written (INV-8: never a 500).
  """
  @spec record_compensation(String.t(), map(), map()) :: :ok | {:error, term()}
  def record_compensation(prefix, order, %{actor_id: actor}) when is_binary(prefix) do
    case order do
      %{"body" => %{"compensation_days" => days}, "employees" => [emp], "record_id" => id}
      when is_integer(days) and days > 0 ->
        with {:ok, value} <- days(days_string(-days)) do
          fv = %{
            "employee_card_id" => emp,
            "date" => order["order_date"] || Date.to_iso8601(TenantDay.today(prefix)),
            "kind" => "compensation",
            "days" => value,
            "source" => "order",
            "source_id" => id
          }

          with {:ok, _row} <- write(prefix, fv, actor, "hr-leave:compensation:" <> id), do: :ok
        end

      _ ->
        :ok
    end
  end

  @doc """
  The write-back of a cancelled dismissal order: the days of its `compensation` movement with a
  plus sign (kind `returned`), on the day of the cancelling order. The compensation row stays.
  """
  @spec record_compensation_returned(String.t(), map(), map()) :: :ok | {:error, term()}
  def record_compensation_returned(prefix, order, %{actor_id: actor}) when is_binary(prefix) do
    with %{"record_id" => id, "employees" => [emp]} = order,
         %Latest{} = comp <- movement_of(prefix, "compensation", id),
         %{"days" => days} = comp.field_values,
         %Latest{} = cancelling <- cancelling_order(prefix, id) do
      case days(days_string(Decimal.abs(decimal(days)))) do
        {:ok, value} ->
          fv = %{
            "employee_card_id" => emp,
            "date" => cancelling.field_values["order_date"],
            "kind" => "returned",
            "days" => value,
            "source" => "order",
            "source_id" => cancelling.record_id
          }

          with {:ok, _row} <- write(prefix, fv, actor, "hr-leave:comp-return:" <> id), do: :ok

        {:error, reason} ->
          {:error, reason}
      end
    else
      _ -> :ok
    end
  end

  @doc """
  The unused leave days a dismissal order proposes (H5-5): the whole days of the balance at the
  date the order stands on, or `nil` when it is not above zero or does not fit one movement.

  The number is whole (D1: whole calendar days): the fraction below one day stays in the
  register, and the officer records it with a correction. A balance above the days one movement
  holds is not proposed: the officer types the number, and the order refuses it (R6).
  """
  @spec proposed_days(String.t(), term(), Date.t()) :: pos_integer() | nil
  def proposed_days(prefix, emp, %Date{} = as_of) do
    case balance_at(prefix, emp, as_of).balance
         |> Decimal.round(0, :floor)
         |> Decimal.to_integer() do
      n when n > 0 and n <= @max_days -> n
      _ -> nil
    end
  end

  @doc "The first day of the first assignment of the card (the accrual starts there), or nil."
  @spec assignment_start(String.t(), term()) :: Date.t() | nil
  def assignment_start(prefix, emp) when is_binary(emp) do
    from(r in Latest,
      where:
        r.entity_type == "hr_assignment" and not r.deleted and
          fragment("lower(?->>'employee_id') = ?", r.field_values, ^emp),
      select: min(fragment("?->>'from_date'", r.field_values))
    )
    |> Repo.one(prefix: prefix)
    |> case do
      nil -> nil
      date -> Date.from_iso8601!(date)
    end
  end

  def assignment_start(_prefix, _emp), do: nil

  @doc "The settings of the tenant that owns `prefix` (empty when it cannot be read)."
  @spec settings(String.t()) :: map()
  def settings(prefix) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, %{settings: %{} = settings}} <- Identity.get_tenant(tenant_id) do
      settings
    else
      _ -> %{}
    end
  end

  # --- the accrual -----------------------------------------------------------------------------

  # `balance` is the stored sum of the movements, `recalculated_balance` adds the earned days.
  # `as_of` is an ISO date (default today); `accrual=months` adds the derived line per month.
  defp recalculated(prefix, card, params) do
    with {:ok, as_of} <- as_of(params, prefix),
         {:ok, lines?} <- accrual_lines?(params) do
      rows = rows(prefix, card)
      computed = compute(prefix, card, as_of, sum(rows))

      view = %{
        "employee_card_id" => card,
        "balance" => Decimal.to_string(computed.stored, :normal),
        "movements" => Enum.map(rows, &view/1),
        "as_of" => Date.to_iso8601(as_of),
        "earned" => computed.earned && Decimal.to_string(computed.earned, :normal),
        "recalculated_balance" => Decimal.to_string(computed.balance, :normal)
      }

      {:ok, if(lines?, do: Map.put(view, "accrual", accrual(computed)), else: view)}
    end
  end

  defp compute(prefix, card_id, as_of, stored) do
    case assignment_start(prefix, card_id) do
      nil ->
        %{start: nil, earned: nil, stored: stored, balance: stored}

      start ->
        per_year = days_per_year(prefix)
        months = full_months(start, as_of)
        earned = earned(per_year, months)

        %{
          start: start,
          months: months,
          per_year: per_year,
          earned: earned,
          stored: stored,
          balance: Decimal.add(earned, stored)
        }
    end
  end

  # A month is full on the day of the month of the start, or on the last day of a shorter month.
  defp full_months(start, date) do
    full = (date.year - start.year) * 12 + date.month - start.month
    short? = date.day < start.day and date != Date.end_of_month(date)
    max(if(short?, do: full - 1, else: full), 0)
  end

  defp earned(per_year, months),
    do: per_year |> Decimal.mult(months) |> Decimal.div(12) |> Decimal.round(2)

  # One derived line per full month. A line is the difference of two rounded totals, so the
  # lines add up to `earned` exactly.
  defp accrual(%{start: nil}), do: []

  defp accrual(%{start: start, months: months, per_year: per_year}) do
    for n <- 1..months//1 do
      days = Decimal.sub(earned(per_year, n), earned(per_year, n - 1))

      %{
        "date" => start |> Date.shift(month: n) |> Date.to_iso8601(),
        "days" => Decimal.to_string(days, :normal)
      }
    end
  end

  defp days_per_year(prefix), do: Decimal.new(annual_days(prefix))

  @doc """
  The paid annual leave of the company, in days a year: the setting `leave.days_per_year`, else
  the legal minimum of the country. The labour contract prints it (T-5358).
  """
  @spec annual_days(String.t()) :: non_neg_integer()
  def annual_days(prefix) when is_binary(prefix) do
    settings = settings(prefix)

    case settings["leave.days_per_year"] do
      d when is_integer(d) ->
        d

      _ ->
        case CountryPack.leave_minimum(CountryPack.country_of(settings), "annual") do
          %{days: d} -> d
          _ -> 0
        end
    end
  end

  # The year bound keeps the number of accrual lines bounded.
  defp as_of(%{"as_of" => v}, _prefix) do
    with true <- is_binary(v) and byte_size(v) == 10,
         {:ok, %Date{year: year} = date} when year in 1900..2100 <- Date.from_iso8601(v) do
      {:ok, date}
    else
      _ -> {:error, {:field_invalid, "as_of"}}
    end
  end

  defp as_of(_params, prefix), do: {:ok, TenantDay.today(prefix)}

  defp accrual_lines?(%{"accrual" => "months"}), do: {:ok, true}
  defp accrual_lines?(%{"accrual" => _}), do: {:error, {:field_invalid, "accrual"}}
  defp accrual_lines?(_params), do: {:ok, false}

  # --- the register ----------------------------------------------------------------------------

  defp rows(prefix, card_id) when is_binary(card_id) do
    Repo.all(
      from(r in Latest,
        where:
          r.entity_type == ^@type_name and not r.deleted and
            fragment("?->>'employee_card_id' = ?", r.field_values, ^card_id),
        order_by: [desc: fragment("?->>'date'", r.field_values), asc: r.record_id]
      ),
      prefix: prefix
    )
  end

  defp rows(_prefix, _card_id), do: []

  defp sum(rows) do
    rows
    |> Enum.reduce(Decimal.new(0), fn row, acc ->
      Decimal.add(acc, decimal(row.field_values["days"]))
    end)
    |> Decimal.round(2)
  end

  defp view(row) do
    row.field_values
    |> Map.take(~w(date kind days source source_id reason))
    |> Map.put("id", row.record_id)
  end

  # The `taken` row of a leave order (the register keeps it when the leave is returned).
  defp taken_of(prefix, order_id), do: movement_of(prefix, "taken", order_id)

  defp movement_of(prefix, kind, order_id) do
    Repo.one(
      from(r in Latest,
        where:
          r.entity_type == ^@type_name and not r.deleted and
            fragment("?->>'kind' = ?", r.field_values, ^kind) and
            fragment("?->>'source_id' = ?", r.field_values, ^order_id),
        limit: 1
      ),
      prefix: prefix
    )
  end

  # The cancelling order of a leave order: the one order that cites it (a second one is refused).
  defp cancelling_order(prefix, leave_order_id) do
    Repo.one(
      from(r in Latest,
        where:
          r.entity_type == ^@order and not r.deleted and
            fragment("?->>'cancels_order_id' = ?", r.field_values, ^leave_order_id),
        limit: 1
      ),
      prefix: prefix
    )
  end

  defp card(prefix, id) do
    case ReadApi.lookup(prefix, id, [@card]) do
      {:ok, %{"record_id" => card}} -> {:ok, card}
      _ -> {:error, :not_found}
    end
  end

  # --- the values ------------------------------------------------------------------------------

  # SF-01: the byte bound comes before any per-character work.
  defp reason(v) when is_binary(v) and byte_size(v) <= @reason_bytes_max do
    text = String.trim(v)

    cond do
      text == "" -> {:error, :reason_required}
      String.length(text) > @reason_max -> {:error, :reason_too_long}
      true -> {:ok, text}
    end
  end

  defp reason(v) when is_binary(v), do: {:error, :reason_too_long}
  defp reason(_v), do: {:error, :reason_required}

  # R7: a signed number of days, never zero, at most two decimals and inside the strict decimal
  # of the entity type.
  defp days(v) when is_integer(v), do: days(Integer.to_string(v))
  defp days(v) when is_float(v), do: days(Float.to_string(v))

  defp days(v) when is_binary(v) and byte_size(v) <= 8 do
    # A NaN and the infinities are not days. A NaN has no order and `Decimal.compare/2` raises
    # on it, so the parse is bound to a FINITE coefficient here: a body that carries one is
    # refused with the typed error, never a 500 (INV-8; the same idiom as the decimal cursor,
    # lib/letflow/entities/query/cursor.ex).
    with {%Decimal{coef: coef} = d, ""} when is_integer(coef) <- Decimal.parse(v),
         true <- Decimal.compare(d, 0) != :eq,
         true <- Decimal.scale(d) <= 2,
         true <- Decimal.compare(Decimal.abs(d), Decimal.new(@days_max)) != :gt do
      {:ok, days_string(d)}
    else
      _ -> {:error, :days_invalid}
    end
  end

  defp days(_v), do: {:error, :days_invalid}

  defp days_string(days) when is_integer(days), do: days_string(Decimal.new(days))

  defp days_string(days) when is_float(days), do: days_string(Decimal.from_float(days))

  defp days_string(%Decimal{} = days),
    do: days |> Decimal.round(2) |> Decimal.to_string(:normal)

  defp decimal(v) when is_binary(v) do
    case Decimal.parse(v) do
      {d, ""} -> d
      _ -> Decimal.new(0)
    end
  end

  defp decimal(v) when is_integer(v), do: Decimal.new(v)
  defp decimal(_v), do: Decimal.new(0)

  defp check_keys(map, allowed) do
    case Enum.find(Map.keys(map), &(&1 not in allowed)) do
      nil -> :ok
      key -> {:error, {:field_not_allowed, to_string(key)}}
    end
  end

  # --- the write -------------------------------------------------------------------------------

  defp write(prefix, fv, actor, idem) do
    attrs = %{
      entity_type: @type_name,
      field_values: fv,
      actor_id: actor,
      idempotency_key: idem
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    case Records.create_record(attrs, prefix, ManagedTypes.owner_for!(Hr)) do
      {:ok, %{record: r}} -> {:ok, r}
      {:error, _} = err -> err
    end
  end
end
