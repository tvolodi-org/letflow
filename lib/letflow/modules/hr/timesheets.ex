defmodule Letflow.Modules.Hr.Timesheets do
  @moduledoc """
  T-4412 (HR slice H6, build task H6-1; design `docs/bp/hr/h6-timesheet.md` sections 3.1 to 3.3;
  owner decisions D-276 and D-277): the month sheet READ. Corrections, close, reopen and the routes
  are H6-2.

  `sheet/3` returns the sheet of one month: one row per employee who works in it, one cell per day,
  the totals and the norm. An open month is DERIVED at every read (nothing of the days is stored but
  the `hr_time_record` rows); a closed month returns its frozen sheet. The first read of a month
  creates its `hr_timesheet_month` row as `open` (design 3.1).

  A cell, for one employee and day, the first that applies wins (design 3.2):

    1. a `correction` row of the day (the officer's word; the first one in record order);
    2. the `order` rows of the day: two DIFFERENT absence kinds are a conflict (`"conflict" => true`,
       both kinds listed in `"kinds"`); `overtime` and `holiday_work` rows ADD to the day's kind and
       show as `"extra"`;
    3. the working calendar of the tenant's country: `worked_day` or `shortened_day` on a working
       day, `day_off` on a weekend or a moved day, `public_holiday` on a holiday.

  The rows of the month are the employees whose card status is `working` (D3), ordered by full name.
  UAT assumption, to be confirmed by the process owner: the card carries no hiring or dismissal date
  yet (H3/H4), so a `working` card is employed on every day of the month and a `candidate` or
  `dismissed` card has no row. Codes come from `Letflow.TimeCodes` (the system stores the kind), the
  hours values are rounded by `timesheet.hours_rounding`, the hours of a working day are
  `timesheet.hours_per_day` (`Letflow.Modules.Hr.Settings`).

  The tenant is the `prefix` only (INV-1). Nothing is masked or encrypted (D-277). Own file: the
  entry file is scanned by the H4 purity scan.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.CountryPack
  alias Letflow.CountryPack.WorkingCalendar
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Identity
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.Settings
  alias Letflow.Repo
  alias Letflow.TenantProvisioning
  alias Letflow.TimeCodes

  @card "hr_employee_card"
  @employee "org_employee"
  @record "hr_time_record"
  @month "hr_timesheet_month"
  @extra_kinds ~w(overtime holiday_work)

  @type sheet :: map()

  @doc """
  The sheet of `year`/`month`. `{:error, :invalid_month}` for a month outside 1..12 or a year outside
  2000..2100. `opts` carries the `actor_id` that is stored as the creator of a new month row.
  """
  @spec sheet(String.t(), term(), term(), map()) :: {:ok, sheet()} | {:error, term()}
  def sheet(prefix, year, month, opts \\ %{})

  def sheet(prefix, year, month, opts)
      when is_binary(prefix) and is_integer(year) and year in 2000..2100 and is_integer(month) and
             month in 1..12 do
    with {:ok, row} <- ensure_month(prefix, year, month, Map.get(opts, :actor_id)) do
      fv = row.field_values

      case fv do
        %{"state" => "closed", "frozen_sheet" => %{} = frozen} ->
          {:ok, Map.merge(frozen, %{"state" => "closed", "month_id" => row.record_id})}

        _ ->
          {:ok, derive(prefix, year, month) |> Map.put("month_id", row.record_id)}
      end
    end
  end

  def sheet(_prefix, _year, _month, _opts), do: {:error, :invalid_month}

  @doc "Rounds `hours` (Decimal) to the step of the tenant (`timesheet.hours_rounding`)."
  @spec round_hours(Decimal.t(), Decimal.t()) :: Decimal.t()
  def round_hours(%Decimal{} = hours, %Decimal{} = step) do
    hours |> Decimal.div(step) |> Decimal.round(0, :half_up) |> Decimal.mult(step)
  end

  # -- the month row ----------------------------------------------------------------------------

  defp ensure_month(prefix, year, month, actor) do
    case find_month(prefix, year, month) do
      %Latest{} = row ->
        {:ok, row}

      nil ->
        entry = %{
          entity_type: @month,
          field_values: %{"year" => year, "month" => month, "state" => "open", "history" => []},
          actor_id: actor,
          idempotency_key: "hr-month:#{year}-#{month}"
        }

        # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
        case Records.create_record(entry, prefix, ManagedTypes.owner_for!(Hr)) do
          {:ok, _} -> reread(prefix, year, month)
          # A concurrent first read created it: the unique (year, month) refuses the second.
          {:error, _} -> reread(prefix, year, month)
        end
    end
  end

  defp reread(prefix, year, month) do
    case find_month(prefix, year, month) do
      %Latest{} = row -> {:ok, row}
      nil -> {:error, :month_unavailable}
    end
  end

  defp find_month(prefix, year, month) do
    Repo.one(
      from(r in Latest,
        where:
          r.entity_type == ^@month and not r.deleted and
            fragment("(?->>'year')::int = ?", r.field_values, ^year) and
            fragment("(?->>'month')::int = ?", r.field_values, ^month),
        limit: 1
      ),
      prefix: prefix
    )
  end

  # -- the derivation ---------------------------------------------------------------------------

  defp derive(prefix, year, month) do
    country = country(prefix)
    first = Date.new!(year, month, 1)
    days = Date.range(first, Date.end_of_month(first)) |> Enum.to_list()
    per_day = Settings.hours_per_day(prefix)
    step = Settings.hours_rounding(prefix)
    table = Map.new(TimeCodes.table(prefix), &{&1.kind, &1})
    people = employees(prefix)
    records = records(prefix, Enum.map(people, & &1["card_id"]), first, List.last(days))
    cal = calendar_kinds(country, year)
    ctx = %{cal: cal, country: country, per_day: per_day, step: step, table: table}

    rows =
      for p <- people do
        mine = Map.get(records, p["card_id"], %{})

        cells =
          for d <- days,
              do: cell(Date.to_iso8601(d), d, Map.get(mine, Date.to_iso8601(d), []), ctx)

        p |> Map.put("cells", cells) |> Map.put("totals", totals(cells, table, step))
      end

    used = rows |> Enum.flat_map(& &1["cells"]) |> Enum.flat_map(&used_kinds/1) |> Enum.uniq()

    conflicts =
      for r <- rows,
          c <- r["cells"],
          c["conflict"],
          do: %{"card_id" => r["card_id"], "date" => c["date"]}

    %{
      "year" => year,
      "month" => month,
      "state" => "open",
      "country" => country,
      "norm" => norm(ctx, year, month, days),
      "rows" => rows,
      "legend" => TimeCodes.legend_for(prefix, used) |> Enum.map(&stringify/1),
      "warnings" => %{
        "conflicts" => conflicts,
        "kinds_without_code" => TimeCodes.missing(prefix, used),
        "calendar_missing" => not WorkingCalendar.covers?(country, year)
      }
    }
  end

  defp stringify(m), do: Map.new(m, fn {k, v} -> {Atom.to_string(k), v} end)

  defp cell(iso, date, recs, ctx) do
    {corr, orders} = Enum.split_with(recs, &(&1.source == "correction"))
    {extras, absences} = Enum.split_with(orders, &(&1.kind in @extra_kinds))
    absence_kinds = absences |> Enum.map(& &1.kind) |> Enum.uniq()
    extra = Enum.map(extras, &%{"kind" => &1.kind, "hours" => round_h(&1.hours, ctx.step)})

    {kinds, hours, source, conflict} =
      case {corr, absence_kinds} do
        {[c | _], _} -> {[c.kind], hrs(c.hours, ctx), "correction", false}
        {[], [one]} -> {[one], hrs(first_hours(absences, one), ctx), "order", false}
        {[], [_, _ | _] = many} -> {many, nil, "order", true}
        {[], []} -> calendar_cell(date, ctx)
      end

    kind = List.first(kinds)
    code = if kind, do: get_in(ctx.table, [kind, Access.key(:code)]), else: nil

    %{
      "date" => iso,
      "kind" => kind,
      "kinds" => kinds,
      "hours" => hours,
      "code" => code,
      "source" => source,
      "conflict" => conflict,
      "extra" => extra
    }
  end

  defp first_hours(absences, kind), do: Enum.find_value(absences, &(&1.kind == kind && &1.hours))

  defp calendar_cell(date, ctx) do
    kind =
      case Map.get(ctx.cal, date) do
        :public_holiday -> "public_holiday"
        :day_off_moved -> "day_off"
        :short_day -> "shortened_day"
        _ -> if WorkingCalendar.working_day?(ctx.country, date), do: "worked_day", else: "day_off"
      end

    hours =
      case kind do
        "worked_day" -> hrs(ctx.per_day, ctx)
        "shortened_day" -> hrs(Decimal.max(Decimal.sub(ctx.per_day, 1), 0), ctx)
        _ -> nil
      end

    {[kind], hours, "calendar", false}
  end

  defp hrs(nil, _ctx), do: nil
  defp hrs(%Decimal{} = h, ctx), do: round_h(h, ctx.step)

  defp round_h(nil, _step), do: nil
  defp round_h(h, step), do: h |> round_hours(step) |> Decimal.normalize()

  defp used_kinds(c), do: (c["kinds"] || []) ++ Enum.map(c["extra"], & &1["kind"])

  defp totals(cells, table, step) do
    worked? = fn k -> get_in(table, [k, Access.key(:counts_as_worked)]) == true end
    own = for c <- cells, c["kind"], not c["conflict"], worked?.(c["kind"]), c["hours"], do: c
    extra = for c <- cells, e <- c["extra"], e["hours"], do: e["hours"]

    hours =
      Enum.reduce(own, Decimal.new(0), &Decimal.add(&2, &1["hours"]))
      |> then(&Enum.reduce(extra, &1, fn h, acc -> Decimal.add(acc, h) end))

    counts =
      for {kind, %{in_totals: true}} <- table, into: %{} do
        {kind, Enum.count(cells, fn c -> kind in used_kinds(c) end)}
      end

    %{
      "days" => length(own),
      "hours" => hours |> round_hours(step) |> Decimal.normalize(),
      "counts" => Map.reject(counts, fn {_k, n} -> n == 0 end)
    }
  end

  # Working days of the month and their hours; a shortened day takes one hour off (UNVERIFIED rule
  # of design 3.3, a UAT assumption to be confirmed by the process owner).
  defp norm(ctx, year, month, days) do
    working = WorkingCalendar.working_days_in_month(ctx.country, year, month)

    short =
      Enum.count(
        days,
        &(Map.get(ctx.cal, &1) == :short_day and WorkingCalendar.working_day?(ctx.country, &1))
      )

    hours =
      ctx.per_day
      |> Decimal.mult(working)
      |> Decimal.sub(short)
      |> round_hours(ctx.step)
      |> Decimal.normalize()

    %{"working_days" => working, "hours" => hours}
  end

  # -- reads ------------------------------------------------------------------------------------

  defp country(prefix) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, tenant} <- Identity.get_tenant(tenant_id) do
      CountryPack.country_of(tenant.settings)
    else
      _ -> CountryPack.default_country()
    end
  end

  defp calendar_kinds(country, year) do
    for r <- WorkingCalendar.rows(country, year), into: %{}, do: {r.date, r.kind}
  end

  # Working cards with their org employee, ordered by full name.
  defp employees(prefix) do
    cards =
      Repo.all(
        from(r in Latest,
          where:
            r.entity_type == ^@card and not r.deleted and
              fragment("?->>'status' = 'working'", r.field_values),
          order_by: r.record_id
        ),
        prefix: prefix
      )

    ids = for c <- cards, {:ok, id} <- [Ecto.UUID.cast(c.field_values["org_employee_id"])], do: id

    emps =
      Map.new(
        Repo.all(
          from(r in Latest,
            where: r.entity_type == ^@employee and not r.deleted and r.record_id in ^ids
          ),
          prefix: prefix
        ),
        &{&1.record_id, &1.field_values}
      )

    cards
    |> Enum.map(fn c ->
      emp = Map.get(emps, c.field_values["org_employee_id"], %{})

      %{
        "card_id" => c.record_id,
        "full_name" => emp["full_name"] || c.field_values["surname"],
        "personnel_number" => emp["code"],
        "position_id" => emp["position_id"]
      }
    end)
    |> Enum.sort_by(&{&1["full_name"] || "", &1["card_id"]})
  end

  # card id => iso date => [record], the rows in record order.
  defp records(_prefix, [], _first, _last), do: %{}

  defp records(prefix, card_ids, first, last) do
    from_s = Date.to_iso8601(first)
    to_s = Date.to_iso8601(last)

    Repo.all(
      from(r in Latest,
        where:
          r.entity_type == ^@record and not r.deleted and
            fragment("?->>'employee_card_id'", r.field_values) in ^card_ids and
            fragment("?->>'date'", r.field_values) >= ^from_s and
            fragment("?->>'date'", r.field_values) <= ^to_s,
        order_by: r.record_id
      ),
      prefix: prefix
    )
    |> Enum.map(fn r ->
      fv = r.field_values

      {fv["employee_card_id"], fv["date"],
       %{kind: fv["kind"], source: fv["source"], hours: to_decimal(fv["hours"])}}
    end)
    |> Enum.group_by(&elem(&1, 0), &{elem(&1, 1), elem(&1, 2)})
    |> Map.new(fn {card, items} ->
      {card, Enum.group_by(items, &elem(&1, 0), &elem(&1, 1))}
    end)
  end

  defp to_decimal(nil), do: nil
  defp to_decimal(%Decimal{} = d), do: d
  defp to_decimal(v) when is_integer(v), do: Decimal.new(v)
  defp to_decimal(v) when is_float(v), do: Decimal.from_float(v)

  defp to_decimal(v) when is_binary(v) and byte_size(v) <= 12 do
    case Decimal.parse(v) do
      {d, ""} -> d
      _ -> nil
    end
  end

  defp to_decimal(_), do: nil
end
