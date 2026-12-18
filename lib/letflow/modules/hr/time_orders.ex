defmodule Letflow.Modules.Hr.TimeOrders do
  @moduledoc """
  T-4591 (HR slice H6, the entity half of build task H6-3; design `docs/bp/hr/h6-timesheet.md` 4.2,
  `docs/bp/hr/entities.md` 1.5): the three order kinds about working time: `weekend_work` (work on a
  day off or holiday, series К), `overtime` (series К) and `business_trip` (series П).

  This slice is plain documents: the module checks the `body` of a draft (`check/3`, called by
  `Letflow.Modules.Hr.Orders` when a draft is created or changed) with checks that need no other
  record.

  T-4697 (build task H6-3, workflow half; design 4.2): `post/2` is the approval effect, run in the
  approve transaction of `Letflow.Modules.Hr.Orders`: it writes the `hr_time_record` rows through
  `Timesheets.record_order_days/3` (`weekend_work`: one `holiday_work` row per date and employee;
  `overtime`: one `overtime` row; `business_trip`: one `business_trip` row per calendar day, both
  ends included). `reverse/2` removes the rows of the order when its cancelling order is approved.
  A day in a closed month refuses both with `:timesheet_month_closed` (decision D5), so nothing is
  approved, numbered or cancelled; the officer reopens the month first.

  Body shapes (string keys; employees are the order's `employees`; any other key is refused):

    * `weekend_work`: `dates` (1 to 31 distinct `%{"date", "hours"}`, each a day off or holiday of
      the tenant country's calendar), optional `consent` (boolean), optional `pay_note`
    * `overtime`: `date`, `hours`, optional `pay_multiplier`. The employee's consent is the order's
      `basis` (entities.md 1.5)
    * `business_trip`: `destination` (required), optional `purpose`, `from`, `to`, optional
      `daily_rate` and `expense_lines` (typed text: payroll is out)

  Refusals are atoms: `:dates_required`, `:date_is_working_day`, `:hours_invalid`,
  `:consent_required` (from `Orders`, a blank overtime basis), `:period_invalid`,
  `:destination_required`; any other malformed shape is `{:field_invalid, "body"}`. Texts are
  byte-bounded and hours are a digit-bounded text with at most two decimals, so no parser ever
  sees a huge value. No masking or reveal (D-277).
  """

  alias Letflow.CountryPack.WorkingCalendar
  alias Letflow.Modules.Hr.Timesheets

  @kinds ~w(weekend_work overtime business_trip)
  @text_max 500
  @short_max 50
  @dates_max 31
  @trip_days_max 366

  @doc "The three kinds this module handles."
  @spec kinds() :: [String.t()]
  def kinds, do: @kinds

  @doc "Whether `kind` is one of the three time kinds."
  @spec handles?(term()) :: boolean()
  def handles?(kind), do: kind in @kinds

  @doc "Checks the body of a draft of `kind`. `:ok` or `{:error, reason}`."
  @spec check(String.t(), String.t(), term()) :: :ok | {:error, term()}
  def check(prefix, "weekend_work", %{} = body) do
    with :ok <- closed(body, ~w(dates consent pay_note)),
         {:ok, dates} <- weekend_dates(Map.get(body, "dates")),
         :ok <- consent_flag(Map.get(body, "consent")),
         :ok <- optional_text(body["pay_note"], @text_max) do
      each_day_off(Timesheets.country(prefix), dates)
    end
  end

  def check(_prefix, "overtime", %{} = body) do
    with :ok <- closed(body, ~w(date hours pay_multiplier)),
         {:ok, _date} <- iso_date(body["date"]),
         {:ok, _hours} <- hours(body["hours"]) do
      optional_text(body["pay_multiplier"], @short_max)
    end
  end

  def check(_prefix, "business_trip", %{} = body) do
    with :ok <- closed(body, ~w(destination purpose from to daily_rate expense_lines)),
         :ok <- destination(body["destination"]),
         :ok <- optional_text(body["purpose"], @text_max),
         :ok <- optional_text(body["daily_rate"], @short_max),
         :ok <- optional_text(body["expense_lines"], @text_max),
         {:ok, from} <- iso_date(body["from"]),
         {:ok, to} <- iso_date(body["to"]) do
      period(from, to)
    end
  end

  def check(_prefix, _kind, _body), do: invalid()

  @doc "The number of calendar days of a trip body, both ends included, or `nil` when unreadable."
  @spec trip_calendar_days(term()) :: pos_integer() | nil
  def trip_calendar_days(%{"from" => f, "to" => t}) do
    with {:ok, from} <- iso_date(f), {:ok, to} <- iso_date(t), :ok <- period(from, to) do
      Date.diff(to, from) + 1
    else
      _ -> nil
    end
  end

  def trip_calendar_days(_), do: nil

  @doc """
  The effect of an approved order of a time kind: the time rows of its days. `:ok`, or
  `{:error, :timesheet_month_closed}` (nothing is written, the approval rolls back).
  """
  @spec post(map(), map()) :: :ok | {:error, term()}
  def post(%{"record_id" => id, "employees" => emps, "kind" => kind, "body" => body}, %{prefix: p})
      when is_list(emps) and is_binary(id) do
    case days(kind, body, emps) do
      {:ok, days} -> with {:ok, _} <- Timesheets.record_order_days(p, id, days), do: :ok
      :error -> {:error, {:field_invalid, "body"}}
    end
  end

  def post(_order, _ctx), do: {:error, {:field_invalid, "body"}}

  @doc "The reversal of `post/2`, run when the cancelling order is approved (closed month refused)."
  @spec reverse(map(), map()) :: :ok | {:error, term()}
  def reverse(%{"record_id" => id}, %{prefix: prefix}) when is_binary(id),
    do: with({:ok, _} <- Timesheets.reverse_order_days(prefix, id), do: :ok)

  def reverse(_order, _ctx), do: {:error, :order_not_cancellable}

  defp days("weekend_work", %{"dates" => items}, emps) when is_list(items) do
    rows =
      for card <- emps,
          %{"date" => d, "hours" => h} <- items,
          {:ok, date} <- [Date.from_iso8601(d)],
          do: %{card_id: card, date: date, kind: "holiday_work", hours: h}

    {:ok, rows}
  end

  defp days("overtime", %{"date" => d, "hours" => h}, [card]) do
    with {:ok, date} <- iso_date(d),
         do: {:ok, [%{card_id: card, date: date, kind: "overtime", hours: h}]}
  end

  defp days("business_trip", %{"from" => f, "to" => t}, [card]) do
    with {:ok, from} <- iso_date(f), {:ok, to} <- iso_date(t), :ok <- period(from, to) do
      {:ok,
       for(date <- Date.range(from, to), do: %{card_id: card, date: date, kind: "business_trip"})}
    else
      _ -> :error
    end
  end

  defp days(_kind, _body, _emps), do: :error

  # -- checks -----------------------------------------------------------------------------------

  defp weekend_dates(empty) when empty in [nil, []], do: {:error, :dates_required}

  defp weekend_dates([_ | _] = dates) when length(dates) <= @dates_max do
    dates
    |> Enum.reduce_while({:ok, []}, fn item, {:ok, acc} ->
      case weekend_date(item) do
        {:ok, date} -> {:cont, {:ok, [date | acc]}}
        err -> {:halt, err}
      end
    end)
    |> case do
      {:ok, list} ->
        if length(Enum.uniq(list)) == length(list), do: {:ok, list}, else: invalid()

      err ->
        err
    end
  end

  defp weekend_dates(_), do: invalid()

  defp weekend_date(%{"date" => d, "hours" => h} = item) when map_size(item) == 2 do
    with {:ok, date} <- iso_date(d), {:ok, _} <- hours(h), do: {:ok, date}
  end

  defp weekend_date(_), do: invalid()

  defp each_day_off(country, dates) do
    if Enum.any?(dates, &WorkingCalendar.working_day?(country, &1)),
      do: {:error, :date_is_working_day},
      else: :ok
  end

  defp consent_flag(v) when is_boolean(v) or is_nil(v), do: :ok
  defp consent_flag(_), do: invalid()

  defp closed(body, keys),
    do: if(Enum.all?(Map.keys(body), &(&1 in keys)), do: :ok, else: invalid())

  defp period(from, to) do
    diff = Date.diff(to, from)
    if diff >= 0 and diff < @trip_days_max, do: :ok, else: {:error, :period_invalid}
  end

  defp iso_date(v) when is_binary(v) and byte_size(v) <= 10 do
    case Date.from_iso8601(v) do
      {:ok, d} -> {:ok, d}
      _ -> invalid()
    end
  end

  defp iso_date(_), do: invalid()

  # A text of 1-2 digits and up to two decimals, above 0 and at most 24.
  defp hours(v) when is_binary(v) and byte_size(v) <= 5 do
    with true <- v =~ ~r/\A\d{1,2}(\.\d{1,2})?\z/,
         h = Decimal.new(v),
         true <- Decimal.compare(h, 0) == :gt and Decimal.compare(h, 24) != :gt do
      {:ok, h}
    else
      _ -> {:error, :hours_invalid}
    end
  end

  defp hours(_), do: {:error, :hours_invalid}

  defp destination(v) do
    if is_binary(v) and byte_size(v) <= @text_max and String.trim(v) != "",
      do: :ok,
      else: {:error, :destination_required}
  end

  defp optional_text(nil, _max), do: :ok
  defp optional_text(v, max) when is_binary(v) and byte_size(v) <= max, do: :ok
  defp optional_text(_, _), do: invalid()

  defp invalid, do: {:error, {:field_invalid, "body"}}
end
