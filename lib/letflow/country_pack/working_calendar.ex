defmodule Letflow.CountryPack.WorkingCalendar do
  @moduledoc """
  The working calendar of a country: holidays and transfers (BP-PLATFORM-34), the first table of
  the country data pack (BP-PLATFORM-36).

  The rows are platform data, the same for every tenant, so INV-1 does not apply to them: they
  are read at compile time from `priv/country_pack/<COUNTRY>/working_calendar_<YEAR>.json` (the
  way `Letflow.Currencies.Catalog` reads its file). A new country or year is a new file, not new
  code. Each row is `%{date, kind, name}` with `kind` one of:

    * `public_holiday` - a day off by law (also when it falls on a weekend);
    * `day_off_moved` - a weekday that is a day off because a holiday was transferred to it;
    * `worked_instead` - a weekend day that is a working day in exchange for a moved day off;
    * `short_day` - a working day shortened before a holiday (still a working day).

  A day is a working day when it is Monday to Friday (the 5-day week) unless a row makes it a
  day off, or it is a weekend day with a `worked_instead` row. Tenant extra days and the 6-day
  week are tenant customization and are not part of this module yet.
  """

  @kind_atoms %{
    "public_holiday" => :public_holiday,
    "day_off_moved" => :day_off_moved,
    "worked_instead" => :worked_instead,
    "short_day" => :short_day
  }
  @kinds Map.keys(@kind_atoms)

  @dir Path.expand("../../../priv/country_pack", __DIR__)
  @files Path.wildcard(Path.join(@dir, "*/working_calendar_*.json"))
  for f <- @files, do: @external_resource(f)

  @rows @files
        |> Enum.flat_map(fn f ->
          doc = f |> File.read!() |> Jason.decode!()
          country = Map.fetch!(doc, "country")
          year = Map.fetch!(doc, "year")

          for e <- Map.fetch!(doc, "days") do
            date = Date.from_iso8601!(Map.fetch!(e, "date"))
            kind = Map.fetch!(e, "kind")

            if kind not in @kinds, do: raise("working calendar: unknown kind #{inspect(kind)}")

            if date.year != year,
              do: raise("working calendar: #{e["date"]} is outside the year #{year}")

            %{
              country: country,
              date: date,
              kind: Map.fetch!(@kind_atoms, kind),
              name: Map.fetch!(e, "name")
            }
          end
        end)
        |> Enum.sort_by(& &1.country)

  dups = Enum.frequencies_by(@rows, &{&1.country, &1.date, &1.kind})

  if Enum.any?(dups, fn {_k, n} -> n > 1 end),
    do: raise("working calendar: a duplicate date and kind for one country")

  @type kind :: :public_holiday | :day_off_moved | :worked_instead | :short_day
  @type row :: %{country: String.t(), date: Date.t(), kind: kind(), name: String.t()}

  @doc "The row kinds, as atoms."
  @spec kinds() :: [kind()]
  def kinds, do: Map.values(@kind_atoms)

  @doc "Countries that have a calendar."
  @spec countries() :: [String.t()]
  def countries, do: @rows |> Enum.map(& &1.country) |> Enum.uniq()

  @doc "Rows of one country and year, ordered by date."
  @spec rows(String.t(), integer()) :: [row()]
  def rows(country, year),
    do: @rows |> Enum.filter(&(&1.country == country and &1.date.year == year)) |> sort_rows()

  @doc "True when the country has rows for the year."
  @spec covers?(String.t(), integer()) :: boolean()
  def covers?(country, year), do: rows(country, year) != []

  @doc "True when `date` is a working day of `country` (5-day week plus the table)."
  @spec working_day?(String.t(), Date.t()) :: boolean()
  def working_day?(country, %Date{} = date) do
    kinds = for r <- @rows, r.country == country, r.date == date, do: r.kind

    cond do
      :worked_instead in kinds -> true
      :public_holiday in kinds or :day_off_moved in kinds -> false
      true -> Date.day_of_week(date) <= 5
    end
  end

  @doc "Number of working days from `from` to `to`, both included."
  @spec working_days_between(String.t(), Date.t(), Date.t()) :: non_neg_integer()
  def working_days_between(country, %Date{} = from, %Date{} = to) do
    if Date.compare(from, to) == :gt do
      0
    else
      from |> Date.range(to) |> Enum.count(&working_day?(country, &1))
    end
  end

  @doc "Number of working days in a month."
  @spec working_days_in_month(String.t(), integer(), 1..12) :: non_neg_integer()
  def working_days_in_month(country, year, month) do
    first = Date.new!(year, month, 1)
    working_days_between(country, first, Date.end_of_month(first))
  end

  @doc "The first working day strictly after `date`."
  @spec next_working_day(String.t(), Date.t()) :: Date.t()
  def next_working_day(country, %Date{} = date) do
    next = Date.add(date, 1)
    if working_day?(country, next), do: next, else: next_working_day(country, next)
  end

  @doc "`date` moved forward by `n >= 0` working days (`n = 0` returns `date` itself)."
  @spec add_working_days(String.t(), Date.t(), non_neg_integer()) :: Date.t()
  def add_working_days(_country, %Date{} = date, 0), do: date

  def add_working_days(country, %Date{} = date, n) when is_integer(n) and n > 0,
    do: add_working_days(country, next_working_day(country, date), n - 1)

  @doc """
  Leave days of the span `from`..`to` (both included) for `country` (T-4456, H5-1).

  `setting` is the tenant setting `leave.public_holidays`: `"counted"` keeps every calendar day;
  `"excluded"` (also `nil`, the default) takes off the days that carry a `public_holiday` row, a
  weekend holiday too. Moved days off, weekends, short days and worked-instead days always count
  (the BA decision D2 of the H5 design, UNVERIFIED against the Labour Code).

  Answers `{:ok, %{days, excluded: [%{date, name}], setting}}` (the excluded days in the order of
  the calendar), or `{:error, :calendar_missing}` when holidays are to be excluded and some year
  of the span has no rows for the country (the count would silently include holidays), or
  `{:error, :bad_span}` when `to` is before `from`.
  """
  @spec leave_days(String.t(), Date.t(), Date.t(), String.t() | nil) ::
          {:ok,
           %{
             days: pos_integer(),
             excluded: [%{date: Date.t(), name: String.t()}],
             setting: String.t()
           }}
          | {:error, :bad_span | :calendar_missing}
  def leave_days(country, %Date{} = from, %Date{} = to, setting \\ "excluded") do
    setting = setting || "excluded"
    total = Date.diff(to, from) + 1

    cond do
      total < 1 ->
        {:error, :bad_span}

      setting == "counted" ->
        {:ok, %{days: total, excluded: [], setting: "counted"}}

      not Enum.all?(from.year..to.year, &covers?(country, &1)) ->
        {:error, :calendar_missing}

      true ->
        excluded =
          for r <- @rows,
              r.country == country,
              r.kind == :public_holiday,
              Date.compare(r.date, from) != :lt,
              Date.compare(r.date, to) != :gt,
              do: %{date: r.date, name: r.name}

        {:ok,
         %{
           days: total - length(excluded),
           excluded: Enum.sort_by(excluded, & &1.date, Date),
           setting: "excluded"
         }}
    end
  end

  @doc """
  The rows in the order of the calendar: the country, then the date compared with
  `Date.compare/2`, then the kind.

  A `Date` is a struct, and the term order of two structs is the order of their fields (the day
  of the month before the month), NOT the order of the calendar: in the term order the 21st of
  March comes before the 8th of March, and the 1st of January 2026 before the 31st of December
  2025. The rows of the pack and the rows a caller brings are sorted with this one function, so
  the order of the calendar is one rule and not two.

  The rows of the pack are grouped by the country when the module is compiled (a module
  attribute cannot call a function of its own module); the dates are ordered by the reads that
  return them (`rows/2`).
  """
  @spec sort_rows([row()]) :: [row()]
  def sort_rows(rows) when is_list(rows) do
    Enum.sort_by(rows, &{&1.country, &1.date, &1.kind}, fn {country1, date1, kind1},
                                                           {country2, date2, kind2} ->
      cond do
        country1 != country2 -> country1 < country2
        date1 != date2 -> Date.compare(date1, date2) == :lt
        true -> kind1 <= kind2
      end
    end)
  end
end
