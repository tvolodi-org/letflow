defmodule Letflow.Modules.Hr.Timesheets do
  @moduledoc """
  T-4413 (H6-2) adds `correct/5`, `uncorrect/5`, `close/4`, `reopen/5`, `history/3`, `record_order_days/3` and
  its reversal. T-4412 (HR slice H6, build task H6-1; design `docs/bp/hr/h6-timesheet.md` sections 3.1 to 3.3;
  owner decisions D-276 and D-277): the month sheet READ. 

  `sheet/3` returns the sheet of one month: one row per employee who works in it, one cell per day,
  the totals and the norm. An open month is DERIVED at every read (nothing of the days is stored but
  the `hr_time_record` rows); a closed month returns its frozen sheet. The first read of a month
  creates its `hr_timesheet_month` row as `open` (design 3.1).

  A cell, for one employee and day, the first that applies wins (design 3.2):

    1. a `correction` row of the day (the officer's word; the first one in record order); the cell
       carries its id (`"correction_id"`), so the screen of the officer can remove the correction
       ("back to computed", design 4.1) — the id is never of another row than this cell's;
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
  alias Letflow.Instances
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.Settings
  alias Letflow.Modules.Hr.TenantDay
  alias Letflow.Repo
  alias Letflow.TenantProvisioning
  alias Letflow.TimeCodes

  @card "hr_employee_card"
  @employee "org_employee"
  @record "hr_time_record"
  @month "hr_timesheet_month"
  @extra_kinds ~w(overtime holiday_work)
  # The event store needs a UUID actor; a system write (an order approval, a first read) uses the
  # documented all-zero sentinel (`Letflow.Documents.Canonical` uses the same one for "no person").
  @system_actor "00000000-0000-0000-0000-000000000000"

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

  @doc """
  The codes table the month `year`/`month` is read with: the live table for an open month, the
  `codes_snapshot` stored at close for a closed one (same kind order), so a later change of the
  codes does not change a closed month.
  """
  @spec codes_table(String.t(), integer(), integer()) :: [map()]
  def codes_table(prefix, year, month) do
    live = TimeCodes.table(prefix)

    case find_month(prefix, year, month) do
      %Latest{field_values: %{"state" => "closed", "codes_snapshot" => %{} = snap}} ->
        order = Enum.map(live, & &1.kind)
        kinds = Enum.filter(order, &Map.has_key?(snap, &1)) ++ Enum.sort(Map.keys(snap) -- order)

        for kind <- kinds, row = snap[kind] do
          %{
            kind: kind,
            code: row["code"],
            counts_as_worked: row["counts_as_worked"] == true,
            in_totals: row["in_totals"] == true
          }
        end

      _ ->
        live
    end
  end

  @doc "Rounds `hours` (Decimal) to the step of the tenant (`timesheet.hours_rounding`)."
  @spec round_hours(Decimal.t(), Decimal.t()) :: Decimal.t()
  def round_hours(%Decimal{} = hours, %Decimal{} = step) do
    hours |> Decimal.div(step) |> Decimal.round(0, :half_up) |> Decimal.mult(step)
  end

  # -- corrections, close, reopen, history (H6-2) -----------------------------------------------

  @reason_max 500
  @reason_bytes_max 2_000

  @doc """
  Corrects one cell (design 4.1): saves a `correction` row for `attrs` (`card_id`, `date`, `kind`,
  `hours`, `reason`). A second correction of the same cell replaces the first. Refusals write nothing:
  `timesheet_month_closed`, `reason_required`, `reason_too_long`, `day_outside_employment`,
  `hours_invalid`, `{:field_invalid, key}`.
  """
  @spec correct(String.t(), term(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def correct(prefix, year, month, attrs, %{actor_id: actor})
      when is_binary(prefix) and is_map(attrs) do
    with {:ok, row} <- month_row(prefix, year, month),
         :ok <- ensure_open(row),
         {:ok, reason} <- reason(Map.get(attrs, "reason"), true),
         {:ok, card, date} <- cell_key(prefix, year, month, attrs),
         {:ok, kind, hours} <- kind_hours(prefix, attrs, card, date) do
      old = existing_correction(prefix, card, date)
      fv = %{"employee_card_id" => card, "date" => date, "kind" => kind, "source" => "correction"}
      fv = fv |> Map.put("reason", reason) |> Map.put("actor_id", actor)
      fv = if hours, do: Map.put(fv, "hours", Decimal.to_string(hours, :normal)), else: fv

      with {:ok, id} <- write_correction(prefix, old, fv, actor) do
        line = %{
          "event" => "correction",
          "card_id" => card,
          "date" => date,
          "reason" => reason,
          "old" => old && summary(old.field_values),
          "new" => summary(fv)
        }

        with :ok <- add_history(prefix, row, line, actor),
             do: {:ok, %{"id" => id} |> Map.merge(summary(fv))}
      end
    end
  end

  @doc "Removes a correction (the cell is computed again). `{:error, :not_found}` for any other id."
  @spec uncorrect(String.t(), term(), term(), term(), map()) :: :ok | {:error, term()}
  def uncorrect(prefix, year, month, id, %{actor_id: actor}) when is_binary(prefix) do
    with {:ok, row} <- month_row(prefix, year, month),
         :ok <- ensure_open(row),
         {:ok, uuid} <- Ecto.UUID.cast(id) |> or_not_found(),
         %Latest{} = rec <- fetch_record(prefix, uuid),
         true <- rec.field_values["source"] == "correction",
         true <- in_month?(rec.field_values["date"], year, month) do
      attrs = %{
        entity_type: @record,
        record_id: uuid,
        actor_id: actor,
        idempotency_key: "hr-time-del:" <> Ecto.UUID.generate()
      }

      # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
      with {:ok, _} <- Records.delete_record(attrs, prefix, ManagedTypes.owner_for!(Hr)) do
        line = %{
          "event" => "correction_removed",
          "card_id" => rec.field_values["employee_card_id"],
          "date" => rec.field_values["date"],
          "old" => summary(rec.field_values)
        }

        add_history(prefix, row, line, actor)
      end
    else
      {:error, _} = err -> err
      _ -> {:error, :not_found}
    end
  end

  @doc """
  Closes the month (design 4.1): freezes the derived sheet with the codes snapshot. Refusals:
  `month_not_ended`, `calendar_missing`, `timesheet_conflict`, `time_code_missing`,
  `timesheet_month_closed` (already closed). `opts` may carry `today` (a Date) for the test clock.
  UAT assumption, to be confirmed by the process owner: no order kind carries days of a month yet
  (H6-3), so `order_open_in_month` has nothing to check and the setting is not read.
  """
  @spec close(String.t(), term(), term(), map()) :: {:ok, sheet()} | {:error, term()}
  def close(prefix, year, month, %{actor_id: actor} = opts) when is_binary(prefix) do
    with {:ok, row} <- month_row(prefix, year, month),
         :ok <- ensure_open(row),
         :ok <- ended(year, month, Map.get_lazy(opts, :today, fn -> TenantDay.today(prefix) end)) do
      sheet = derive(prefix, year, month)

      with :ok <- check_closable(sheet) do
        frozen = sheet |> json_safe() |> Map.put("state", "closed")
        now = now_iso()

        fv =
          row.field_values
          |> Map.merge(%{
            "state" => "closed",
            "closed_by" => actor,
            "closed_at" => now,
            "frozen_sheet" => frozen,
            "codes_snapshot" => TimeCodes.snapshot(prefix)
          })
          |> append_history(%{"event" => "close", "actor_id" => actor, "at" => now})

        with :ok <- write_month(prefix, row, fv, actor), do: sheet(prefix, year, month)
      end
    end
  end

  @doc "Reopens a closed month with a reason (required); the reason stays in the history."
  @spec reopen(String.t(), term(), term(), map(), map()) :: {:ok, sheet()} | {:error, term()}
  def reopen(prefix, year, month, attrs, %{actor_id: actor}) when is_binary(prefix) do
    with {:ok, row} <- month_row(prefix, year, month),
         {:ok, reason} <- reason(Map.get(attrs, "reason"), true),
         :ok <-
           if(row.field_values["state"] == "closed", do: :ok, else: {:error, :month_not_closed}) do
      fv =
        row.field_values
        |> Map.drop(["frozen_sheet", "codes_snapshot", "closed_by", "closed_at"])
        |> Map.put("state", "open")
        |> append_history(%{
          "event" => "reopen",
          "actor_id" => actor,
          "at" => now_iso(),
          "reason" => reason
        })

      with :ok <- write_month(prefix, row, fv, actor), do: sheet(prefix, year, month)
    end
  end

  @doc """
  The history of the month: close, reopen and correction lines, oldest first. Each line carries the
  `actor_display_name` of its actor (display name, else username; nil for a system write or a user
  that no longer exists), so the screen never shows a raw id.
  """
  @spec history(String.t(), term(), term()) :: {:ok, map()} | {:error, term()}
  def history(prefix, year, month) when is_binary(prefix) do
    with {:ok, row} <- month_row(prefix, year, month) do
      lines = row.field_values["history"] || []
      actors = Enum.map(lines, &%{actor_id: &1["actor_id"]})
      names = Instances.actor_labels(actors, prefix: prefix)
      named = &Map.put(&1, "actor_display_name", Map.get(names, &1["actor_id"]))
      {:ok, %{"items" => Enum.map(lines, named)}}
    end
  end

  @doc """
  The writer of the approved orders that carry days (design 4.2): one `order` row per `{card_id,
  date, kind, hours}` of `days`. Refuses the whole call with `timesheet_month_closed` when a day
  falls in a closed month; the same call twice writes nothing twice. H4 and H5 are not on main, so
  nobody calls it yet (H6-3 and the H4/H5 slices do).
  """
  @spec record_order_days(String.t(), String.t(), [map()]) ::
          {:ok, non_neg_integer()} | {:error, term()}
  def record_order_days(prefix, order_id, days)
      when is_binary(prefix) and is_binary(order_id) and is_list(days) do
    with :ok <- no_closed_month(prefix, Enum.map(days, & &1.date)) do
      Enum.reduce_while(days, {:ok, 0}, fn d, {:ok, n} ->
        fv =
          %{
            "employee_card_id" => d.card_id,
            "date" => Date.to_iso8601(d.date),
            "kind" => d.kind,
            "source" => "order",
            "order_id" => order_id
          }
          |> then(
            &if(d[:hours],
              do: Map.put(&1, "hours", Decimal.to_string(Decimal.new(d.hours), :normal)),
              else: &1
            )
          )

        entry = %{
          entity_type: @record,
          field_values: fv,
          actor_id: @system_actor,
          idempotency_key: "hr-time:#{order_id}:#{d.card_id}:#{fv["date"]}:#{d.kind}"
        }

        # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
        case Records.create_record(entry, prefix, ManagedTypes.owner_for!(Hr)) do
          {:ok, _} -> {:cont, {:ok, n + 1}}
          {:error, _} = err -> {:halt, err}
        end
      end)
    end
  end

  @doc "The reversal of `record_order_days/3`: removes the rows of `order_id` (refused in a closed month)."
  @spec reverse_order_days(String.t(), String.t()) :: {:ok, non_neg_integer()} | {:error, term()}
  def reverse_order_days(prefix, order_id) when is_binary(prefix) and is_binary(order_id) do
    rows =
      Repo.all(
        from(r in Latest,
          where:
            r.entity_type == ^@record and not r.deleted and
              fragment("?->>'order_id'", r.field_values) == ^order_id
        ),
        prefix: prefix
      )

    dates = for r <- rows, {:ok, d} <- [Date.from_iso8601(r.field_values["date"])], do: d

    with :ok <- no_closed_month(prefix, dates) do
      Enum.reduce_while(rows, {:ok, 0}, fn r, {:ok, n} ->
        attrs = %{
          entity_type: @record,
          record_id: r.record_id,
          actor_id: @system_actor,
          idempotency_key: "hr-time-del:" <> Ecto.UUID.generate()
        }

        # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
        case Records.delete_record(attrs, prefix, ManagedTypes.owner_for!(Hr)) do
          {:ok, _} -> {:cont, {:ok, n + 1}}
          {:error, _} = err -> {:halt, err}
        end
      end)
    end
  end

  defp no_closed_month(prefix, dates) do
    closed =
      dates
      |> Enum.map(&{&1.year, &1.month})
      |> Enum.uniq()
      |> Enum.any?(fn {y, m} ->
        match?(%Latest{field_values: %{"state" => "closed"}}, find_month(prefix, y, m))
      end)

    if closed, do: {:error, :timesheet_month_closed}, else: :ok
  end

  defp month_row(prefix, year, month) do
    if is_integer(year) and year in 2000..2100 and is_integer(month) and month in 1..12,
      do: ensure_month(prefix, year, month, nil),
      else: {:error, :invalid_month}
  end

  defp ensure_open(%Latest{field_values: %{"state" => "closed"}}),
    do: {:error, :timesheet_month_closed}

  defp ensure_open(_row), do: :ok

  defp or_not_found({:ok, _} = ok), do: ok
  defp or_not_found(_), do: {:error, :not_found}

  defp fetch_record(prefix, uuid) do
    Repo.one(
      from(r in Latest,
        where: r.entity_type == ^@record and not r.deleted and r.record_id == ^uuid
      ),
      prefix: prefix
    )
  end

  defp in_month?(iso, year, month) do
    match?({:ok, %Date{year: ^year, month: ^month}}, Date.from_iso8601(iso || ""))
  end

  # SF-01: byte bound before any per-character work.
  defp reason(value, true) when is_binary(value) and byte_size(value) <= @reason_bytes_max do
    text = String.trim(value)

    cond do
      text == "" -> {:error, :reason_required}
      String.length(text) > @reason_max -> {:error, :reason_too_long}
      true -> {:ok, text}
    end
  end

  defp reason(value, true) when is_binary(value), do: {:error, :reason_too_long}
  defp reason(_value, true), do: {:error, :reason_required}

  defp cell_key(prefix, year, month, attrs) do
    with {:ok, card} <- Ecto.UUID.cast(Map.get(attrs, "card_id")) |> field("card_id"),
         {:ok, date} <- iso_date(Map.get(attrs, "date")) |> field("date"),
         true <- (date.year == year and date.month == month) or {:error, {:field_invalid, "date"}} do
      if Enum.any?(employees(prefix), &(&1["card_id"] == card)),
        do: {:ok, card, Date.to_iso8601(date)},
        else: {:error, :day_outside_employment}
    end
  end

  defp field({:ok, _} = ok, _name), do: ok
  defp field(_other, name), do: {:error, {:field_invalid, name}}

  defp iso_date(v) when is_binary(v) and byte_size(v) <= 10, do: Date.from_iso8601(v)
  defp iso_date(_), do: :error

  defp kind_hours(prefix, attrs, card, date) do
    kind = Map.get(attrs, "kind")
    entry = Enum.find(TimeCodes.table(prefix), &(&1.kind == kind))

    with true <- entry != nil or {:error, {:field_invalid, "kind"}},
         {:ok, hours} <- parse_hours(Map.get(attrs, "hours")),
         true <-
           hours == nil or entry.counts_as_worked or kind in @extra_kinds or
             {:error, :hours_invalid} do
      hours = hours && round_hours(hours, Settings.hours_rounding(prefix))
      others = order_hours(prefix, card, date)

      if hours != nil and Decimal.compare(Decimal.add(hours, others), 24) == :gt,
        do: {:error, :hours_invalid},
        else: {:ok, kind, hours}
    end
  end

  defp parse_hours(nil), do: {:ok, nil}
  defp parse_hours(v) when is_integer(v), do: parse_hours(Integer.to_string(v))
  defp parse_hours(v) when is_float(v), do: parse_hours(Float.to_string(v))

  defp parse_hours(v) when is_binary(v) and byte_size(v) <= 12 do
    case Decimal.parse(v) do
      {d, ""} ->
        if Decimal.compare(d, 0) != :lt and Decimal.compare(d, 24) != :gt,
          do: {:ok, d},
          else: {:error, :hours_invalid}

      _ ->
        {:error, :hours_invalid}
    end
  end

  defp parse_hours(_), do: {:error, :hours_invalid}

  # Hours already written by approved orders on that day (overtime, work on a day off).
  defp order_hours(prefix, card, date) do
    Repo.all(
      from(r in Latest,
        where:
          r.entity_type == ^@record and not r.deleted and
            fragment("?->>'employee_card_id'", r.field_values) == ^card and
            fragment("?->>'date'", r.field_values) == ^date and
            fragment("?->>'source'", r.field_values) == "order"
      ),
      prefix: prefix
    )
    |> Enum.reduce(Decimal.new(0), fn r, acc ->
      Decimal.add(acc, to_decimal(r.field_values["hours"]) || Decimal.new(0))
    end)
  end

  defp existing_correction(prefix, card, date) do
    Repo.one(
      from(r in Latest,
        where:
          r.entity_type == ^@record and not r.deleted and
            fragment("?->>'employee_card_id'", r.field_values) == ^card and
            fragment("?->>'date'", r.field_values) == ^date and
            fragment("?->>'source'", r.field_values) == "correction",
        limit: 1
      ),
      prefix: prefix
    )
  end

  defp write_correction(prefix, nil, fv, actor) do
    entry = %{
      entity_type: @record,
      field_values: fv,
      actor_id: actor,
      idempotency_key: "hr-time:" <> Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    case Records.create_record(entry, prefix, ManagedTypes.owner_for!(Hr)) do
      {:ok, %{record: r}} -> {:ok, r.record_id}
      {:error, _} = err -> err
    end
  end

  defp write_correction(prefix, %Latest{} = old, fv, actor) do
    attrs = %{
      entity_type: @record,
      record_id: old.record_id,
      field_values: fv,
      actor_id: actor,
      idempotency_key: "hr-time:" <> Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    case Records.update_record(attrs, prefix, ManagedTypes.owner_for!(Hr)) do
      {:ok, _} -> {:ok, old.record_id}
      {:error, _} = err -> err
    end
  end

  defp summary(fv), do: Map.take(fv, ~w(employee_card_id date kind hours reason))

  defp ended(year, month, today) do
    last = Date.end_of_month(Date.new!(year, month, 1))
    if Date.compare(today, last) == :lt, do: {:error, :month_not_ended}, else: :ok
  end

  defp check_closable(sheet) do
    w = sheet["warnings"]

    cond do
      w["calendar_missing"] -> {:error, :calendar_missing}
      w["conflicts"] != [] -> {:error, {:timesheet_conflict, w["conflicts"]}}
      w["kinds_without_code"] != [] -> {:error, {:time_code_missing, w["kinds_without_code"]}}
      true -> :ok
    end
  end

  defp json_safe(map), do: map |> Jason.encode!() |> Jason.decode!()

  defp now_iso, do: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()

  defp append_history(fv, line), do: Map.put(fv, "history", (fv["history"] || []) ++ [line])

  defp add_history(prefix, row, line, actor) do
    line = line |> Map.put("actor_id", actor) |> Map.put("at", now_iso())
    write_month(prefix, row, append_history(row.field_values, line), actor)
  end

  defp write_month(prefix, row, fv, actor) do
    attrs = %{
      entity_type: @month,
      record_id: row.record_id,
      field_values: fv,
      actor_id: actor,
      idempotency_key: "hr-month:" <> Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    case Records.update_record(attrs, prefix, ManagedTypes.owner_for!(Hr)) do
      {:ok, _} -> :ok
      {:error, _} = err -> err
    end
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
          actor_id: actor || @system_actor,
          idempotency_key: "hr-month:#{year}-#{month}"
        }

        # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
        case Records.create_record(entry, prefix, ManagedTypes.owner_for!(Hr)) do
          {:ok, _} ->
            reread(prefix, year, month)

          # A concurrent first read created it: the unique (year, month) refuses the second.
          {:error, reason} ->
            case reread(prefix, year, month) do
              {:ok, _} = ok -> ok
              _ -> {:error, {:month_unavailable, reason}}
            end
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
      # The kinds a correction may give hours to (the rule of `kind_hours/4`), for the cell dialog.
      "hour_kinds" =>
        for({k, e} <- table, e.counts_as_worked or k in @extra_kinds, do: k) |> Enum.sort(),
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

    {kinds, hours, source, conflict, correction_id} =
      case {corr, absence_kinds} do
        {[c | _], _} -> {[c.kind], hrs(c.hours, ctx), "correction", false, c.id}
        {[], [one]} -> {[one], hrs(first_hours(absences, one), ctx), "order", false, nil}
        {[], [_, _ | _] = many} -> {many, nil, "order", true, nil}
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
      "correction_id" => correction_id,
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

    {[kind], hours, "calendar", false, nil}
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

  @doc "The country of the tenant (its calendar), the default country when it names none."
  @spec country(String.t()) :: String.t()
  def country(prefix) do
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
       %{kind: fv["kind"], source: fv["source"], hours: to_decimal(fv["hours"]), id: r.record_id}}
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
