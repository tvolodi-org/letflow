defmodule Letflow.Modules.Hr.TimeOrders do
  @moduledoc """
  T-4591 (HR slice H6, the entity half of build task H6-3; design `docs/bp/hr/h6-timesheet.md` 4.2,
  `docs/bp/hr/entities.md` 1.5): the three order kinds about working time: `weekend_work` (work on a
  day off or holiday, series К), `overtime` (series К) and `business_trip` (series П).

  This slice is plain documents: the module checks the `body` of a draft (`check/4`, called by
  `Letflow.Modules.Hr.Orders` when a draft is created or changed) with checks that need no other
  record. An approval of these kinds posts nothing (the time rows, their reversal and the
  closed-month refusal are T-4447).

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
