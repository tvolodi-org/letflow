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
  @max_due 300
  @max_due_span 62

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

      works =
        class.field_values["work_types"]
        |> Combine.effective_works(lfv["exceptions"] || %{})
        |> Combine.with_anchors(lfv["work_anchors"] || %{})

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
      "planned_date" => Map.get(cand, :planned_date, entry["date"])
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

  # --- M-9: the planner moves a due date ----------------------------------------------------------

  @move_keys ~w(work_key due_date new_date scope reason)
  @max_reason 500
  @max_move_days 730

  @doc """
  M-9 (REQ-924, BP-MAINTENANCE-29): moves ONE due date of one work of a card's plan. `attrs`:
  `work_key`, `due_date` (the ORIGINAL date the plan computed), `new_date`, optional `scope`
  (`this_date`, the default, or `series`) and `reason`. `opts`: `:actor_id` (required), `:activator`,
  `:actor_roles`, `:today` (tests only).

  If an order exists for that due date it is re-dated (`Orders.redate/4`, only `open` or `in_work`);
  otherwise the NEXT due entry of the work is made now with `planned_date` = `new_date`. The order key and
  the due rows keep the ORIGINAL date, so a later run or sweep makes nothing twice. `series` also stores
  `work_anchors` on the card link (every work of the visit), so the following dates count from `new_date`
  (dates of the new series at or before the original date are not made). One
  `maintenance_plan.due_moved` audit row per change; a retry of the same body is a no-op (`changed:
  false`, no second row). No transaction surrounds the steps (the replay path of `Orders.create/3`
  cannot run inside one): a crash after the order and before the audit is repaired by a retry, where the
  order exists and the case becomes the re-date.
  """
  @spec move_due(String.t(), term(), term(), map()) :: {:ok, map()} | {:error, term()}
  def move_due(prefix, card_id, attrs, opts) when is_binary(prefix) and is_map(opts) do
    actor = Map.fetch!(opts, :actor_id)
    today = Map.get(opts, :today) || today(prefix)

    with {:ok, move} <- check_move(attrs, today),
         {:ok, card} <- ReadApi.lookup(prefix, card_id, ["assets_card"]),
         {:ok, link} <- move_link(prefix, card),
         {:ok, class} <- fetch_class(prefix, link.field_values["class_id"]),
         :ok <- plan_active(class),
         {:ok, ctx} <- move_context(prefix, card, link, class, move) do
      do_move(prefix, ctx, move, actor, opts)
    end
  end

  defp check_move(attrs, today) when is_map(attrs) do
    with :ok <- move_keys(attrs),
         {:ok, work_key} <- move_text(attrs["work_key"], :work_key_unknown, 200),
         {:ok, due} <- move_date(attrs["due_date"], :due_date_invalid),
         {:ok, new} <- move_date(attrs["new_date"], :new_date_invalid),
         {:ok, scope} <- move_scope(Map.get(attrs, "scope", "this_date")),
         {:ok, reason} <- move_reason(Map.get(attrs, "reason")),
         :ok <- move_range(new, today) do
      {:ok, %{work_key: work_key, due: due, new: new, scope: scope, reason: reason, today: today}}
    end
  end

  defp check_move(_attrs, _today), do: {:error, :move_invalid}

  defp move_keys(attrs) do
    case Enum.find(Map.keys(attrs), &(&1 not in @move_keys)) do
      nil -> :ok
      key -> {:error, {:field_not_allowed, to_string(key)}}
    end
  end

  defp move_text(text, _error, max) when is_binary(text) and byte_size(text) in 1..max//1,
    do: {:ok, text}

  defp move_text(_other, error, _max), do: {:error, error}

  defp move_date(text, error) when is_binary(text) and byte_size(text) <= 10 do
    case Date.from_iso8601(text) do
      {:ok, date} -> {:ok, date}
      _ -> {:error, error}
    end
  end

  defp move_date(_other, error), do: {:error, error}

  defp move_scope(scope) when scope in ["this_date", "series"], do: {:ok, scope}
  defp move_scope(_other), do: {:error, :scope_invalid}

  defp move_reason(nil), do: {:ok, nil}

  defp move_reason(text) when is_binary(text) do
    cond do
      byte_size(text) > @max_reason -> {:error, :reason_too_long}
      # A NUL byte cannot be stored in the audit row's jsonb, so it is refused up front.
      String.valid?(text) and not String.contains?(text, <<0>>) -> {:ok, text}
      true -> {:error, :reason_invalid}
    end
  end

  defp move_reason(_other), do: {:error, :reason_invalid}

  defp move_range(new, today) do
    cond do
      Date.compare(new, today) == :lt ->
        {:error, :new_date_in_past}

      Date.compare(new, Date.shift(today, day: @max_move_days)) == :gt ->
        {:error, :new_date_out_of_range}

      true ->
        :ok
    end
  end

  defp move_link(prefix, card) do
    record_id = card["record_id"]

    link =
      if is_binary(record_id) do
        Repo.one(
          from(l in Latest,
            where:
              l.entity_type == @link_type and not l.deleted and
                fragment("?->>'asset_card_id' = ?", l.field_values, ^record_id)
          ),
          prefix: prefix
        )
      end

    case link do
      %Latest{field_values: %{"class_id" => class_id}} when is_binary(class_id) -> {:ok, link}
      _ -> {:error, :not_found}
    end
  end

  defp plan_active(%Latest{field_values: fv}) do
    if fv["active"] == true and Map.get(fv, "plan_status", "active") == "active",
      do: :ok,
      else: {:error, :plan_not_active}
  end

  defp move_context(prefix, card, link, class, move) do
    lfv = link.field_values

    works =
      class.field_values["work_types"]
      |> Combine.effective_works(lfv["exceptions"] || %{})
      |> Combine.with_anchors(lfv["work_anchors"] || %{})

    work = Enum.find(works, &(&1["key"] == move.work_key))

    with %{} <- work,
         {:ok, anchor} <- Date.from_iso8601(lfv["linked_on"] || "") do
      rows = due_rows(prefix, card["record_id"], class.record_id)

      {:ok,
       %{
         card: card,
         link: link,
         class: class,
         work: work,
         works: works,
         anchor: anchor,
         rows: rows
       }}
    else
      nil -> {:error, :work_key_unknown}
      _ -> {:error, :not_found}
    end
  end

  defp due_rows(prefix, card_id, class_id) do
    from(l in Latest,
      where:
        l.entity_type == @due_type and not l.deleted and
          fragment("?->>'asset_card_id' = ?", l.field_values, ^card_id) and
          fragment("?->>'plan_id' = ?", l.field_values, ^class_id)
    )
    |> Repo.all(prefix: prefix)
    |> Enum.map(& &1.field_values)
  end

  defp do_move(prefix, ctx, move, actor, opts) do
    due_iso = Date.to_iso8601(move.due)
    new_iso = Date.to_iso8601(move.new)
    mine = Enum.filter(ctx.rows, &(&1["work_key"] == move.work_key))

    prev =
      mine
      |> Enum.map(& &1["due_date"])
      |> Enum.filter(&(is_binary(&1) and &1 < due_iso))
      |> Enum.max(fn -> nil end)

    next = Combine.next_date(ctx.work, ctx.anchor, move.due)

    cond do
      prev != nil and new_iso <= prev ->
        {:error, :new_date_before_last}

      move.scope == "this_date" and next != nil and Date.compare(move.new, next) != :lt ->
        {:error, :new_date_after_next}

      true ->
        case Enum.find(mine, &(&1["due_date"] == due_iso)) do
          %{"order_id" => order_id} when is_binary(order_id) ->
            move_existing(prefix, ctx, move, order_id, actor)

          _ ->
            move_new(prefix, ctx, move, actor, opts)
        end
    end
  end

  defp move_existing(prefix, ctx, move, order_id, actor) do
    keys = for r <- ctx.rows, r["order_id"] == order_id, do: r["work_key"]
    new_iso = Date.to_iso8601(move.new)
    anchors = ctx.link.field_values["work_anchors"] || %{}

    with {:ok, order} <- Orders.get(prefix, order_id) do
      old = order["planned_date"]

      same_anchors? = Enum.all?(keys, &(Map.get(anchors, &1) == new_iso))

      if old == new_iso and (move.scope == "this_date" or same_anchors?) do
        {:ok, move_view(ctx, move, order_id, keys, false)}
      else
        # One transaction: a move whose audit row cannot be written does not happen.
        Repo.transaction(fn ->
          with {:ok, _} <- redate_unless_same(prefix, order_id, old, new_iso, actor),
               :ok <- store_anchors(prefix, ctx, move, keys, actor),
               :ok <- audit_move(prefix, actor, ctx, move, keys, order_id, old, false) do
            move_view(ctx, move, order_id, keys, true)
          else
            {:error, :not_found} -> Repo.rollback(:order_not_redatable)
            {:error, reason} -> Repo.rollback(reason)
          end
        end)
      end
    end
  end

  defp redate_unless_same(_prefix, _order_id, old, new, _actor) when old == new, do: {:ok, :same}

  defp redate_unless_same(prefix, order_id, _old, new, actor),
    do: Orders.redate(prefix, order_id, new, %{actor_id: actor})

  defp move_new(prefix, ctx, move, actor, opts) do
    class = ctx.class
    settings = Settings.plan_settings(prefix)

    ctx_run = %{
      today: move.today,
      until: move.due,
      mode: settings.combine_mode,
      frontier: frontier(prefix)
    }

    entry =
      ctx.link
      |> card_entries(class, ctx_run)
      |> Enum.find(fn c -> move.work_key in [c.entry["work_key"] | c.entry["includes"]] end)

    cond do
      entry == nil or entry.entry["date"] != Date.to_iso8601(move.due) ->
        {:error, :due_date_not_next}

      true ->
        cand = Map.put(entry, :planned_date, Date.to_iso8601(move.new))

        make_opts =
          opts |> Map.take([:actor_id, :activator, :actor_roles]) |> Map.put(:actor_id, actor)

        new_order(prefix, ctx, move, cand, actor, make_opts)
    end
  end

  # A new order, the anchors and the audit row are one transaction: a move whose audit row cannot
  # be written leaves no order. An order already made under this key (a run that stopped between the
  # order and its bookkeeping rows) is replayed by `Orders.create/3`, which cannot run inside a
  # transaction; it changes no date, so only the redate that follows it must be atomic.
  defp new_order(prefix, ctx, move, cand, actor, opts) do
    key =
      order_key(cand.card_id, cand.class.record_id, cand.entry["work_key"], cand.entry["date"])

    if replay?(prefix, key) do
      with :ok <- made(make(prefix, cand, ctx.card, opts)),
           {order_id, _keys} when is_binary(order_id) <- due_order(prefix, ctx, move, cand) do
        keys = [cand.entry["work_key"] | cand.entry["includes"]]
        rows = due_rows(prefix, ctx.card["record_id"], ctx.class.record_id)
        move_existing(prefix, %{ctx | rows: rows}, %{move | work_key: hd(keys)}, order_id, actor)
      else
        {:error, _} = error -> error
        _ -> {:error, :move_failed}
      end
    else
      Repo.transaction(fn ->
        with :ok <- made(make(prefix, cand, ctx.card, opts)),
             {order_id, keys} = due_order(prefix, ctx, move, cand),
             :ok <- store_anchors(prefix, ctx, move, keys, actor),
             :ok <-
               audit_move(
                 prefix,
                 actor,
                 ctx,
                 move,
                 keys,
                 order_id,
                 Date.to_iso8601(move.due),
                 true
               ) do
          move_view(ctx, move, order_id, keys, true)
        else
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  defp made({tag, _}) when tag in [:made, :existing, :duplicate], do: :ok
  defp made({:inactive, _}), do: {:error, :asset_card_inactive}

  defp made({:failed, _, reason}),
    do: {:error, if(is_atom(reason), do: reason, else: :move_failed)}

  defp due_order(prefix, ctx, move, cand) do
    due_iso = Date.to_iso8601(move.due)

    order_id =
      prefix
      |> due_rows(ctx.card["record_id"], ctx.class.record_id)
      |> Enum.find_value(fn r ->
        if r["work_key"] == cand.entry["work_key"] and r["due_date"] == due_iso, do: r["order_id"]
      end)

    {order_id, [cand.entry["work_key"] | cand.entry["includes"]]}
  end

  defp store_anchors(_prefix, _ctx, %{scope: "this_date"}, _keys, _actor), do: :ok

  defp store_anchors(prefix, ctx, move, keys, actor) do
    new_iso = Date.to_iso8601(move.new)
    old = ctx.link.field_values["work_anchors"] || %{}
    anchors = Enum.reduce(keys, old, &Map.put(&2, &1, new_iso))

    attrs = %{
      entity_type: @link_type,
      record_id: ctx.link.record_id,
      field_values: Map.put(ctx.link.field_values, "work_anchors", anchors),
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (maintenance module, own-record system path; the caller is checked tenant-wide by Maintenance.Access)
    case Records.update_record(attrs, prefix, owner()) do
      {:ok, _} -> :ok
      {:error, {:definition_not_found, _}} -> {:error, :definition_not_active}
      {:error, :definition_not_found} -> {:error, :definition_not_active}
      {:error, _} = error -> error
    end
  end

  defp audit_move(prefix, actor, ctx, move, keys, order_id, old_date, made?) do
    old_anchors = ctx.link.field_values["work_anchors"] || %{}

    before_state =
      %{"planned_date" => old_date}
      |> then(fn b ->
        if move.scope == "series",
          do: Map.put(b, "work_anchors", Map.take(old_anchors, keys)),
          else: b
      end)

    audit(
      prefix,
      actor,
      nil,
      "maintenance_plan.due_moved",
      @link_type,
      ctx.link.record_id,
      before_state,
      %{
        "asset_card_id" => ctx.card["record_id"],
        "plan_id" => ctx.class.record_id,
        "work_key" => move.work_key,
        "work_keys" => keys,
        "due_date" => Date.to_iso8601(move.due),
        "planned_date" => Date.to_iso8601(move.new),
        "scope" => move.scope,
        "reason" => move.reason,
        "order_id" => order_id,
        "order_made" => made?
      }
    )
  end

  defp move_view(ctx, move, order_id, keys, changed) do
    %{
      "card_id" => ctx.card["record_id"],
      "plan_id" => ctx.class.record_id,
      "work_key" => move.work_key,
      "due_date" => Date.to_iso8601(move.due),
      "planned_date" => Date.to_iso8601(move.new),
      "scope" => move.scope,
      "order_id" => order_id,
      "work_keys" => keys,
      "changed" => changed
    }
  end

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

  # --- the calendar of due work (M-10, REQ-925, BP-MAINTENANCE-30) ------------------------------

  @doc """
  M-10: the plan dates in `from..until` that have no order yet, for the read-only calendar. Reads only.

  `params` (string keys, any other key is `{:error, :invalid_range}`): `from` and `until` (both
  required ISO dates, `from <= until`, at most #{@max_due_span} days apart) and an optional `class_id`
  (a malformed one is `:invalid_range`; an unknown one matches nothing). `opts`: `:today` and `:cap`
  (tests only). It uses the engine's own helpers, so it lists exactly what `run/2` would make: paused
  and ended plans show nothing, a date already made into an order is not listed, only the last past
  date of a work appears and is `overdue`. At most #{@max_due} rows; `truncated` says there were more.
  """
  @spec due_items(String.t(), map(), map()) :: {:ok, map()} | {:error, :invalid_range}
  def due_items(prefix, params, opts)
      when is_binary(prefix) and is_map(params) and is_map(opts) do
    with :ok <- only_range_keys(params),
         {:ok, from} <- range_date(params["from"]),
         {:ok, until} <- range_date(params["until"]),
         :ok <- range_ok(from, until),
         {:ok, class_id} <- range_class(params["class_id"]) do
      today = Map.get(opts, :today) || today(prefix)
      cap = Map.get(opts, :cap, @max_due)
      settings = Settings.plan_settings(prefix)
      classes = prefix |> active_classes() |> narrow_class(class_id)
      links = links_of(prefix, Map.keys(classes))
      ctx = %{today: today, until: until, mode: settings.combine_mode, frontier: frontier(prefix)}

      all =
        links
        |> Enum.flat_map(fn link ->
          card_entries(link, Map.fetch!(classes, link.field_values["class_id"]), ctx)
        end)
        |> Enum.filter(fn cand -> in_range?(cand.entry["date"], from, until) end)
        |> Enum.sort_by(&{&1.entry["date"], &1.card_id, &1.index})

      {shown, rest} = Enum.split(all, cap)

      {rows, _cards} =
        Enum.map_reduce(shown, %{}, fn cand, cards ->
          {card, cards} = card_of(prefix, cand.card_id, cards)
          {due_row(cand, card, today), cards}
        end)

      {:ok, %{"today" => Date.to_iso8601(today), "truncated" => rest != [], "rows" => rows}}
    end
  end

  defp only_range_keys(params),
    do:
      if(Enum.all?(Map.keys(params), &(&1 in ~w(from until class_id))),
        do: :ok,
        else: {:error, :invalid_range}
      )

  defp range_date(text) when is_binary(text) and byte_size(text) <= 10 do
    case Date.from_iso8601(text) do
      {:ok, date} -> {:ok, date}
      _ -> {:error, :invalid_range}
    end
  end

  defp range_date(_), do: {:error, :invalid_range}

  defp range_ok(from, until) do
    if Date.compare(from, until) != :gt and Date.diff(until, from) <= @max_due_span,
      do: :ok,
      else: {:error, :invalid_range}
  end

  defp range_class(nil), do: {:ok, nil}

  defp range_class(text) when is_binary(text) do
    case Ecto.UUID.cast(text) do
      {:ok, id} -> {:ok, id}
      :error -> {:error, :invalid_range}
    end
  end

  defp range_class(_), do: {:error, :invalid_range}

  defp narrow_class(classes, nil), do: classes
  defp narrow_class(classes, id), do: Map.take(classes, [id])

  defp in_range?(iso, from, until) do
    case Date.from_iso8601(iso || "") do
      {:ok, d} -> Date.compare(d, from) != :lt and Date.compare(d, until) != :gt
      _ -> false
    end
  end

  defp due_row(cand, card, today) do
    %{entry: entry, works: works, class: class, card_id: card_id} = cand
    names = Map.new(works, &{&1["key"], &1["name"]})
    fv = class.field_values

    overdue =
      case Date.from_iso8601(entry["date"]) do
        {:ok, d} -> Date.compare(d, today) == :lt
        _ -> false
      end

    %{
      "date" => entry["date"],
      "overdue" => overdue,
      "asset" => %{
        "id" => card_id,
        "inventory_number" => card && card["inventory_number"],
        "name" => card && card["name"]
      },
      "class" => %{"id" => class.record_id, "code" => fv["code"], "name" => fv["name"]},
      "work_key" => entry["work_key"],
      "work_name" => names[entry["work_key"]],
      "includes" => Enum.map(entry["includes"] || [], &%{"key" => &1, "name" => names[&1]})
    }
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
