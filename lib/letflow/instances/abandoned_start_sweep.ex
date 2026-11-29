defmodule Letflow.Instances.AbandonedStartSweep do
  @moduledoc """
  T-3303 (START-6, slice P6 of `docs/design-process-start-and-forms-2026-11-28.md` §6.5): the sweep of
  ABANDONED EMPTY STARTS — owner question 1 of D-219, accepted 28 Nov 2026.

  ## Why a sweep exists at all

  A menu entry STARTS a process (D-219): the instance exists before the user types anything, so a user who
  opens the entry and walks away leaves an instance with an open first task behind. The owner accepted that
  shape with two answers: a "Cancel" action on the first task (the web side of this slice) and this sweep.

  ## What is swept

  An instance is an abandoned empty start when ALL of the following hold:

  1. its projection is `ACTIVE` — it never reached an end state;
  2. it was started by a PERSON (`instance_projections.started_by` is set; a system start has none, see
     `Letflow.Engine.starter_of/1`) and it is not a sub-process child (`parent_instance_id` is NULL): a
     system start has no person to walk away, and an engine-internal child is not a user's abandoned start;
  3. EVERY task row of the instance is still `PENDING` — nothing was ever filled, so the first task of the
     instance is untouched;
  4. the instance's OLDEST task row is a STARTER task (`assignee_type: "STARTER"` with `starter_id` set) —
     the task of the person who started the instance, which is the first task of a menu-started process
     (D-219 question 3, T-3296);
  5. that row is older than the configured age (`max_age_seconds`).

  Rule 3 is the "a started-and-filled instance is never swept" rule: the moment the first task is
  completed the instance has a non-pending task row and no longer qualifies — for ever, not only for the
  next run.

  Rule 4 is what keeps an ordinary approval flow out of the sweep: its first task carries a ROLE, not
  `STARTER`, so a long human wait is never cancelled by a background job.

  ## What the sweep does

  It calls the EXISTING instance cancel (`Letflow.Engine.cancel_instance/3`) — the same function the
  `POST /instances/:id/cancel` route calls. No second cancel path, no second set of rules. The actor is the
  platform sentinel (`Letflow.EventStore.platform_actor_id/0`) and the cancel says so in the row itself
  (`actor_kind: "system"`, SF-07): no person did this, so the audit row names NO actor (the shape decision
  0094 (d) settled for the platform's own system start) while the INSTANCE_CANCELLED event carries the
  sentinel.

  ## Configuration (`config :letflow, :abandoned_start_sweep, [...]`)

  | Key | Meaning | Default |
  |---|---|---|
  | `enabled` | the sweep runs at all | `false` — a new feature flag defaults off |
  | `max_age_seconds` | how old an untouched first task must be before it is swept | `86400` (24 h) |
  | `interval_minutes` | minutes between two sweeps | `60` |

  The keys are read fresh on every call, never cached (the ticker's own convention).

  ## Bounds

  At most `@max_cancels_per_run` instances are cancelled per schema per run; the rest wait for the next run
  (the summary says how many were left). A cancel that raises is counted as failed and the sweep goes on
  (INV-8): one bad instance never stops the others.
  """

  import Ecto.Query

  require Logger

  alias Letflow.Engine
  alias Letflow.Engine.Task
  alias Letflow.EventStore
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Repo

  @default_max_age_seconds 86_400
  @default_interval_minutes 60
  @max_cancels_per_run 25

  @type counters :: %{
          candidates: non_neg_integer(),
          cancelled: non_neg_integer(),
          skipped: non_neg_integer(),
          failed: non_neg_integer(),
          deferred: non_neg_integer()
        }

  @empty_counters %{candidates: 0, cancelled: 0, skipped: 0, failed: 0, deferred: 0}

  @doc """
  Whether the sweep runs at all. OFF by default: a new feature flag defaults off.
  """
  @spec enabled?() :: boolean()
  def enabled?, do: config()[:enabled] == true

  @doc """
  How old an untouched first task must be (in seconds) before the sweep takes the instance.
  """
  @spec max_age_seconds() :: pos_integer()
  def max_age_seconds do
    case config()[:max_age_seconds] do
      seconds when is_integer(seconds) and seconds > 0 -> seconds
      _other -> @default_max_age_seconds
    end
  end

  @doc """
  Minutes between two sweeps.
  """
  @spec interval_minutes() :: pos_integer()
  def interval_minutes do
    case config()[:interval_minutes] do
      minutes when is_integer(minutes) and minutes > 0 -> minutes
      _other -> @default_interval_minutes
    end
  end

  @doc """
  Pure predicate (no DB access): is a sweep due? `nil` means "never run before" — due at once, mirroring
  `Letflow.Scheduler.retention_due?/1`'s own convention.
  """
  @spec due?(last_run_at :: DateTime.t() | nil) :: boolean()
  def due?(nil), do: true

  def due?(%DateTime{} = last_run_at) do
    DateTime.diff(DateTime.utc_now(), last_run_at, :second) >= interval_minutes() * 60
  end

  @doc """
  One sweep for ONE tenant schema.

  `opts`:

    * `:now` — the clock (default the real one);
    * `:max_age_seconds` — the age (default `max_age_seconds/0`);
    * `:cancel` — the cancel function, a seam for the failure tests only (`{id, attrs, opts}`; the ticker
      always uses `Letflow.Engine.cancel_instance/3`).

  Returns the counters. Never raises: a cancel that fails is counted, the sweep goes on.
  """
  @spec run(tenant_schema :: String.t(), keyword()) :: counters()
  def run(tenant_schema, opts \\ []) when is_binary(tenant_schema) do
    now = Keyword.get(opts, :now) || DateTime.utc_now()
    max_age = Keyword.get(opts, :max_age_seconds) || max_age_seconds()
    cancel = Keyword.get(opts, :cancel, &Engine.cancel_instance/3)

    cutoff = DateTime.add(now, -max_age, :second)

    ids = eligible_instance_ids(cutoff, tenant_schema)

    counters =
      ids
      |> Enum.take(@max_cancels_per_run)
      |> Enum.reduce(%{@empty_counters | candidates: length(ids)}, fn id, acc ->
        cancel_one(id, tenant_schema, cancel, acc)
      end)

    deferred = length(ids) - counters.cancelled - counters.skipped - counters.failed

    if deferred > 0 do
      Logger.info(
        "abandoned start sweep: candidates left for the next run",
        schema: tenant_schema,
        deferred: deferred
      )
    end

    %{counters | deferred: deferred}
  end

  # One cancel, isolated: a raise (a DB fault, a contention) is counted as failed and the sweep
  # continues with the next instance (INV-8).
  defp cancel_one(instance_id, tenant_schema, cancel, acc) do
    case cancel.(instance_id, sweep_attrs(instance_id), prefix: tenant_schema) do
      {:ok, _result} ->
        %{acc | cancelled: acc.cancelled + 1}

      {:error, _reason} ->
        %{acc | skipped: acc.skipped + 1}
    end
  rescue
    _error ->
      %{acc | failed: acc.failed + 1}
  end

  # The actor is the platform sentinel (no person did this) and the cancel says so in the row itself
  # (`actor_kind: "system"`, SF-07: the audit row then names NO actor, decision 0094 (d); the event
  # keeps the sentinel). The key is stable per instance, so a repeated sweep of the same instance is an
  # idempotent replay, never a second cancel.
  defp sweep_attrs(instance_id) do
    %{
      actor_id: EventStore.platform_actor_id(),
      actor_kind: "system",
      idempotency_key: "abandoned-start-sweep:#{instance_id}"
    }
  end

  # The candidate task rows: a PENDING STARTER row of the instance that is older than the cutoff and is
  # the OLDEST row of that instance, and the instance has no non-pending row at all (nothing was filled).
  # The `as:` name plus `parent_as/1` is the correlated-subquery shape Ecto supports
  # (`Letflow.Identity.delete_group/2`'s own group/member delete uses it).
  # The row's age is its `inserted_at` -- the `tasks` table has no `created_at` column (the routes
  # answer it under that name, `lib/letflow/routers/tasks.ex:872`).
  defp candidate_rows(cutoff) do
    from(t in Task,
      as: :candidate,
      where:
        t.status == :pending and t.assignee_type == "STARTER" and not is_nil(t.starter_id) and
          t.inserted_at < ^cutoff,
      where:
        not exists(
          from(x in Task,
            where:
              x.instance_id == parent_as(:candidate).instance_id and
                (x.status != :pending or x.inserted_at < parent_as(:candidate).inserted_at or
                   (x.inserted_at == parent_as(:candidate).inserted_at and
                      x.id < parent_as(:candidate).id))
          )
        ),
      distinct: true,
      select: t.instance_id
    )
  end

  defp eligible_instance_ids(cutoff, tenant_schema) do
    case Repo.all(candidate_rows(cutoff), prefix: tenant_schema) do
      [] ->
        []

      ids ->
        Repo.all(
          from(p in InstanceProjection,
            where:
              p.instance_id in ^ids and p.status == :active and not is_nil(p.started_by) and
                is_nil(p.parent_instance_id),
            select: p.instance_id
          ),
          prefix: tenant_schema
        )
    end
  end

  defp config, do: Application.get_env(:letflow, :abandoned_start_sweep, [])
end
