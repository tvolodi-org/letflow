defmodule Letflow.Modules.Hr.WorkingCalendar.Year do
  @moduledoc """
  One year of the company's own working calendar (H9-1, T-4776): the marker that makes the state of
  the year checkable -- "the company has opened this year" is not "the company has no rows this
  year", and a year the company emptied does not fall back to the country default (D1).
  """

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @timestamps_opts [type: :utc_datetime_usec]

  schema "hr_calendar_years" do
    field(:tenant_id, :binary_id)
    field(:year, :integer)
    field(:source, :string)
    field(:taken_over_at, :utc_datetime_usec)
    field(:taken_over_by, :binary_id)

    timestamps()
  end

  @type t :: %__MODULE__{}
end

defmodule Letflow.Modules.Hr.WorkingCalendar.Day do
  @moduledoc """
  One day of the company's own working calendar (H9-1, T-4776). The two halves of a swap carry
  each other's id in `pair_id` (D3); the state is `active` or `cancelled` -- the calendar has no
  draft (D5).
  """

  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}
  @timestamps_opts [type: :utc_datetime_usec]

  schema "hr_calendar_days" do
    field(:tenant_id, :binary_id)
    field(:year_id, :binary_id)
    field(:date, :date)
    field(:kind, :string)
    field(:name, :string)
    field(:state, :string)
    field(:pair_id, :binary_id)
    field(:changed_by, :binary_id)

    timestamps()
  end

  @type t :: %__MODULE__{}
end

