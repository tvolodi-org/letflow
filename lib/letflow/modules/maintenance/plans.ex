defmodule Letflow.Modules.Maintenance.Plans do
  @moduledoc """
  M-7 B (REQ-916, BP-MAINTENANCE-26, owner D-269/D-244/D-243): the period-plan engine of module
  `maintenance`, without the daily sweep (that is M-7 C, BP-MAINTENANCE-27).

  `run/2` turns the due dates of every active class plan into ONE preventive order per due period
  (`Letflow.Modules.Maintenance.Orders.create/3`, `type` preventive, `planned_date`, `plan_id` = the
  class id). The pure arithmetic is `Letflow.Modules.Maintenance.Combine.pending/3`; the company
  `combine_mode` decides whether the longer work absorbs the shorter or they add up. Rules:

  - the arithmetic covers `start..today + horizon`; per work only dates after its frontier (the last
    date already made, read from `maintenance_plan_due`) count;
  - last-period rule (D-244 b): after any stop only the LAST past date of a work is made; the missed
    ones are skipped and named in ONE `maintenance_plan.periods_skipped` audit entry;
  - caps (settings `plan_cap_per_class`, `plan_cap_per_run`): fair across classes (rank inside the
    class first, then date); an entry over a cap is not written, the next run computes it again;
  - one entry = one order. The order key is a bounded hash of card, class, lead work and date, so a
    retry or a parallel run replays the SAME order; the unique key of `maintenance_plan_due`
    (card, class, work, date) arbitrates the bookkeeping rows. No transaction surrounds the order call
    (the replay path of `Orders` cannot survive one); a crash between the order and the rows is
    repaired by the next run (same key, same order);
  - a card an order refuses (no org unit, inactive) fails alone and is named in the result (INV-8).

  `set_status/4` pauses, resumes (no catch-up: the dates of the pause are neither made nor reported)
  and ends a class plan; an ended plan is never deleted and cannot be resumed.

  The tenant is `prefix` from the token (INV-1). Not a register or ledger posting (D-225): the due
  rows are the plan's own bookkeeping. The rule of thumb (D-223): this is a function behind a planner
  action; each order it makes is the existing business process with its humans.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.EventStore.IdempotencyRecord
  alias Letflow.Identity
  alias Letflow.Identity.TenantTimezone
  alias Letflow.Modules.Maintenance.Combine
  alias Letflow.Modules.Maintenance.Orders
  alias Letflow.Modules.Maintenance.Settings
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @class_type "maintenance_class"
  @link_type "maintenance_card_class"
  @due_type "maintenance_plan_due"
  @statuses ~w(active paused ended)
  @max_description 2000
  @max_listed 100
  @max_failed 20

  # --- the engine -------------------------------------------------------------------------------

  @doc """
  Runs the plans of the tenant once. `opts`: `:actor_id` (required), `:activator`, `:actor_roles`
  (passed to `Orders.create/3`), `:today` (a `Date`, only tests pass it).

  M-7 C (the daily sweep) adds three OPTIONAL keys; the manual route passes none of them and keeps
  today's behaviour: `:actor_kind` (`"system"` writes the audit rows with no actor, decision 0094 (d)),
  `:trigger` (`"sweep"`; absent reads `"manual"`, written into the run summary) and `:budget`
  (`%{limit: n, used_by_class: %{class_id => n}}`: what the day's earlier batches already made, so the
  caps hold per tenant day across batches).
  """
  @spec run(String.t(), map()) :: {:ok, map()}
  def run(prefix, opts) when is_binary(prefix) and is_map(opts) do
    actor = Map.fetch!(opts, :actor_id)
    kind = Map.get(opts, :actor_kind)
    today = Map.get(opts, :today) || today(prefix)
    settings = Settings.plan_settings(prefix)
    until = Date.shift(today, day: settings.horizon_days)

    classes = active_classes(prefix)
    links = links_of(prefix, Map.keys(classes))
    frontier = frontier(prefix)

    ctx = %{today: today, until: until, mode: settings.combine_mode, frontier: frontier}

    candidates =
      Enum.flat_map(links, fn link ->
        class = Map.fetch!(classes, link.field_values["class_id"])
        card_entries(link, class, ctx)
      end)

    {selected, waiting, held} = select(candidates, settings, Map.get(opts, :budget))

    {results, cards} =
      Enum.map_reduce(selected, %{}, fn cand, cards ->
        {card, cards} = card_of(prefix, cand.card_id, cards)
        {make(prefix, cand, card, opts), cards}
      end)

    _ = cards

    summary =
      results
      |> summarize(length(waiting), today, until, settings.combine_mode)
      |> Map.put("trigger", Map.get(opts, :trigger, "manual"))
      |> put_held(opts, length(held))

    audit_run(prefix, actor, kind, summary)
    {:ok, summary}
  end

  @doc """
  M-7 C: does the tenant have anything to sweep -- an active class plan AND a linked card? Two bound
  reads; a tenant without a plan is skipped and writes nothing.
  """
  @spec planned?(String.t()) :: boolean()
  def planned?(prefix) when is_binary(prefix) do
    classes = active_classes(prefix)

    classes != %{} and links_of(prefix, Map.keys(classes)) != []
  rescue
    _ -> false
  end

  @doc "M-7 C: the per-tenant-day cap of orders (`plan_cap_per_run`)."
  @spec cap_per_run(String.t()) :: pos_integer()
  def cap_per_run(prefix) when is_binary(prefix), do: Settings.plan_settings(prefix).cap_per_run

  @doc """
  M-7 C: today's state of the sweep for the tenant day `today` in `zone`: `used_by_class` (lead due rows
  made today, one per order, by anybody), `used_total`, and `done?` (the newest system run of today left
  nothing waiting, or the per-tenant cap is reached). Fails closed: unreadable state reads as done.
  """
  @spec sweep_day(String.t(), Date.t(), String.t()) :: map()
  def sweep_day(prefix, %Date{} = today, zone) when is_binary(prefix) and is_binary(zone) do
    {:ok, day_start} = TenantTimezone.start_of_next_day(Date.add(today, -1), zone)

    used_by_class =
      from(l in Latest,
        where:
          l.entity_type == @due_type and not l.deleted and l.inserted_at >= ^day_start and
            fragment("?->>'role' = 'lead'", l.field_values),
        group_by: fragment("?->>'plan_id'", l.field_values),
        select: {fragment("?->>'plan_id'", l.field_values), count(l.record_id)}
      )
      |> Repo.all(prefix: prefix)
      |> Map.new()

    used_total = used_by_class |> Map.values() |> Enum.sum()
    iso = Date.to_iso8601(today)

    last =
      from(a in Audit.Entry,
        where:
          a.action == "maintenance_plan.run" and a.actor_kind == "system" and
            fragment("?->>'run_on' = ?", a.after_state, ^iso),
        order_by: [desc: a.timestamp],
        limit: 1,
        select: fragment("coalesce(?->>'held', ?->>'waiting')", a.after_state, a.after_state)
      )
      |> Repo.one(prefix: prefix)

    cap = Settings.plan_settings(prefix).cap_per_run

    %{
      done?: last == "0" or used_total >= cap,
      used_total: used_total,
      used_by_class: used_by_class
    }
  rescue
    _ -> %{done?: true, used_total: 0, used_by_class: %{}}
  end

  @doc "The order key of one entry (bounded, deterministic): a retry replays the same order."
  @spec order_key(String.t(), String.t(), String.t(), String.t()) :: String.t()
  def order_key(card_id, class_id, lead_key, date) do
    hash =
      :crypto.hash(:sha256, Enum.join([card_id, class_id, lead_key, date], "|"))
      |> Base.encode16(case: :lower)
      |> binary_part(0, 32)

    "maintenance-plan:" <> hash
  end

  defp active_classes(prefix) do
    from(l in Latest, where: l.entity_type == @class_type and not l.deleted)
    |> Repo.all(prefix: prefix)
    |> Enum.filter(fn %Latest{field_values: fv} ->
      fv["active"] == true and Map.get(fv, "plan_status", "active") == "active"
    end)
    |> Map.new(&{&1.record_id, &1})
  rescue
    _ -> %{}
  end

  defp links_of(_prefix, []), do: []

  defp links_of(prefix, class_ids) do
    from(l in Latest,
      where:
        l.entity_type == @link_type and not l.deleted and
          fragment("?->>'class_id' = ANY(?)", l.field_values, ^class_ids)
    )
    |> Repo.all(prefix: prefix)
  rescue
    _ -> []
  end

  # The last date made per {card, class, work}: one aggregate read (INV-7: no interpolation).
  defp frontier(prefix) do
    from(l in Latest,
      where: l.entity_type == @due_type and not l.deleted,
      group_by: [
        fragment("?->>'asset_card_id'", l.field_values),
        fragment("?->>'plan_id'", l.field_values),
        fragment("?->>'work_key'", l.field_values)
      ],
      select: {
        fragment("?->>'asset_card_id'", l.field_values),
        fragment("?->>'plan_id'", l.field_values),
        fragment("?->>'work_key'", l.field_values),
        max(fragment("?->>'due_date'", l.field_values))
      }
    )
    |> Repo.all(prefix: prefix)
    |> Enum.reduce(%{}, fn {card, plan, work, max_date}, acc ->
      case Date.from_iso8601(max_date || "") do
        {:ok, date} -> Map.put(acc, {card, plan, work}, date)
        _ -> acc
      end
    end)
  rescue
    _ -> %{}
  end

  defp card_entries(%Latest{field_values: lfv}, %Latest{} = class, ctx) do
    card_id = lfv["asset_card_id"]

    with true <- is_binary(card_id),
         {:ok, anchor} <- Date.from_iso8601(lfv["linked_on"] || "") do
      start = latest(anchor, Date.from_iso8601(class.field_values["plan_resumed_on"] || ""))
      works = Combine.effective_works(class.field_values["work_types"], lfv["exceptions"] || %{})

      frontier =
        Map.new(works, fn w -> {w["key"], ctx.frontier[{card_id, class.record_id, w["key"]}]} end)
        |> Enum.reject(fn {_k, v} -> is_nil(v) end)
        |> Map.new()

      works
      |> Combine.pending(ctx.mode, %{
        anchor: anchor,
        start: start,
        today: ctx.today,
        until: ctx.until,
        frontier: frontier
      })
      |> Enum.with_index()
      |> Enum.map(fn {entry, index} ->
        %{
          card_id: card_id,
          class: class,
          works: works,
          entry: entry,
          index: index
        }
      end)
    else
      _ -> []
    end
  end

  defp latest(date, {:ok, other}), do: if(Date.compare(other, date) == :gt, do: other, else: date)
  defp latest(date, _other), do: date

  # Fair caps: the rank inside the class first, then date, class code, card, work.
  defp select(candidates, settings, budget) do
    used = if is_map(budget), do: Map.get(budget, :used_by_class, %{}), else: %{}

    per_run =
      if is_map(budget),
        do: min(settings.cap_per_run, Map.get(budget, :limit, settings.cap_per_run)),
        else: settings.cap_per_run

    ranked =
      candidates
      |> Enum.group_by(& &1.class.record_id)
      |> Enum.flat_map(fn {_class, list} ->
        list
        |> Enum.sort_by(&{&1.entry["date"], &1.card_id, &1.index})
        |> Enum.with_index()
        |> Enum.map(fn {cand, rank} -> Map.put(cand, :rank, rank) end)
      end)

    {within, over} =
      Enum.split_with(ranked, fn cand ->
        left = max(settings.cap_per_class - Map.get(used, cand.class.record_id, 0), 0)
        cand.rank < left
      end)

    ordered =
      Enum.sort_by(
        within,
        &{&1.rank, &1.entry["date"], &1.class.field_values["code"], &1.card_id,
         &1.entry["work_key"]}
      )

    {selected, held} = Enum.split(ordered, per_run)
    {selected, held ++ over, held}
  end

  # Only a sweep run (it has a budget) records `held`: the entries the batch limit left for the next
  # tick. Entries over the class cap wait for a later day and do not keep today's sweep open.
  defp put_held(summary, %{budget: _}, held), do: Map.put(summary, "held", held)
  defp put_held(summary, _opts, _held), do: summary

  defp card_of(prefix, card_id, cards) do
    case Map.fetch(cards, card_id) do
      {:ok, card} ->
        {card, cards}

      :error ->
        card =
          case ReadApi.lookup(prefix, card_id, ["assets_card"]) do
            {:ok, card} -> card
            _ -> nil
          end

        {card, Map.put(cards, card_id, card)}
    end
  end

  defp make(_prefix, cand, nil, _opts), do: {:failed, cand, :asset_card_not_found}

  defp make(_prefix, cand, %{"active" => active}, _opts) when active != true,
    do: {:inactive, cand}

  defp make(prefix, cand, _card, opts) do
    %{entry: entry, class: class, card_id: card_id} = cand
    key = order_key(card_id, class.record_id, entry["work_key"], entry["date"])
    existing? = replay?(prefix, key)

    attrs = %{
      "asset_card_id" => card_id,
      "description" => description(entry, cand.works),
      "urgency" => "normal",
      "type" => "preventive",
      "planned_date" => entry["date"]
    }

    order_opts =
      opts
      |> Map.take([:actor_id, :activator, :actor_roles, :actor_kind])
      |> Map.merge(%{plan_id: class.record_id, idempotency_key: key})

    with {:ok, order} <- Orders.create(prefix, attrs, order_opts),
         {:ok, :written} <-
           write_due(prefix, cand, order["id"], opts.actor_id, Map.get(opts, :actor_kind)) do
      {if(existing?, do: :existing, else: :made), cand}
    else
      {:ok, :duplicate} -> {:duplicate, cand}
      {:error, reason} -> {:failed, cand, reason}
    end
  rescue
    error -> {:failed, cand, {:exception, error.__struct__}}
  end

  defp description(entry, works) do
    by_key = Map.new(works, &{&1["key"], &1})
    lead = Map.fetch!(by_key, entry["work_key"])
    included = Enum.map(entry["includes"], &Map.fetch!(by_key, &1))
    names = Enum.map_join([lead | included], " + ", & &1["name"])

    checklists =
      [lead | included]
      |> Enum.map(&String.trim(&1["checklist"] || ""))
      |> Enum.reject(&(&1 == ""))
      |> Enum.join("\n\n")

    text = if checklists == "", do: names, else: names <> "\n\n" <> checklists
    String.slice(text, 0, @max_description)
  end

  defp write_due(prefix, cand, order_id, actor, kind) do
    %{entry: entry, class: class, card_id: card_id} = cand
    skipped = entry["skipped"] || %{}

    rows =
      [{entry["work_key"], "lead"} | Enum.map(entry["includes"], &{&1, "included"})]
      |> Enum.map(fn {work_key, role} ->
        base = %{
          "asset_card_id" => card_id,
          "plan_id" => class.record_id,
          "work_key" => work_key,
          "due_date" => entry["date"],
          "order_id" => order_id,
          "role" => role
        }

        case Map.get(skipped, work_key) do
          nil -> base
          dates -> Map.put(base, "skipped_dates", Enum.take(dates, @max_listed))
        end
      end)

    result =
      Repo.transaction(fn ->
        ids =
          Enum.map(rows, fn fv ->
            case create_due(prefix, fv, actor) do
              {:ok, id} -> id
              {:error, reason} -> Repo.rollback(reason)
            end
          end)

        if skipped != %{} do
          :ok = audit_skipped(prefix, actor, kind, hd(ids), cand, skipped)
        end

        :written
      end)

    case result do
      {:ok, :written} -> {:ok, :written}
      {:error, {:record_payload_invalid, _}} -> {:ok, :duplicate}
      {:error, reason} -> {:error, reason}
    end
  end

  defp create_due(prefix, fv, actor) do
    attrs = %{
      entity_type: @due_type,
      field_values: fv,
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (maintenance module, own-record system path; the caller is checked tenant-wide by Maintenance.Access)
    case Records.create_record(attrs, prefix, owner()) do
      {:ok, %{record: record}} -> {:ok, record.record_id}
      {:error, {:definition_not_found, _}} -> {:error, :definition_not_active}
      {:error, :definition_not_found} -> {:error, :definition_not_active}
      {:error, _} = error -> error
    end
  end

  defp replay?(prefix, key),
    do:
      Repo.exists?(from(i in IdempotencyRecord, where: i.idempotency_key == ^key), prefix: prefix)

  defp summarize(results, waiting, today, until, mode) do
    count = fn tag -> Enum.count(results, &(elem(&1, 0) == tag)) end
    failed = for {:failed, cand, reason} <- results, do: failed_row(cand, reason)

    skipped_periods =
      results
      |> Enum.filter(&(elem(&1, 0) in [:made, :existing]))
      |> Enum.map(fn {_tag, cand} ->
        cand.entry["skipped"] |> Map.values() |> Enum.map(&length/1)
      end)
      |> List.flatten()
      |> Enum.sum()

    %{
      "run_on" => Date.to_iso8601(today),
      "until" => Date.to_iso8601(until),
      "combine_mode" => mode,
      "made" => count.(:made),
      "existing" => count.(:existing) + count.(:duplicate),
      "waiting" => waiting,
      "skipped_periods" => skipped_periods,
      "cards_inactive" => count.(:inactive),
      "failed" => Enum.take(failed, @max_failed),
      "failed_count" => length(failed)
    }
  end

  defp failed_row(cand, reason) do
    %{
      "asset_card_id" => cand.card_id,
      "work_key" => cand.entry["work_key"],
      "date" => cand.entry["date"],
      "reason" => reason_text(reason)
    }
  end

  defp reason_text(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp reason_text({reason, _}) when is_atom(reason), do: Atom.to_string(reason)
  defp reason_text(_other), do: "failed"

  # --- pause, resume, end -----------------------------------------------------------------------

  @doc "Sets `plan_status` of a class: `active`, `paused` or `ended`. An ended plan stays ended."
  @spec set_status(String.t(), term(), term(), map()) :: {:ok, map()} | {:error, term()}
  def set_status(prefix, class_id, status, opts) when is_binary(prefix) and is_map(opts) do
    actor = Map.fetch!(opts, :actor_id)

    with {:ok, status} <- check_status(status),
         {:ok, row} <- fetch_class(prefix, class_id) do
      current = Map.get(row.field_values, "plan_status", "active")

      cond do
        current == "ended" and status != "ended" -> {:error, :plan_ended}
        current == status -> {:ok, class_view(row)}
        true -> change_status(prefix, row, current, status, actor, opts)
      end
    end
  end

  defp check_status(status) when status in @statuses, do: {:ok, status}
  defp check_status(_other), do: {:error, :plan_status_invalid}

  defp change_status(prefix, row, current, status, actor, opts) do
    resumed =
      if current == "paused" and status == "active",
        do: Date.to_iso8601(Map.get(opts, :today) || today(prefix))

    fv =
      row.field_values
      |> Map.put("plan_status", status)
      |> then(&if(resumed, do: Map.put(&1, "plan_resumed_on", resumed), else: &1))

    attrs = %{
      entity_type: @class_type,
      record_id: row.record_id,
      field_values: fv,
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (maintenance module, own-record system path; the caller is checked tenant-wide by Maintenance.Access)
    with {:ok, _} <- Records.update_record(attrs, prefix, owner()),
         :ok <- audit_status(prefix, actor, row.record_id, current, status),
         {:ok, after_row} <- fetch_class(prefix, row.record_id) do
      {:ok, class_view(after_row)}
    else
      {:error, {:definition_not_found, _}} -> {:error, :definition_not_active}
      {:error, :definition_not_found} -> {:error, :definition_not_active}
      {:error, _} = error -> error
    end
  end

  defp class_view(%Latest{field_values: fv} = row) do
    %{
      "id" => row.record_id,
      "code" => fv["code"],
      "name" => fv["name"],
      "active" => fv["active"],
      "plan_status" => Map.get(fv, "plan_status", "active"),
      "plan_resumed_on" => fv["plan_resumed_on"]
    }
  end

  defp fetch_class(prefix, id) do
    with {:ok, record_id} <- Ecto.UUID.cast(id),
         %Latest{} = row <-
           Repo.one(
             from(l in Latest,
               where: l.entity_type == @class_type and l.record_id == ^record_id and not l.deleted
             ),
             prefix: prefix
           ) do
      {:ok, row}
    else
      _ -> {:error, :not_found}
    end
  end

  # --- audit ------------------------------------------------------------------------------------

  defp audit_status(prefix, actor, class_id, before, status) do
    audit(
      prefix,
      actor,
      nil,
      "maintenance_plan.status_changed",
      @class_type,
      class_id,
      %{"plan_status" => before},
      %{"plan_status" => status}
    )
  end

  defp audit_skipped(prefix, actor, kind, lead_row_id, cand, skipped) do
    listed = Map.new(skipped, fn {key, dates} -> {key, Enum.take(dates, @max_listed)} end)

    after_state = %{
      "asset_card_id" => cand.card_id,
      "plan_id" => cand.class.record_id,
      "made_for" => cand.entry["date"],
      "skipped" => listed,
      "skipped_count" => skipped |> Map.values() |> Enum.map(&length/1) |> Enum.sum()
    }

    audit(
      prefix,
      actor,
      kind,
      "maintenance_plan.periods_skipped",
      @due_type,
      lead_row_id,
      nil,
      after_state
    )
  end

  defp audit_run(prefix, actor, kind, summary) do
    audit(
      prefix,
      actor,
      kind,
      "maintenance_plan.run",
      "maintenance_plan",
      "run",
      nil,
      Map.drop(summary, ["failed"])
    )
  end

  # A system run (the M-7 C sweep) names NO actor (decision 0094 (d)); a person's row is unchanged.
  # Both shapes are whole literal maps: the G-05 probe reads the literal.
  defp audit(prefix, actor, kind, action, type, resource_id, before_state, after_state) do
    entry =
      case kind do
        "system" ->
          %{
            actor_id: nil,
            actor_kind: "system",
            action: action,
            resource_type: type,
            resource_id: resource_id,
            before_state: before_state,
            after_state: after_state
          }

        _ ->
          %{
            actor_id: actor,
            action: action,
            resource_type: type,
            resource_id: resource_id,
            before_state: before_state,
            after_state: after_state
          }
      end

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :audit_failed}
    end
  rescue
    _ -> {:error, :audit_failed}
  end

  # --- misc -------------------------------------------------------------------------------------

  defp owner, do: ManagedTypes.owner_for!(Letflow.Modules.Maintenance)

  defp today(prefix) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, tenant} <- Identity.get_tenant(tenant_id),
         {:ok, date} <- TenantTimezone.today(TenantTimezone.of(tenant)) do
      date
    else
      _ -> Date.utc_today()
    end
  end
end
