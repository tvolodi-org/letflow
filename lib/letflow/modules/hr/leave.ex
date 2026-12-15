defmodule Letflow.Modules.Hr.Leave do
  @moduledoc """
  T-4457 (HR slice H5, build task H5-2; design `docs/bp/hr/h5-vacation.md` sections 1, 2 and 8): the
  leave application (`hr_leave_application`) and the `leave` order of the К series.

  An application is a `draft`, `approved` or `not_needed` (with a reason). A leave order cites a
  done application of its employee (`body.application_id`), copies type and dates from it (each
  may be overridden) and, at approval (`post/2`), STORES `counted_days`, `excluded_holidays` and
  `holidays_setting` (D3). Refusals write nothing and use no number: `:employee_not_working` (R1),
  `:leave_dates_invalid` and `:leave_before_start` (R2), `:leave_days_zero` (R3),
  `:leave_overlap` (R4, approved orders of the same employee), `{:calendar_missing, year}` (R5,
  at approval only; a draft shows it as a warning with the year), `:application_not_done` (R6).

  Warnings, never refusals: `balance_exceeded` (D5, annual leave) and `colleague_on_leave` (A-18).
  The balance here is the accrual from the assignment start minus the counted days of the approved,
  not cancelled annual-leave orders; the movement register, returns and corrections are H5-3.
  The count of a draft is computed on read and never stored. The tenant is the `prefix` only (INV-1).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.CountryPack
  alias Letflow.CountryPack.WorkingCalendar
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Identity
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.Orders
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @application "hr_leave_application"
  @card "hr_employee_card"
  @types ~w(annual_leave unpaid_leave study_leave)
  @dates ~w(leave_type date_from date_to pay_month)
  @create_keys ~w(employee_id application_date not_needed_reason) ++ @dates
  @update_keys ~w(application_date) ++ @dates
  @order_keys ~w(application_id) ++ @dates
  @text_max 500
  # A sanity bound on one leave, so that no span makes the calendar walk unbounded.
  @span_max 366

  # --- the application ------------------------------------------------------------------------

  @doc "A new draft application, or (with `not_needed_reason`) one marked not needed."
  @spec create(String.t(), map(), map()) :: {:ok, map()} | {:error, term()}
  def create(prefix, attrs, %{actor_id: actor}) when is_binary(prefix) and is_map(attrs) do
    state = if Map.has_key?(attrs, "not_needed_reason"), do: "not_needed", else: "draft"
    attrs = canonical_employee(attrs)

    with :ok <- check_keys(attrs, @create_keys),
         :ok <- check_application(prefix, Map.put(attrs, "state", state)),
         {:ok, %{record: record}} <- write(prefix, nil, Map.put(attrs, "state", state), actor) do
      get(prefix, record.record_id)
    end
  end

  @doc "Changes a draft application (the employee stays)."
  @spec update(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def update(prefix, id, attrs, %{actor_id: actor}) when is_binary(prefix) and is_map(attrs) do
    with {:ok, app} <- lookup(prefix, id),
         :ok <- check_keys(attrs, @update_keys),
         :ok <- check_draft(app),
         fv = app |> fields() |> Map.merge(attrs),
         :ok <- check_application(prefix, fv),
         {:ok, _} <- write(prefix, app["record_id"], fv, actor) do
      get(prefix, id)
    end
  end

  @doc "Approves a draft: every rule is checked again and the count is stored."
  @spec approve(String.t(), term(), map()) :: {:ok, map()} | {:error, term()}
  def approve(prefix, id, %{actor_id: actor}) when is_binary(prefix) do
    Repo.transaction(fn ->
      with {:ok, app} <- lookup(prefix, id),
           :ok <- lock(prefix, app["record_id"]),
           {:ok, app} <- lookup(prefix, id),
           :ok <- check_draft(app),
           :ok <- check_application(prefix, fields(app)),
           {:ok, count} <- count(prefix, app),
           fv = app |> fields() |> Map.merge(stored(count)) |> Map.put("state", "approved"),
           {:ok, _} <- write(prefix, app["record_id"], fv, actor),
           {:ok, view} <- get(prefix, id) do
        view
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc "Deletes a draft application; the delete event stays in the record history."
  @spec delete(String.t(), term(), map()) :: :ok | {:error, term()}
  def delete(prefix, id, %{actor_id: actor}) when is_binary(prefix) do
    fn ->
      with {:ok, app} <- lookup(prefix, id),
           :ok <- lock(prefix, app["record_id"]),
           {:ok, app} <- lookup(prefix, id),
           :ok <- check_draft(app),
           {:ok, _} <- remove(prefix, app["record_id"], actor) do
        :ok
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end
    |> Repo.transaction()
    |> case do
      {:ok, :ok} -> :ok
      {:error, _} = err -> err
    end
  end

  @doc "The application `id` with, for a draft, its count, the balance and the warnings."
  @spec get(String.t(), term()) :: {:ok, map()} | {:error, :not_found}
  def get(prefix, id) do
    with {:ok, app} <- lookup(prefix, id) do
      {:ok, preview(prefix, app, app, app["employee_id"], app["application_date"], nil)}
    end
  end

  # --- the leave order ------------------------------------------------------------------------

  @doc "Fills the body of a leave order draft from its application and checks R1 to R4 and R6."
  @spec expand(String.t(), map()) :: {:ok, map()} | {:error, term()}
  def expand(prefix, %{"body" => %{"application_id" => app_id} = body, "employees" => [emp]} = fv) do
    emp = canonical_id(emp)

    with :ok <- check_keys(body, @order_keys),
         {:ok, app} <- done_application(prefix, app_id, emp),
         body = app |> Map.take(@dates) |> Map.merge(body),
         body = tidy(body),
         :ok <- check_leave(prefix, emp, body, nil) do
      {:ok, Map.merge(fv, %{"employees" => [emp], "body" => body})}
    end
  end

  def expand(_prefix, _fv), do: {:error, :application_not_done}

  @doc """
  The posting of a leave order, inside the approve transaction: the employee's card is locked (two
  approvals of overlapping drafts run one after the other), the rules are checked again and the
  count is stored on the order (D3).
  """
  @spec post(map(), map()) :: :ok | {:error, term()}
  def post(%{"employees" => [emp], "body" => body} = order, %{prefix: prefix, actor_id: actor}) do
    with :ok <- lock(prefix, emp),
         :ok <- check_leave(prefix, emp, body, order["record_id"]),
         {:ok, count} <- count(prefix, body),
         {:ok, _} <-
           Orders.set_state(prefix, order, %{"body" => Map.merge(body, stored(count))}, actor) do
      :ok
    end
  end

  @doc "A draft leave order with its count, balance and warnings; any other order unchanged."
  @spec order_view(String.t(), map()) :: map()
  def order_view(prefix, %{"kind" => "leave", "state" => "draft", "employees" => [emp]} = order),
    do: preview(prefix, order, order["body"], emp, order["order_date"], order["record_id"])

  def order_view(_prefix, order), do: order

  # --- rules ----------------------------------------------------------------------------------

  defp check_application(prefix, %{"state" => "not_needed"} = fv) do
    with :ok <- check_keys(fv, ~w(employee_id application_date not_needed_reason state)),
         :ok <- check_text(fv, "not_needed_reason", true),
         {:ok, _} <- date(fv, "application_date"),
         do: check_working(prefix, fv["employee_id"])
  end

  defp check_application(prefix, fv) do
    with {:ok, _} <- date(fv, "application_date"),
         do: check_leave(prefix, fv["employee_id"], fv, nil)
  end

  # R1 to R4 (and the calendar is not asked for here: R5 refuses at approval only).
  defp check_leave(prefix, emp, leave, own_order) do
    with :ok <- check_working(prefix, emp),
         :ok <- check_type(leave["leave_type"]),
         :ok <- check_text(leave, "pay_month", false),
         {:ok, from} <- date(leave, "date_from"),
         {:ok, to} <- date(leave, "date_to"),
         :ok <- check_span(prefix, emp, from, to),
         :ok <- check_zero(prefix, leave) do
      if Repo.exists?(overlaps(emp, leave, own_order, true), prefix: prefix),
        do: {:error, :leave_overlap},
        else: :ok
    end
  end

  defp check_working(prefix, emp) do
    case ReadApi.lookup(prefix, emp, [@card]) do
      {:ok, %{"status" => "working"}} -> :ok
      {:ok, _} -> {:error, :employee_not_working}
      _ -> {:error, :employees_invalid}
    end
  end

  defp check_type(type) when type in @types, do: :ok
  defp check_type(_), do: {:error, {:field_invalid, "leave_type"}}

  defp check_span(prefix, emp, from, to) do
    start = assignment_start(prefix, emp)

    cond do
      Date.diff(to, from) < 0 or Date.diff(to, from) >= @span_max ->
        {:error, :leave_dates_invalid}

      start && Date.compare(from, start) == :lt ->
        {:error, :leave_before_start}

      true ->
        :ok
    end
  end

  defp check_zero(prefix, leave) do
    case count(prefix, leave) do
      {:ok, %{days: 0}} -> {:error, :leave_days_zero}
      _ -> :ok
    end
  end

  defp check_text(map, key, required?) do
    case map[key] do
      nil when not required? ->
        :ok

      v when is_binary(v) and byte_size(v) <= @text_max ->
        if String.trim(v) == "" or String.contains?(v, <<0>>),
          do: {:error, {:field_invalid, key}},
          else: :ok

      _ ->
        {:error, {:field_invalid, key}}
    end
  end

  defp date(map, key) do
    with v when is_binary(v) and byte_size(v) <= 10 <- map[key],
         {:ok, date} <- Date.from_iso8601(v) do
      {:ok, date}
    else
      _ -> {:error, {:field_invalid, key}}
    end
  end

  defp check_keys(map, allowed) do
    case Enum.find(Map.keys(map), &(&1 not in allowed)) do
      nil -> :ok
      key -> {:error, {:field_not_allowed, to_string(key)}}
    end
  end

  defp check_draft(%{"state" => "draft"}), do: :ok
  defp check_draft(_), do: {:error, :application_not_draft}

  defp done_application(prefix, id, emp) do
    case lookup(prefix, id) do
      {:ok, %{"employee_id" => ^emp, "state" => s} = app} when s in ~w(approved not_needed) ->
        {:ok, app}

      _ ->
        {:error, :application_not_done}
    end
  end

  # --- the count, the balance, the warnings ---------------------------------------------------

  defp count(prefix, leave) do
    with {:ok, from} <- date(leave, "date_from"),
         {:ok, to} <- date(leave, "date_to") do
      settings = settings(prefix)
      country = CountryPack.country_of(settings)

      case WorkingCalendar.leave_days(country, from, to, settings["leave.public_holidays"]) do
        {:error, :calendar_missing} ->
          year = Enum.find(from.year..to.year, &(not WorkingCalendar.covers?(country, &1)))
          {:error, {:calendar_missing, year}}

        result ->
          result
      end
    end
  end

  defp stored(count) do
    %{
      "counted_days" => count.days,
      "excluded_holidays" => length(count.excluded),
      "holidays_setting" => count.setting
    }
  end

  defp preview(prefix, %{"state" => "draft"} = doc, leave, emp, as_of, own_order) do
    balance = balance(prefix, emp, as_of)

    {count, warnings} =
      case count(prefix, leave) do
        {:ok, c} ->
          {c, balance_warning(leave, c, balance)}

        {:error, {:calendar_missing, year}} ->
          {nil, [%{"code" => "calendar_missing", "year" => year}]}

        {:error, _} ->
          {nil, []}
      end

    colleague =
      if Repo.exists?(overlaps(emp, leave, own_order, false), prefix: prefix),
        do: [%{"code" => "colleague_on_leave"}],
        else: []

    Map.merge(doc, %{
      "count" =>
        count && %{"days" => count.days, "excluded" => count.excluded, "setting" => count.setting},
      "balance" => balance && Decimal.to_string(balance, :normal),
      "warnings" => warnings ++ colleague
    })
  end

  defp preview(_prefix, doc, _leave, _emp, _as_of, _own), do: doc

  defp balance_warning(%{"leave_type" => "annual_leave"}, %{days: days}, %Decimal{} = balance) do
    excess = Decimal.sub(days, balance)

    if Decimal.compare(excess, 0) == :gt,
      do: [%{"code" => "balance_exceeded", "excess" => Decimal.to_string(excess, :normal)}],
      else: []
  end

  defp balance_warning(_leave, _count, _balance), do: []

  # Earned: days per year / 12 for each full month from the assignment start to `as_of`, two
  # decimals (D4). `nil` without an assignment (nothing to accrue from).
  defp balance(prefix, emp, as_of) do
    with %Date{} = start <- assignment_start(prefix, emp),
         {:ok, date} <- date(%{"d" => as_of}, "d") do
      full = (date.year - start.year) * 12 + date.month - start.month

      months =
        if date.day < start.day and date != Date.end_of_month(date), do: full - 1, else: full

      taken =
        from(r in Latest,
          where:
            r.entity_type == "hr_order" and not r.deleted and
              fragment("?->>'kind' = 'leave'", r.field_values) and
              fragment("?->>'state' in ('approved', 'printed', 'closed')", r.field_values) and
              fragment("?->'body'->>'leave_type' = 'annual_leave'", r.field_values) and
              fragment("?->'employees' @> ?::jsonb", r.field_values, ^[emp]),
          select:
            fragment(
              "coalesce(sum((?->'body'->>'counted_days')::int), 0)::int",
              r.field_values
            )
        )
        |> Repo.one(prefix: prefix)

      days_per_year(prefix)
      |> Decimal.mult(max(months, 0))
      |> Decimal.div(12)
      |> Decimal.round(2)
      |> Decimal.sub(taken)
    else
      _ -> nil
    end
  end

  defp days_per_year(prefix) do
    settings = settings(prefix)

    days =
      case settings["leave.days_per_year"] do
        d when is_integer(d) ->
          d

        _ ->
          case CountryPack.leave_minimum(CountryPack.country_of(settings), "annual") do
            %{days: d} -> d
            _ -> 0
          end
      end

    Decimal.new(days)
  end

  defp settings(prefix) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, %{settings: %{} = settings}} <- Identity.get_tenant(tenant_id) do
      settings
    else
      _ -> %{}
    end
  end

  defp assignment_start(prefix, emp) when is_binary(emp) do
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

  defp assignment_start(_prefix, _emp), do: nil

  # Approved, not cancelled leave orders that touch the span: of `emp` (`own?`) or of others.
  defp overlaps(emp, leave, own_order, own?) do
    from = to_string(leave["date_from"])
    to = to_string(leave["date_to"])
    own_order = own_order || "00000000-0000-0000-0000-000000000000"

    query =
      from(r in Latest,
        where:
          r.entity_type == "hr_order" and not r.deleted and r.record_id != ^own_order and
            fragment("?->>'kind' = 'leave'", r.field_values) and
            fragment("?->>'state' in ('approved', 'printed', 'closed')", r.field_values) and
            fragment("?->'body'->>'date_from' <= ?", r.field_values, ^to) and
            fragment("?->'body'->>'date_to' >= ?", r.field_values, ^from)
      )

    if own?,
      do: from(r in query, where: fragment("?->'employees' @> ?::jsonb", r.field_values, ^[emp])),
      else:
        from(r in query,
          where: not fragment("?->'employees' @> ?::jsonb", r.field_values, ^[emp])
        )
  end

  # --- reads and writes -----------------------------------------------------------------------

  defp lookup(prefix, id), do: ReadApi.lookup(prefix, id, [@application])

  defp fields(app), do: Map.drop(app, ["record_id", "entity_type"])

  # What is stored: no null values (the entity fields are typed, `null` clears an optional one) and
  # a pay month on annual leave only.
  defp tidy(fv) do
    fv = Map.reject(fv, fn {_, v} -> is_nil(v) end)
    if fv["leave_type"] == "annual_leave", do: fv, else: Map.delete(fv, "pay_month")
  end

  # The rules compare ids as stored text, so an employee id is stored in its canonical form.
  defp canonical_employee(%{"employee_id" => id} = attrs),
    do: %{attrs | "employee_id" => canonical_id(id)}

  defp canonical_employee(attrs), do: attrs

  # Anything that is not a UUID stays as sent and is refused by the employee check.
  defp canonical_id(id) do
    case Ecto.UUID.cast(id) do
      {:ok, canonical} -> canonical
      :error -> id
    end
  end

  defp lock(prefix, record_id) do
    q =
      from(r in Latest, where: r.record_id == ^record_id, lock: "FOR UPDATE", select: r.record_id)

    if Repo.one(q, prefix: prefix), do: :ok, else: {:error, :not_found}
  end

  defp write(prefix, nil, fv, actor) do
    attrs = %{
      entity_type: @application,
      field_values: tidy(fv),
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    Records.create_record(attrs, prefix, owner())
  end

  defp write(prefix, id, fv, actor) do
    attrs = %{
      entity_type: @application,
      record_id: id,
      field_values: tidy(fv),
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    Records.update_record(attrs, prefix, owner())
  end

  defp remove(prefix, id, actor) do
    attrs = %{
      entity_type: @application,
      record_id: id,
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    Records.delete_record(attrs, prefix, owner())
  end

  defp owner, do: ManagedTypes.owner_for!(Hr)
end