defmodule Letflow.Modules.Hr.WorkingCalendar do
  @moduledoc """
  H9-1 (T-4776; design `docs/bp/hr/h9-working-calendar.md` sections 4, 5 and 7): the working
  calendar of a year -- the company's own rows over the country default of the country pack.

  Two tenant tables (schema-per-tenant, INV-1; `tenant_id` kept inside each table):
  `hr_calendar_years` (the state of a year: the company has opened it) and `hr_calendar_days` (the
  days of the company's own calendar).

  **The rule of the slice (D1): a year is EITHER the company's own or the country's.** The
  company takes the country default over with one button (the take-over copies the country's rows
  as the company's own days); from then on its days ARE the calendar of that year. There is no
  per-date merge, and a day cannot be typed into a year the company has not opened
  (`calendar_year_not_taken`) -- one typed day must not silently drop the other holidays of that
  year.

  The four day kinds are the platform's four (`Letflow.CountryPack.WorkingCalendar`): a tenant
  adds none of its own (D4). A substitute day off may stand alone; a swap is one act with two
  dates (the day that becomes a day off and the weekend day that is worked instead, D3).

  The rows-aware readers (`working_day?/2`, `working_days_between/3`, `working_days_in_month/3`,
  `leave_days/4`) are the tenant's twins of the country pack's functions: they read the rows the
  caller gives them, so the switch of the nine call sites of the timesheet and of the leave count
  is the WORKFLOW slice (p3), not this one.

  Every write writes the normal change-log line (who, when, the row, the old and the new values):
  the take-over writes the line of the year, the other writes the line of the day (D7). A write
  that is refused writes nothing at all: the rows and the change-log line stand or fall together
  (D8).

  The tenant comes only from `prefix` (INV-1); no function takes a tenant identifier and no route
  takes one (INV-10). The calendar holds no personal data (dates and day names): no masking, no
  encryption and no read log (D-277).
  """

  import Ecto.Query, only: [from: 2]

  require Logger

  alias Letflow.Audit
  alias Letflow.CountryPack
  alias Letflow.CountryPack.WorkingCalendar, as: Country
  alias Letflow.Entities.Record.Latest
  alias Letflow.Identity
  alias Letflow.Identity.TenantTimezone
  alias Letflow.Instances
  alias Letflow.Modules.Hr.Settings
  alias Letflow.Modules.Hr.WorkingCalendar.Day
  alias Letflow.Modules.Hr.WorkingCalendar.Year
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @kind_atoms %{
    "public_holiday" => :public_holiday,
    "day_off_moved" => :day_off_moved,
    "worked_instead" => :worked_instead,
    "short_day" => :short_day
  }
  @create_keys ~w(date kind name second_date second_kind)
  @update_keys ~w(date kind name second_date)

  @name_max 200
  @year_min 1900
  @year_max 2999

  # The change log of one day: the limit of the read (the `@history_limit` of the module's own
  # history reads, `cards.ex` and `orders.ex`) and the resource of the chain the lines carry.
  @history_limit 200
  @day_resource "hr_calendar_day"

  @type row :: %{
          id: String.t() | nil,
          date: Date.t(),
          kind: atom(),
          name: String.t(),
          state: String.t(),
          source: String.t(),
          pair_id: String.t() | nil,
          changed_by: String.t() | nil,
          updated_at: DateTime.t() | nil
        }

  # -- reads ------------------------------------------------------------------------------------

  @doc """
  The days of a year with the state of that year.

  `{:ok, %{"items" => [day, ...], "year" => year, "source" => "company" | "country",
  "schedule" => %{"hours_per_day" => hours}, "today" => "YYYY-MM-DD"}}`: the `source` says
  whether the days are the company's own rows or the rows of the country pack (the default to
  take over). `today` is the day of the tenant (the server's date in the tenant's own zone), the
  day the screen marks as "today" (the pattern of the maintenance calendar,
  `Letflow.Modules.Maintenance.Classes`).
  """
  @spec list(String.t(), map()) :: {:ok, map()} | {:error, term()}
  def list(prefix, params) when is_binary(prefix) and is_map(params) do
    with {:ok, year} <- check_year(Map.get(params, "year")) do
      rows = Enum.map(effective_rows(prefix, year), &view/1)

      {:ok,
       %{
         "items" => name_actors(prefix, rows),
         "year" => year,
         "source" => if(year_row(prefix, year), do: "company", else: "country"),
         "schedule" => %{"hours_per_day" => Settings.hours_per_day(prefix)},
         "today" => today(prefix)
       }}
    end
  end

  # The readable label of the actor of each day: the screen names the person and never the raw id
  # (the pattern of the history, `Letflow.Instances.actor_labels_by_id/2`; one query for all the days).
  defp name_actors(prefix, rows) do
    labels = Instances.actor_labels_by_id(Enum.map(rows, & &1["changed_by"]), prefix: prefix)

    Enum.map(rows, fn row ->
      case Map.get(labels, row["changed_by"]) do
        nil -> row
        label -> Map.put(row, "changed_by_name", label)
      end
    end)
  end

  # The day of the tenant: the server's date in the tenant's own zone. A tenant whose zone is not
  # known reads the UTC day (the day of the server).
  defp today(prefix) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, tenant} <- Identity.get_tenant(tenant_id),
         {:ok, date} <- TenantTimezone.today(TenantTimezone.of(tenant)) do
      Date.to_iso8601(date)
    else
      _ -> Date.to_iso8601(Date.utc_today())
    end
  end

  @doc "One day of the calendar of this tenant: `{:ok, day}` or `{:error, :not_found}` (INV-5)."
  @spec read(String.t(), term()) :: {:ok, map()} | {:error, :not_found}
  def read(prefix, id) when is_binary(prefix) do
    case cast_uuid(id) do
      {:ok, id} ->
        case Repo.get(Day, id, prefix: prefix) do
          nil -> {:error, :not_found}
          day -> {:ok, name_actors(prefix, [view(day_row(day))]) |> hd()}
        end

      :error ->
        {:error, :not_found}
    end
  end

  @doc """
  The change log of one day of the calendar of this tenant (REQ-956, build row H9-5; design
  `docs/bp/hr/h9-working-calendar.md` sections 3.3 and 4 D7).

  The lines are the tenant's own audit chain (`Letflow.Audit.list_entries/1` with the filters
  `resource_type` and `resource_id`), newest first. Every line carries the action, the moment of
  the write, the readable name of the actor (never a raw id) and the old and the new values of the
  day (the date, the kind and the state -- the three fields the chain carries today).

  A day that came in with the take-over of its year carries NO line of its own (the take-over
  writes one line on the YEAR), so the answer is an empty list. A day that was DELETED is not a day
  any more, so the answer is the plain 404 (INV-5): the line of the delete stays in the chain
  alone. The read writes nothing.
  """
  @spec history(String.t(), term()) :: {:ok, map()} | {:error, :not_found}
  def history(prefix, id) when is_binary(prefix) do
    with {:ok, day} <- fetch(prefix, id) do
      case Audit.list_entries(%{
             prefix: prefix,
             page_size: @history_limit + 1,
             resource_type: @day_resource,
             resource_id: day.id
           }) do
        {:ok, %{items: entries, has_more: has_more}} ->
          {page, rest} = Enum.split(entries, @history_limit)
          names = actor_names(page, prefix)

          {:ok,
           %{
             "items" => Enum.map(page, &line(&1, names)),
             "truncated" => rest != [] or has_more
           }}

        {:error, _reason} ->
          {:error, :not_found}
      end
    end
  end

  @doc """
  The effective rows of a year: the company's own days when the company has opened the year, the
  rows of the country pack otherwise (D1). A cancelled row stays in the list and acts as no kind.
  """
  @spec effective_rows(String.t(), integer()) :: [row()]
  def effective_rows(prefix, year) when is_binary(prefix) and is_integer(year) do
    case year_row(prefix, year) do
      nil -> country_rows(prefix, year)
      _year -> own_rows(prefix, year)
    end
  end

  @doc """
  The tenant's twin of the country pack's `working_day?/2`: a `worked_instead` row makes the day a
  working day, a `public_holiday` or a `day_off_moved` row takes it away, and any other day is a
  working day from Monday to Friday (the five-day week).
  """
  @spec working_day?([row()], Date.t()) :: boolean()
  def working_day?(rows, %Date{} = date) do
    kinds = for r <- rows, r.state == "active", r.date == date, do: r.kind

    cond do
      :worked_instead in kinds -> true
      :public_holiday in kinds or :day_off_moved in kinds -> false
      true -> Date.day_of_week(date) <= 5
    end
  end

  @doc "The number of working days from `from` to `to`, both included."
  @spec working_days_between([row()], Date.t(), Date.t()) :: non_neg_integer()
  def working_days_between(rows, %Date{} = from, %Date{} = to) do
    if Date.compare(from, to) == :gt do
      0
    else
      from |> Date.range(to) |> Enum.count(&working_day?(rows, &1))
    end
  end

  @doc "The number of working days of a month."
  @spec working_days_in_month([row()], integer(), 1..12) :: non_neg_integer()
  def working_days_in_month(rows, year, month) do
    first = Date.new!(year, month, 1)
    working_days_between(rows, first, Date.end_of_month(first))
  end

  @doc """
  The leave days of the span `from`..`to` (both included): the tenant's twin of the country
  pack's `leave_days/4`.

  `rows_by_year` maps a year to the effective rows of that year; a year that is not in the map is
  not covered (neither the company nor the country has a calendar of it) and the answer is
  `{:error, :calendar_missing}`. Only the `public_holiday` rows are excluded when the setting
  `leave.public_holidays` is `excluded`; the moved days off, the weekends, the short days and the
  worked-instead days always count (the H5 decision D2).
  """
  @spec leave_days(%{integer() => [row()]}, Date.t(), Date.t(), String.t() | nil) ::
          {:ok,
           %{
             days: pos_integer(),
             excluded: [%{date: Date.t(), name: String.t()}],
             setting: String.t()
           }}
          | {:error, :bad_span | :calendar_missing}
  def leave_days(rows_by_year, %Date{} = from, %Date{} = to, setting \\ "excluded") do
    setting = setting || "excluded"
    total = Date.diff(to, from) + 1

    cond do
      total < 1 ->
        {:error, :bad_span}

      setting == "counted" ->
        {:ok, %{days: total, excluded: [], setting: "counted"}}

      not Enum.all?(from.year..to.year, &Map.has_key?(rows_by_year, &1)) ->
        {:error, :calendar_missing}

      true ->
        excluded =
          for {_year, rows} <- rows_by_year,
              r <- rows,
              r.state == "active",
              r.kind == :public_holiday,
              Date.compare(r.date, from) != :lt,
              Date.compare(r.date, to) != :gt,
              do: %{date: r.date, name: r.name}

        {:ok, %{days: total - length(excluded), excluded: excluded, setting: "excluded"}}
    end
  end

  # -- writes -----------------------------------------------------------------------------------

  @doc """
  Takes the country default of a year over: the country's rows become the company's own days and
  the year becomes the company's own. A year the country has no default for is opened as
  `manual` (the officer enters the days). The second take-over of the same year is refused
  (`calendar_year_taken`).
  """
  @spec take_over(String.t(), term(), map()) :: {:ok, map()} | {:error, term()}
  def take_over(prefix, year, opts) when is_binary(prefix) and is_map(opts) do
    with {:ok, year} <- check_year(year) do
      case year_row(prefix, year) do
        nil -> open_year(prefix, year, opts)
        _row -> {:error, :calendar_year_taken}
      end
    end
  end

  @doc """
  Writes a day of the company's own calendar: one row, or the two linked rows of a swap.

  The body: `date`, `kind` and `name` are required; `second_date` (with the optional
  `second_kind`) writes the second half of a swap. Refusals: `calendar_year_not_taken` (the
  company has not opened the year), `calendar_day_exists` (the date already has a row),
  `calendar_kind_unknown`, `calendar_name_required`, `calendar_name_too_long`,
  `calendar_transfer_dates_required`, `calendar_transfer_same_date` and `field_invalid` (a
  malformed date, or a date of another year: the year of a day is the year of its list). A
  refused write writes nothing at all (D8).
  """
  @spec create(String.t(), map(), map()) :: {:ok, map()} | {:error, term()}
  def create(prefix, attrs, opts) when is_binary(prefix) and is_map(attrs) and is_map(opts) do
    with :ok <- check_keys(attrs, @create_keys),
         {:ok, date} <- check_date(Map.get(attrs, "date"), "date"),
         {:ok, kind} <- check_kind(Map.get(attrs, "kind")),
         {:ok, _name} <- check_name(Map.get(attrs, "name")),
         {:ok, second} <- check_second(attrs, kind, date),
         {:ok, tenant_id} <- tenant_id(prefix) do
      case year_row(prefix, date.year) do
        nil ->
          {:error, :calendar_year_not_taken}

        year_row ->
          days = [%{date: date, kind: kind} | second]
          name = Map.fetch!(attrs, "name")

          # One transaction: a refused write leaves nothing behind (D8) and the change log is
          # written with the rows it describes (D7).
          Repo.transaction(fn ->
            with :ok <- no_day(prefix, year_row.id, Enum.map(days, & &1.date)),
                 {:ok, rows} <-
                   insert_days(
                     prefix,
                     tenant_id,
                     year_row,
                     Enum.map(days, &Map.put(&1, :name, name)),
                     opts
                   ),
                 :ok <- link(prefix, rows),
                 :ok <- audit_days(prefix, rows, "hr_calendar_day.created", nil, opts),
                 {:ok, view} <- read(prefix, hd(rows).id) do
              view
            else
              {:error, reason} -> Repo.rollback(reason)
            end
          end)
      end
    end
  end

  @doc """
  Corrects a day of the company's own calendar. The body carries the changed fields (`date`,
  `kind`, `name`); `second_date` moves the other half of a swap with it. A cancelled row is not
  edited (`calendar_day_cancelled`); the officer creates a new row instead (D5). A date of
  another year is refused (`field_invalid`): the year of a day is the year of its list, and a
  refused correction leaves the row and the change log as they were (D8).

  The other refusals: `field_not_allowed` (a key the body does not carry),
  `calendar_day_exists` (the date already has a row), `calendar_transfer_dates_required` (a
  second date on a day that has no other half) and `calendar_transfer_same_date` (the second
  date is the date of one of the two halves).
  """
  @spec update(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def update(prefix, id, attrs, opts) when is_binary(prefix) and is_map(attrs) and is_map(opts) do
    with :ok <- check_keys(attrs, @update_keys),
         {:ok, day} <- fetch(prefix, id),
         :ok <- check_active(day),
         {:ok, changes} <- check_changes(attrs, day) do
      apply_changes(prefix, day, changes, opts)
    end
  end

  @doc """
  Cancels a day: the row stays with the state `cancelled` and the day returns to the plain
  weekday rule (the country default does not come back, D1). The other half of a swap is cancelled
  with it (D3).
  """
  @spec cancel(String.t(), term(), map()) :: {:ok, map()} | {:error, term()}
  def cancel(prefix, id, opts) when is_binary(prefix) and is_map(opts) do
    with {:ok, day} <- fetch(prefix, id),
         :ok <- check_active(day) do
      rows = [day | pair_rows(prefix, day)]
      before = Enum.map(rows, &view(day_row(&1)))

      # One transaction: the cancel and its change-log line stand or fall together (D7, D8).
      Repo.transaction(fn ->
        with {:ok, cancelled} <- cancel_rows(prefix, rows, opts),
             :ok <- audit_days(prefix, cancelled, "hr_calendar_day.cancelled", before, opts),
             {:ok, view} <- read(prefix, day.id) do
          view
        else
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  @doc """
  Removes a row of the company's own calendar (both rows of a swap). The day returns to the plain
  weekday rule. The delete is refused when the year of the row has a closed timesheet month
  (`calendar_day_in_use`): the closed sheet was computed from that day.
  """
  @spec delete(String.t(), term(), map()) :: {:ok, :deleted} | {:error, term()}
  def delete(prefix, id, opts) when is_binary(prefix) and is_map(opts) do
    with {:ok, day} <- fetch(prefix, id),
         :ok <- check_not_in_use(prefix, day.year_id) do
      rows = [day | pair_rows(prefix, day)]
      before = Enum.map(rows, &view(day_row(&1)))

      # One transaction: the removed rows and their change-log line stand or fall together (D7, D8).
      Repo.transaction(fn ->
        with {:ok, deleted} <- delete_rows(prefix, rows),
             :ok <- audit_days(prefix, deleted, "hr_calendar_day.deleted", before, opts) do
          :deleted
        else
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  # -- the writes, inside -----------------------------------------------------------------------

  defp open_year(prefix, year, opts) do
    rows = Country.rows(country(prefix), year)
    source = if rows == [], do: "manual", else: "country"
    actor = Map.get(opts, :actor_id)

    with {:ok, tenant_id} <- tenant_id(prefix) do
      Repo.transaction(fn ->
        with {:ok, year_row} <- insert_year(prefix, tenant_id, year, source, actor),
             {:ok, days} <-
               insert_days(
                 prefix,
                 tenant_id,
                 year_row,
                 Enum.map(rows, &%{date: &1.date, kind: &1.kind, name: &1.name}),
                 opts
               ),
             :ok <- link(prefix, days),
             :ok <- audit_year(prefix, year_row, source, opts),
             {:ok, view} <- year_view(prefix, year_row, length(days)) do
          view
        else
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  defp insert_year(prefix, tenant_id, year, source, actor) do
    attrs = %{
      tenant_id: tenant_id,
      year: year,
      source: source,
      taken_over_at: DateTime.utc_now(),
      taken_over_by: actor
    }

    case Repo.insert(struct(Year, attrs), prefix: prefix) do
      {:ok, row} -> {:ok, row}
      {:error, _changeset} -> {:error, :calendar_year_taken}
    end
  end

  # The days of a write. The names of the country's own rows are the names of the pack; the days
  # the officer types carry the name of the body.
  defp insert_days(prefix, tenant_id, year_row, days, opts) do
    actor = Map.get(opts, :actor_id)

    Enum.reduce_while(days, {:ok, []}, fn day, {:ok, acc} ->
      attrs = %{
        tenant_id: tenant_id,
        year_id: year_row.id,
        date: day.date,
        kind: Atom.to_string(day.kind),
        name: day.name,
        state: "active",
        changed_by: actor
      }

      case Repo.insert(struct(Day, attrs), prefix: prefix) do
        {:ok, row} -> {:cont, {:ok, acc ++ [row]}}
        {:error, _changeset} -> {:halt, {:error, :calendar_day_exists}}
      end
    end)
  end

  # The two halves of a swap carry each other's id. The days of the country default are single
  # days (a substitute day off stands alone, D3), so only a write of two rows links them.
  defp link(prefix, [one, two]) do
    with {:ok, _} <- update_row(prefix, one, %{pair_id: two.id}),
         {:ok, _} <- update_row(prefix, two, %{pair_id: one.id}) do
      :ok
    end
  end

  defp link(_prefix, _days), do: :ok

  defp apply_changes(prefix, day, changes, opts) do
    # The old values of every row the correction can touch: the day itself and the other half of a
    # swap (the change log of a row carries its own old values, D7).
    before = [view(day_row(day)) | Enum.map(pair_rows(prefix, day), &view(day_row(&1)))]

    # One transaction: a refused correction leaves the row as it was and writes no change-log
    # line (D7, D8).
    Repo.transaction(fn ->
      with {:ok, moved} <- move_day(prefix, day, changes),
           {:ok, renamed} <- rename_and_kind(prefix, moved, changes),
           {:ok, pair} <- move_pair(prefix, renamed, changes),
           {:ok, fresh} <- fetch(prefix, renamed.id),
           {:ok, rows} <- changed_rows(fresh, pair),
           :ok <- audit_days(prefix, rows, "hr_calendar_day.changed", before, opts),
           {:ok, view} <- read(prefix, fresh.id) do
        view
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  # The rows a correction changed: the day itself and, when the correction moved the other half of
  # a swap, that half too (D3, D7: every write of a day writes its change-log line).
  defp changed_rows(day, nil), do: {:ok, [day]}
  defp changed_rows(day, pair), do: {:ok, [day, pair]}

  defp move_day(prefix, day, changes) do
    case Map.get(changes, :date) do
      nil ->
        {:ok, day}

      date ->
        with :ok <- check_year_of(prefix, day.year_id, date, "date"),
             :ok <- no_day(prefix, day.year_id, date) do
          update_row(prefix, day, %{date: date})
        end
    end
  end

  defp rename_and_kind(prefix, day, changes) do
    attrs =
      %{}
      |> maybe_put(:name, Map.get(changes, :name))
      |> maybe_put(:kind, Map.get(changes, :kind) && Atom.to_string(Map.get(changes, :kind)))

    if attrs == %{} do
      {:ok, day}
    else
      update_row(prefix, day, attrs)
    end
  end

  defp maybe_put(attrs, _key, nil), do: attrs
  defp maybe_put(attrs, key, value), do: Map.put(attrs, key, value)

  # The other half of a swap moves with the day (D3). It answers the row it moved, so the change
  # log carries a line for that half too (D7).
  defp move_pair(prefix, day, changes) do
    case Map.get(changes, :second_date) do
      nil ->
        {:ok, nil}

      date ->
        case pair_rows(prefix, day) do
          [] ->
            {:error, :calendar_transfer_dates_required}

          [pair | _] ->
            with :ok <- check_year_of(prefix, pair.year_id, date, "second_date"),
                 :ok <- check_dates_differ(day, pair, date),
                 :ok <- no_day(prefix, pair.year_id, date),
                 {:ok, moved} <- update_row(prefix, pair, %{date: date}) do
              {:ok, moved}
            end
        end
    end
  end

  # The two dates of a swap must differ (D3): the correction of a swap answers the same code as
  # the create of one (`calendar_transfer_same_date`), not the code of a date that is taken.
  defp check_dates_differ(day, pair, date) do
    if Date.compare(day.date, date) == :eq or Date.compare(pair.date, date) == :eq do
      {:error, :calendar_transfer_same_date}
    else
      :ok
    end
  end

  defp cancel_rows(prefix, rows, opts) do
    actor = Map.get(opts, :actor_id)

    Enum.reduce_while(rows, {:ok, []}, fn row, {:ok, acc} ->
      case update_row(prefix, row, %{state: "cancelled", changed_by: actor}) do
        {:ok, row} -> {:cont, {:ok, acc ++ [row]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp delete_rows(prefix, rows) do
    Enum.reduce_while(rows, {:ok, []}, fn row, {:ok, acc} ->
      case Repo.delete(row, prefix: prefix) do
        {:ok, row} -> {:cont, {:ok, acc ++ [row]}}
        {:error, _changeset} -> {:halt, {:error, :calendar_day_in_use}}
      end
    end)
  end

  defp update_row(prefix, row, attrs) do
    case row |> Ecto.Changeset.change(attrs) |> Repo.update(prefix: prefix) do
      {:ok, row} -> {:ok, row}
      {:error, _changeset} -> {:error, :calendar_day_exists}
    end
  end

  # -- the change log ---------------------------------------------------------------------------

  # One line of the change log of a day: the action, the moment, the readable name of the actor
  # (never a raw id) and the old and the new values of the day. An actor that is not a known user
  # (a system write) carries no name and no id.
  defp line(entry, names) do
    %{
      "action" => entry.action,
      "timestamp" => entry.timestamp && DateTime.to_iso8601(entry.timestamp),
      "actor_name" => Map.get(names, entry.actor_id),
      "before_state" => entry.before_state,
      "after_state" => entry.after_state
    }
  end

  # The readable names of the actors of the lines (the display name else the username, never a raw
  # id): one query for the whole page.
  defp actor_names(entries, prefix) do
    ids =
      entries
      |> Enum.map(& &1.actor_id)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    Audit.user_names(ids, prefix)
  end

  # INV-8: Audit raises on a database failure; the rescue turns it into a refusal.
  defp audit_days(prefix, rows, action, before, opts) do
    actor = Map.get(opts, :actor_id)

    Enum.reduce_while(rows, :ok, fn row, :ok ->
      entry = %{
        actor_id: actor,
        action: action,
        resource_type: "hr_calendar_day",
        resource_id: row.id,
        before_state: before_state(before, row),
        after_state: %{
          "date" => Date.to_iso8601(row.date),
          "kind" => row.kind,
          "state" => row.state
        }
      }

      case Audit.insert_entry(Repo, entry, prefix) do
        {:ok, _} -> {:cont, :ok}
        {:error, _} -> {:halt, {:error, :audit_failed}}
      end
    end)
  rescue
    error ->
      Logger.warning("the change log of the working calendar failed: #{Exception.message(error)}")

      {:error, :audit_failed}
  end

  # The old values of the row: the same three fields as the new ones (the audit chain carries the
  # field names and the values of a day, which are no personal data). The old values of every row
  # the write touched are read by the id of the row.
  defp before_state(before, row) when is_list(before) do
    case Enum.find(before, fn old -> old["id"] == row.id end) do
      nil -> nil
      old -> %{"date" => old["date"], "kind" => old["kind"], "state" => old["state"]}
    end
  end

  defp before_state(_before, _row), do: nil

  defp audit_year(prefix, year_row, source, opts) do
    actor = Map.get(opts, :actor_id)

    entry = %{
      actor_id: actor,
      action: "hr_calendar_year.taken_over",
      resource_type: "hr_calendar_year",
      resource_id: year_row.id,
      before_state: nil,
      after_state: %{"year" => year_row.year, "source" => source}
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :audit_failed}
    end
  rescue
    _ -> {:error, :audit_failed}
  end

  # -- checks -----------------------------------------------------------------------------------

  defp check_keys(attrs, allowed) do
    case Enum.find(Map.keys(attrs), &(&1 not in allowed)) do
      nil -> :ok
      key when is_binary(key) -> {:error, {:field_not_allowed, key}}
      _ -> {:error, {:field_invalid, "body"}}
    end
  end

  # The byte bound comes first: the value is a request value and no per-character work may run
  # before it (SF-01). The field is the one the body carries, so a refused value points the form
  # at the field the officer filled in (the second date of a swap is `second_date`).
  defp check_date(value, field) when is_binary(value) and byte_size(value) <= 10 do
    case Date.from_iso8601(value) do
      {:ok, date} -> {:ok, date}
      _ -> {:error, {:field_invalid, field}}
    end
  end

  defp check_date(_value, field), do: {:error, {:field_invalid, field}}

  defp check_kind(value) when is_binary(value) and byte_size(value) <= 32 do
    case Map.fetch(@kind_atoms, value) do
      {:ok, kind} -> {:ok, kind}
      :error -> {:error, :calendar_kind_unknown}
    end
  end

  defp check_kind(_value), do: {:error, :calendar_kind_unknown}

  defp check_name(value) when is_binary(value) do
    cond do
      byte_size(value) > @name_max * 4 -> {:error, :calendar_name_too_long}
      String.length(value) > @name_max -> {:error, :calendar_name_too_long}
      String.trim(value) == "" -> {:error, :calendar_name_required}
      true -> {:ok, value}
    end
  end

  defp check_name(_value), do: {:error, :calendar_name_required}

  defp check_year(value) when is_integer(value), do: check_year(Integer.to_string(value))

  defp check_year(value) when is_binary(value) and byte_size(value) <= 4 do
    case Integer.parse(value) do
      {year, ""} when year >= @year_min and year <= @year_max -> {:ok, year}
      _ -> {:error, {:field_invalid, "year"}}
    end
  end

  defp check_year(_value), do: {:error, {:field_invalid, "year"}}

  # The second half of a swap (D3). A substitute day off stands alone: no second date, one row.
  defp check_second(attrs, kind, date) do
    second_date = Map.get(attrs, "second_date")
    second_kind = Map.get(attrs, "second_kind")

    case {second_date, second_kind} do
      {nil, nil} ->
        {:ok, []}

      {nil, _kind} ->
        {:error, :calendar_transfer_dates_required}

      {other, _kind} when is_binary(other) ->
        if other == Date.to_iso8601(date) do
          {:error, :calendar_transfer_same_date}
        else
          with {:ok, other_date} <- check_date(other, "second_date"),
               :ok <- check_same_year(date, other_date),
               {:ok, other_kind} <- partner_kind(kind, second_kind),
               :ok <- check_pair(kind, other_kind) do
            {:ok, [%{date: other_date, kind: other_kind}]}
          end
        end

      _other ->
        {:error, {:field_invalid, "second_date"}}
    end
  end

  # The kind of the other half of a swap: the day that becomes a day off and the weekend day that
  # is worked instead.
  defp partner_kind(kind, nil) do
    case kind do
      :day_off_moved -> {:ok, :worked_instead}
      :worked_instead -> {:ok, :day_off_moved}
      _other -> {:error, :calendar_kind_unknown}
    end
  end

  defp partner_kind(_kind, value), do: check_kind(value)

  defp check_pair(kind, other_kind) do
    if {kind, other_kind} in [
         {:day_off_moved, :worked_instead},
         {:worked_instead, :day_off_moved}
       ] do
      :ok
    else
      {:error, :calendar_kind_unknown}
    end
  end

  # The year of a day is the year of its list (section 5.3): the two dates of a swap belong to
  # the same year, and a date of another year is refused instead of being stored under the year
  # row of another year (where the readers of that year would not find it).
  defp check_same_year(date, other_date) do
    if date.year == other_date.year do
      :ok
    else
      {:error, {:field_invalid, "second_date"}}
    end
  end

  defp check_year_of(prefix, year_id, date, field) do
    case Repo.get(Year, year_id, prefix: prefix) do
      nil ->
        {:error, {:field_invalid, field}}

      year_row ->
        if date.year == year_row.year do
          :ok
        else
          {:error, {:field_invalid, field}}
        end
    end
  end

  defp check_changes(attrs, _day) do
    Enum.reduce_while([date: "date", kind: "kind", name: "name"], {:ok, %{}}, fn {key, field},
                                                                                 {:ok, acc} ->
      case check_change(key, Map.get(attrs, field)) do
        {:ok, nil} -> {:cont, {:ok, acc}}
        {:ok, value} -> {:cont, {:ok, Map.put(acc, key, value)}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, changes} ->
        case Map.get(attrs, "second_date") do
          nil ->
            {:ok, Map.put(changes, :second_date, nil)}

          value ->
            with {:ok, date} <- check_date(value, "second_date"),
                 do: {:ok, Map.put(changes, :second_date, date)}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp check_change(:date, nil), do: {:ok, nil}
  defp check_change(:date, value), do: check_date(value, "date")
  defp check_change(:kind, nil), do: {:ok, nil}
  defp check_change(:kind, value), do: check_kind(value)
  defp check_change(:name, nil), do: {:ok, nil}
  defp check_change(:name, value), do: check_name(value)

  defp check_active(day) do
    if day.state == "cancelled", do: {:error, :calendar_day_cancelled}, else: :ok
  end

  # The delete of a row of a year with a closed timesheet month is refused: the closed sheet was
  # computed from that day (D5). It is a READ of the timesheet's state, not an effect on it.
  defp check_not_in_use(prefix, year_id) do
    closed? =
      case Repo.get(Year, year_id, prefix: prefix) do
        nil ->
          false

        year_row ->
          Repo.exists?(
            from(r in Latest,
              where:
                r.entity_type == "hr_timesheet_month" and not r.deleted and
                  fragment("?->>'state' = ?", r.field_values, "closed") and
                  fragment("?->>'year' = ?", r.field_values, ^Integer.to_string(year_row.year))
            ),
            prefix: prefix
          )
      end

    if closed?, do: {:error, :calendar_day_in_use}, else: :ok
  end

  # -- the rows ---------------------------------------------------------------------------------

  defp fetch(prefix, id) do
    case cast_uuid(id) do
      {:ok, id} ->
        case Repo.get(Day, id, prefix: prefix) do
          nil -> {:error, :not_found}
          day -> {:ok, day}
        end

      :error ->
        {:error, :not_found}
    end
  end

  defp pair_rows(prefix, day) do
    case day.pair_id && cast_uuid(day.pair_id) do
      {:ok, id} ->
        case Repo.get(Day, id, prefix: prefix) do
          nil -> []
          pair -> [pair]
        end

      _other ->
        []
    end
  end

  defp year_row(prefix, year) do
    Repo.one(from(y in Year, where: y.year == ^year), prefix: prefix)
  end

  defp own_rows(prefix, year) do
    case year_row(prefix, year) do
      nil ->
        []

      year_row ->
        Repo.all(from(d in Day, where: d.year_id == ^year_row.id, order_by: d.date),
          prefix: prefix
        )
        |> Enum.map(&day_row/1)
    end
  end

  defp country_rows(prefix, year) do
    country(prefix)
    |> Country.rows(year)
    |> Enum.map(fn row ->
      %{
        id: nil,
        date: row.date,
        kind: row.kind,
        name: row.name,
        state: "active",
        source: "country",
        pair_id: nil,
        changed_by: nil,
        updated_at: nil
      }
    end)
  end

  defp day_row(day) do
    %{
      id: day.id,
      date: day.date,
      kind: Map.fetch!(@kind_atoms, day.kind),
      name: day.name,
      state: day.state,
      source: "company",
      pair_id: day.pair_id,
      changed_by: day.changed_by,
      updated_at: day.updated_at
    }
  end

  defp view(row) do
    %{
      "id" => row.id,
      "date" => Date.to_iso8601(row.date),
      "kind" => Atom.to_string(row.kind),
      "name" => row.name,
      "state" => row.state,
      "source" => row.source,
      "pair_id" => row.pair_id,
      "changed_by" => row.changed_by,
      "updated_at" => row.updated_at
    }
  end

  defp year_view(_prefix, year_row, days) do
    {:ok,
     %{
       "id" => year_row.id,
       "year" => year_row.year,
       "source" => year_row.source,
       "taken_over_at" => year_row.taken_over_at,
       "days" => days
     }}
  end

  # A date carries one row: the officer edits the row that is there (D2).
  defp no_day(prefix, year_id, dates) when is_list(dates) do
    Enum.reduce_while(dates, :ok, fn date, :ok ->
      exists? =
        Repo.exists?(
          from(d in Day, where: d.year_id == ^year_id and d.date == ^date),
          prefix: prefix
        )

      if exists?, do: {:halt, {:error, :calendar_day_exists}}, else: {:cont, :ok}
    end)
  end

  defp no_day(prefix, year_id, date), do: no_day(prefix, year_id, [date])

  defp cast_uuid(value) when is_binary(value) and byte_size(value) <= 36 do
    case Ecto.UUID.cast(value) do
      {:ok, id} -> {:ok, id}
      :error -> :error
    end
  end

  defp cast_uuid(_value), do: :error

  defp tenant_id(prefix) do
    case TenantProvisioning.tenant_id_for_schema_name(prefix) do
      {:ok, tenant_id} -> {:ok, tenant_id}
      _other -> {:error, :not_found}
    end
  end

  # The country of the tenant (its calendar), the default country when it names none.
  defp country(prefix) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, tenant} <- Identity.get_tenant(tenant_id) do
      CountryPack.country_of(tenant.settings)
    else
      _other -> CountryPack.default_country()
    end
  end
end
