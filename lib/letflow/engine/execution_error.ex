defmodule Letflow.Engine.ExecutionError do
  @moduledoc """
  PROVENANCE (historical, not current decision authority):
  EE-10 (REQ-061) — execution error handling. Ports `instance.zig`'s
  `setInstanceError()` (R-Co `instance.zig:3078`, `SetInstanceErrorArgs`
  `instance.zig:289`). Verified directly against R-Co's source (GH#328,
  ISS-0100, 2026-08-20) — field shape matches (§0 of the design doc); the
  `error_type()` union here is deliberately **open**, unlike R-Co's own
  closed 10-variant `ErrorType` enum, because this port collapses R-Co's
  `SUB_PROCESS_*` four variants into one `:subprocess_interface_violation`
  atom pending REQ-062 (design doc §2, §12 OQ-2) — see
  `lib/letflow/design/req061-execution-error-handling.md` §0/§2/§12 OQ-1 for
  the full comparison. This module is **the single, shared path every
  engine-internal failure funnels into** — the one place the
  `instance_projections.status: :error` write, the `EXECUTION_ERROR` event
  append, and the eligibility check are implemented.

  `append_multi/3` matches `Letflow.Engine.TaskActivation`'s own
  `append_multi_from_existing_records/6` composable shape exactly (its own
  INV-EE47-7, copied here as INV-EE61-7): **zero `Repo` calls of its own** —
  every step it appends runs inside the *caller's* already-open
  `Ecto.Multi`/transaction. This module opens no transaction itself.

  ## SCOPE BOUNDARY — OBS-05 dead-letter queue (S6), not built here

  An instance that reaches `ERROR` via this module stays in `ERROR` until an
  **operator** action moves it out — retry (re-attempt the failed step) or
  discard (abandon the instance). That operator action is R-Co's OBS-05
  dead-letter API (`src/dlq/`, S6 operational-cross-cutting, plus S4's own
  route layer to expose it over HTTP) — **neither exists in Letflow yet, and
  this module builds no partial version of either.** No retry-queue table, no
  discard endpoint, no background sweep of `ERROR`-status instances is
  introduced here. The one hook this module leaves for that future work:
  `instance_projections.status == :error` plus its `error_detail` column *is*
  the durable record OBS-05's future dead-letter listing/read path will
  query — no additional table is needed for S6 to find every `ERROR`-halted
  instance once it exists.

  ## DLQ landing, as of REQ-177 (landing only, still not the OBS-05 API above)

  As of REQ-177, `append_multi/3` also lands one `dlq_entries` row per
  `ERROR` transition (its `:execution_error_dlq_landing` step, below) —
  unless the caller already landed one externally via
  `opts[:dlq_landed_externally]` (`Letflow.Engine.land_service_task_exhaustion/2`'s
  own case, REQ-177's Hook A, when it lands a row itself before delegating
  here so this module does not also land a second one for the same
  transition). This does not shrink the scope boundary above — it is
  **landing only**: calling `Letflow.Dlq.retry/2` against that row
  transitions the row's own `status` to `:retrying` and appends to its
  `retry_history` — it does not re-invoke whatever failed, and it does not
  move the instance itself out of `ERROR`. Two things are still missing
  before it could: (a) a wired SERVICE_TASK transport for the subset of
  `ERROR` transitions that originated from a SERVICE_TASK give-up but did
  **not** go through Hook A (the non-exhaustion, immediately-non-retriable
  case, which lands via this module's own step instead — see
  `Letflow.Engine.land_service_task_exhaustion/2`'s own moduledoc for the
  exhaustion case), and (b) an operator-driven `ERROR`-recovery path (the
  still-unbuilt route/controller layer, REQ-178, that would let a human call
  `retry/2`/`discard/2` and separately decide whether/how to actually
  un-stick the instance from `ERROR`) — i.e. the same OBS-05/S4 gap named
  above.

  ## Contention contract (GH #2706)

  `append_multi/3` RAISES on the lock-contention class: a lock timeout (SQLSTATE 55P03) or a
  deadlock victim (40P01) in its `:execution_error_lock_ancestors` step surfaces as the
  `Postgrex.Error` out of the repo call, never as an error tuple from the step. Callers classify
  that raise (the service-apply contention clauses of `Letflow.Engine`) or, for the standalone
  entry point `Letflow.Engine.set_instance_error/2`, catch it, retry in a fresh transaction and
  return a typed `{:error, {:execution_error_contention, code}}`. Changing the step to return a
  tuple would silently stop those classifiers matching. A failed statement also aborts the
  Postgres transaction, so nothing (a DLQ row included) can be written after it in the same one.

  ## `ERROR` is explicitly NOT terminal, unlike `CANCELLED` and `COMPLETED`

  `Letflow.EventStore.InstanceProjection.terminal?/1` (already shipped,
  REQ-023/043) already encodes this — `true` only for
  `:completed`/`:cancelled`, `false` for both `:active` and `:error` — so
  `Letflow.EventStore.append/2`'s own active-instance guard does **not**
  reject a further append attempt against an `ERROR` instance purely because
  of its status. `Letflow.Engine.complete_task/3`'s own `M2` still rejects
  task completion against an `:error` instance for its own, distinct reason
  (a genuine, typed conflict — `{:error, {:instance_not_active, :error}}`,
  already shipped REQ-048 behavior) — that is that call's own business rule,
  not the event store's terminal-state guard. An operator action (once S6
  lands) can still move an instance out of `ERROR`, which is precisely why
  `ERROR` is a fourth, distinct value in REQ-023's status enum rather than
  folded into `CANCELLED`.
  """

  import Ecto.Query

  alias Ecto.Multi
  alias Letflow.Dlq
  alias Letflow.Engine.IdempotentReplay
  alias Letflow.Engine.SubProcess
  alias Letflow.Engine.TaskActivation
  alias Letflow.Engine.VariableLabels
  alias Letflow.EventStore
  alias Letflow.EventStore.InstanceProjection

  @typedoc """
  A closed-looking but explicitly **open** union (the trailing `atom()` is
  deliberate, not a typo) — kept open, as a mapping rather than a hardcoded
  case statement, so a future calling path can add its own error atom
  without needing every existing `case`/`cond` over `error_type()` updated
  for exhaustiveness first. The first five named atoms map 1:1 onto
  EE-10/REQ-061's five calling paths (REQ-049, REQ-050, REQ-056, REQ-057,
  REQ-062). `:form_expression_evaluation_failed` and
  `:form_cross_field_validation_failed` (REQ-292) are a later, sixth
  calling path added the same way — an additive `@type` entry, no existing
  `case`/`cond` touched.
  """
  @type error_type ::
          :variable_schema_rejected
          | :no_matching_gateway_edge
          | :service_task_retries_exhausted
          | :plugin_error_outcome
          | :subprocess_interface_violation
          | :form_expression_evaluation_failed
          | :form_cross_field_validation_failed
          | :service_task_apply_lost
          | atom()

  @typedoc "AC1's 'affected node or field', a two-member tagged union."
  @type affected ::
          {:node, node_id :: String.t()}
          | {:field, field :: String.t()}

  @typedoc """
  The full payload a caller assembles before invoking `append_multi/3` (or
  `Letflow.Engine.set_instance_error/2`). `reason` and `details` are built by
  the caller, not by this module — this module renders no strings of its
  own, it only persists what it is handed. `actor_id`/`idempotency_key` are
  required, not defaulted by this module.
  """
  @type error_args :: %{
          required(:instance_id) => Ecto.UUID.t(),
          required(:error_type) => error_type(),
          required(:affected) => affected(),
          required(:reason) => String.t(),
          required(:variables) => map(),
          optional(:details) => map(),
          optional(:labels) => map(),
          optional(:dlq_entry_type) => String.t(),
          optional(:dlq_reference_id) => String.t(),
          required(:actor_id) => Ecto.UUID.t() | nil,
          required(:idempotency_key) => String.t()
        }

  @type eligibility_error ::
          {:error, {:instance_not_found}}
          | {:error, {:instance_already_error, error_detail :: map()}}
          | {:error, {:instance_terminal, status :: :completed | :cancelled}}

  # The names of the steps this module appends. The landing of the instance itself keeps the
  # historical names; the landing of its WAITING PARENT (D-204 P7) carries the level of the
  # propagation chain in its name, so the landings of a whole chain -- which all live in ONE
  # Multi, because an Ecto.Multi rejects a duplicate step name -- never collide.
  @error_step_names %{
    projection_lock: :execution_error_projection_lock,
    eligibility: :execution_error_eligibility,
    lock_ancestors: :execution_error_lock_ancestors,
    cancel_timers: :execution_error_cancel_timers,
    event: :execution_error_event,
    dlq_landing: :execution_error_dlq_landing,
    projection_update: :execution_error_projection_update,
    parent_lookup: :execution_error_parent_lookup
  }

  # The bound of the propagation chain (D-204 P7): an instance that lands in ERROR takes its
  # waiting parent with it, and that parent takes ITS waiting parent, and so on. The chain is
  # the SUB_PROCESS tree, whose depth the child's own activation bounds (the depth cap of
  # `Letflow.Engine.SubProcess`), so this bound is a second, independent guard against a
  # corrupt tree.
  @max_parent_propagation_depth 10

  # The step names of the landings of the chain, one map per level.
  #
  # They are written out, and not computed, on purpose. A name built from the level
  # (`:"parent_execution_error_event_#{level}"`) creates an atom from a computed value, and the
  # G-12 SAST scan refuses that (`unsafe_atom`): an atom is never released, so a name built from
  # a value that is not a literal is a denial of service in waiting. The set of names here is
  # closed -- ten levels, eight steps each, all of them written below -- so it is written out.
  #
  # Every name of every level is different from every other name: the landings of a whole chain
  # share ONE Multi (the chain is one transaction), and an Ecto.Multi rejects a duplicate step
  # name.
  @step_names_by_level %{
    1 => %{
      projection_lock: :parent_execution_error_projection_lock_1,
      eligibility: :parent_execution_error_eligibility_1,
      lock_ancestors: :parent_execution_error_lock_ancestors_1,
      cancel_timers: :parent_execution_error_cancel_timers_1,
      event: :parent_execution_error_event_1,
      dlq_landing: :parent_execution_error_dlq_landing_1,
      projection_update: :parent_execution_error_projection_update_1,
      parent_lookup: :parent_execution_error_parent_lookup_1
    },
    2 => %{
      projection_lock: :parent_execution_error_projection_lock_2,
      eligibility: :parent_execution_error_eligibility_2,
      lock_ancestors: :parent_execution_error_lock_ancestors_2,
      cancel_timers: :parent_execution_error_cancel_timers_2,
      event: :parent_execution_error_event_2,
      dlq_landing: :parent_execution_error_dlq_landing_2,
      projection_update: :parent_execution_error_projection_update_2,
      parent_lookup: :parent_execution_error_parent_lookup_2
    },
    3 => %{
      projection_lock: :parent_execution_error_projection_lock_3,
      eligibility: :parent_execution_error_eligibility_3,
      lock_ancestors: :parent_execution_error_lock_ancestors_3,
      cancel_timers: :parent_execution_error_cancel_timers_3,
      event: :parent_execution_error_event_3,
      dlq_landing: :parent_execution_error_dlq_landing_3,
      projection_update: :parent_execution_error_projection_update_3,
      parent_lookup: :parent_execution_error_parent_lookup_3
    },
    4 => %{
      projection_lock: :parent_execution_error_projection_lock_4,
      eligibility: :parent_execution_error_eligibility_4,
      lock_ancestors: :parent_execution_error_lock_ancestors_4,
      cancel_timers: :parent_execution_error_cancel_timers_4,
      event: :parent_execution_error_event_4,
      dlq_landing: :parent_execution_error_dlq_landing_4,
      projection_update: :parent_execution_error_projection_update_4,
      parent_lookup: :parent_execution_error_parent_lookup_4
    },
    5 => %{
      projection_lock: :parent_execution_error_projection_lock_5,
      eligibility: :parent_execution_error_eligibility_5,
      lock_ancestors: :parent_execution_error_lock_ancestors_5,
      cancel_timers: :parent_execution_error_cancel_timers_5,
      event: :parent_execution_error_event_5,
      dlq_landing: :parent_execution_error_dlq_landing_5,
      projection_update: :parent_execution_error_projection_update_5,
      parent_lookup: :parent_execution_error_parent_lookup_5
    },
    6 => %{
      projection_lock: :parent_execution_error_projection_lock_6,
      eligibility: :parent_execution_error_eligibility_6,
      lock_ancestors: :parent_execution_error_lock_ancestors_6,
      cancel_timers: :parent_execution_error_cancel_timers_6,
      event: :parent_execution_error_event_6,
      dlq_landing: :parent_execution_error_dlq_landing_6,
      projection_update: :parent_execution_error_projection_update_6,
      parent_lookup: :parent_execution_error_parent_lookup_6
    },
    7 => %{
      projection_lock: :parent_execution_error_projection_lock_7,
      eligibility: :parent_execution_error_eligibility_7,
      lock_ancestors: :parent_execution_error_lock_ancestors_7,
      cancel_timers: :parent_execution_error_cancel_timers_7,
      event: :parent_execution_error_event_7,
      dlq_landing: :parent_execution_error_dlq_landing_7,
      projection_update: :parent_execution_error_projection_update_7,
      parent_lookup: :parent_execution_error_parent_lookup_7
    },
    8 => %{
      projection_lock: :parent_execution_error_projection_lock_8,
      eligibility: :parent_execution_error_eligibility_8,
      lock_ancestors: :parent_execution_error_lock_ancestors_8,
      cancel_timers: :parent_execution_error_cancel_timers_8,
      event: :parent_execution_error_event_8,
      dlq_landing: :parent_execution_error_dlq_landing_8,
      projection_update: :parent_execution_error_projection_update_8,
      parent_lookup: :parent_execution_error_parent_lookup_8
    },
    9 => %{
      projection_lock: :parent_execution_error_projection_lock_9,
      eligibility: :parent_execution_error_eligibility_9,
      lock_ancestors: :parent_execution_error_lock_ancestors_9,
      cancel_timers: :parent_execution_error_cancel_timers_9,
      event: :parent_execution_error_event_9,
      dlq_landing: :parent_execution_error_dlq_landing_9,
      projection_update: :parent_execution_error_projection_update_9,
      parent_lookup: :parent_execution_error_parent_lookup_9
    },
    10 => %{
      projection_lock: :parent_execution_error_projection_lock_10,
      eligibility: :parent_execution_error_eligibility_10,
      lock_ancestors: :parent_execution_error_lock_ancestors_10,
      cancel_timers: :parent_execution_error_cancel_timers_10,
      event: :parent_execution_error_event_10,
      dlq_landing: :parent_execution_error_dlq_landing_10,
      projection_update: :parent_execution_error_projection_update_10,
      parent_lookup: :parent_execution_error_parent_lookup_10
    }
  }

  @doc """
  Appends the EE-10 `ERROR`-transition steps onto `multi` — the shared,
  composable sink every engine-internal failure funnels into
  (`lib/letflow/design/req061-execution-error-handling.md` §3). Steps
  appended, in order:

    * `:execution_error_projection_lock` (only appended when
      `opts[:locked_projection]` is `nil`) — row-locks and fetches
      `instance_projections` by `error_args.instance_id`.
    * `:execution_error_eligibility` — pure check against the locked/passed-in
      projection: `:completed`/`:cancelled` -> `{:error, {:instance_terminal,
      status}}`; already `:error` -> `{:error, {:instance_already_error,
      error_detail}}` (AC5's own conflict shape, the mechanism the row-lock
      queueing establishes); `:active` -> proceeds.
    * `:execution_error_lock_ancestors` (GH #2709, decision 0061 rules 1-2) —
      for a sub-process child, locks the waiting parent group (the parent's
      projection, then its waiting token) `FOR KEY SHARE` via
      `Letflow.Engine.SubProcess.lock_waiting_parent/4`; a no-op for any
      other instance. Runs after the eligibility check (an ineligible
      landing takes no extra lock) and before the first write: the final
      projection UPDATE of this landing is the SECOND UPDATE of the row in
      the transaction (the event append is the first), and Postgres queues
      the foreign-key checks on the parent token and the parent projection
      for it, in an order fixed per tenant schema, so the group has to be
      held in the global order (parent projection, then token) beforehand
      or a parent cancel can deadlock against the landing. Key share
      because an `ERROR` landing never completes the child.
    * `:execution_error_cancel_timers` (GH #2830, decision 0061 rule 1) — cancels every `pending`
      timer of the instance (`TaskActivation.cancel_pending_timers/5`, reason `"instance_error"`,
      the same status-guarded statement the #2707 settle uses). Runs under the `P_x` lock held
      above, after the group lock and before the EXECUTION_ERROR append, so the timer class sits
      where `cancel_instance/3` takes it. The settle in `Letflow.Scheduler.fire_timer/2` stays for
      a timer armed after the landing.
    * `:execution_error_event` — `Letflow.EventStore.append/2`, one
      `EXECUTION_ERROR` event built from `error_args`. Runs **before** the
      projection update, matching `req052`'s own M6-before-M7 ordering
      rationale.
    * `:execution_error_dlq_landing` (REQ-177; skipped entirely when
      `opts[:dlq_landed_externally]` is `true`) — `Letflow.Dlq.enqueue/2`,
      one `dlq_entries` row built from `error_args` and the just-persisted
      `:execution_error_event` step's own event payload. Runs **after** the
      event (so its `full_reason` can be read back from the persisted
      event's own `payload["reason"]`, not re-derived from `error_args`) and
      **before** the projection update, so a DLQ-enqueue failure also
      prevents the projection from ever flipping to `:error` — see
      `lib/letflow/design/req177-dlq-hooks.md` §4.2.
    * `:execution_error_projection_update` — `InstanceProjection.update_changeset/2`
      (reused unchanged) with `%{status: :error, error_detail: <compact
      detail map>}`.

  `opts[:locked_projection]`: when the caller already holds a `SELECT ... FOR
  UPDATE` lock on this instance's `instance_projections` row within the
  *same* transaction, pass the already-fetched struct here to avoid a second,
  redundant lock/fetch. When absent (the default), this function performs its
  own lock+fetch as its first appended step.

  `opts[:dlq_landed_externally]` (REQ-177, defaults to `false`): set by a
  caller (`Letflow.Engine.land_service_task_exhaustion/2`) that already
  landed a `dlq_entries` row itself before calling into this function, so
  this function's own `:execution_error_dlq_landing` step is skipped rather
  than landing a second row for the same transition.

  Every write happens inside the *caller's* already-open `Ecto.Multi` — this
  function calls `Repo.transaction/1` nowhere in its own body (INV-EE61-7).
  """
  @spec append_multi(
          Multi.t(),
          error_args :: error_args(),
          opts :: [
            prefix: String.t(),
            locked_projection: InstanceProjection.t() | nil,
            dlq_landed_externally: boolean(),
            step_names: map(),
            on_ineligible: :error | :skip,
            propagate_to_parent: boolean(),
            parent_depth: non_neg_integer()
          ]
        ) :: Multi.t()
  def append_multi(%Multi{} = multi, error_args, opts)
      when is_map(error_args) and is_list(opts) do
    prefix = Keyword.get(opts, :prefix)
    locked_projection = Keyword.get(opts, :locked_projection)
    dlq_landed_externally = Keyword.get(opts, :dlq_landed_externally, false)
    step_names = Keyword.get(opts, :step_names, @error_step_names)
    on_ineligible = Keyword.get(opts, :on_ineligible, :error)
    propagate? = Keyword.get(opts, :propagate_to_parent, true)
    parent_depth = Keyword.get(opts, :parent_depth, 0)
    group_mode = if propagate?, do: :parent_update, else: :key_share

    multi
    |> maybe_lock_projection(error_args.instance_id, prefix, locked_projection, step_names)
    |> Multi.run(step_names.eligibility, fn _repo, changes ->
      check_eligibility(
        locked_projection || Map.fetch!(changes, step_names.projection_lock),
        on_ineligible
      )
    end)
    |> Multi.run(step_names.lock_ancestors, fn repo, _changes ->
      # D-204 P7: a landing that propagates to the waiting parent UPDATES the parent's own
      # projection row, so that row is locked FOR UPDATE from the start (an upgrade later would
      # wait behind a concurrent parent cancel's own request for the same row -- a deadlock).
      # The parent's TOKEN stays FOR KEY SHARE: the landing never completes the parent.
      SubProcess.lock_waiting_parent(repo, error_args.instance_id, prefix, group_mode)
    end)
    |> Multi.run(step_names.cancel_timers, fn repo, changes ->
      if skipped?(changes, step_names) do
        {:ok, nil}
      else
        cancel_pending_timers(repo, error_args.instance_id, prefix)
      end
    end)
    |> Multi.run(step_names.event, fn _repo, changes ->
      if skipped?(changes, step_names) do
        {:ok, nil}
      else
        projection = locked_projection || Map.fetch!(changes, step_names.projection_lock)
        append_execution_error_event(error_args, projection, prefix)
      end
    end)
    |> maybe_land_dlq_entry(error_args, prefix, dlq_landed_externally, step_names)
    |> Multi.run(step_names.projection_update, fn repo, changes ->
      case Map.fetch!(changes, step_names.eligibility) do
        :skipped ->
          {:ok, nil}

        %InstanceProjection{} = projection ->
          update_projection_to_error(repo, projection, error_args, prefix)
      end
    end)
    |> maybe_propagate_to_parent(error_args, prefix, step_names, parent_depth, propagate?)
  end

  # D-204 P7: the waiting parent of the instance that just landed in ERROR lands in ERROR as
  # well, with its own code. The parent is found through the waiting token (the same way the
  # group lock finds it), so an instance nobody waits for propagates to nobody.
  defp maybe_propagate_to_parent(
         %Multi{} = multi,
         _error_args,
         _prefix,
         _step_names,
         _parent_depth,
         false
       ),
       do: multi

  defp maybe_propagate_to_parent(
         %Multi{} = multi,
         error_args,
         prefix,
         step_names,
         parent_depth,
         true
       )
       when parent_depth < @max_parent_propagation_depth do
    multi
    |> Multi.run(step_names.parent_lookup, fn repo, _changes ->
      {:ok, SubProcess.find_waiting_parent_context(repo, error_args.instance_id, prefix)}
    end)
    |> Multi.merge(fn changes ->
      case Map.fetch!(changes, step_names.parent_lookup) do
        nil ->
          Multi.new()

        parent ->
          Multi.new()
          |> append_multi(
            parent_failure_args(parent, error_args),
            prefix: prefix,
            step_names: Map.fetch!(@step_names_by_level, parent_depth + 1),
            on_ineligible: :skip,
            parent_depth: parent_depth + 1
          )
      end
    end)
  end

  defp maybe_propagate_to_parent(%Multi{} = multi, _error_args, _prefix, _step_names, _depth, _),
    do: multi

  # The parent's own failure record: the child's failure is the reason, and the child's own
  # error type and reason travel with it.
  defp parent_failure_args(parent, child_error_args) do
    %{
      instance_id: parent.instance_id,
      error_type: :subprocess_child_failed,
      affected: {:node, parent.node_id},
      reason:
        "sub-process child #{child_error_args.instance_id} failed: #{child_error_args.reason}",
      variables: parent.variables,
      details: %{
        code: "SUB_PROCESS_CHILD_FAILED",
        child_instance_id: child_error_args.instance_id,
        child_error_type: to_string(child_error_args.error_type),
        child_reason: child_error_args.reason
      },
      labels: parent.labels,
      actor_id: child_error_args.actor_id,
      # The `event_idempotency.idempotency_key` index is schema-wide unique, so the parent's
      # landing needs a key of its own (derived, so a replay of the same command reuses it).
      idempotency_key:
        SubProcess.derive_parent_failure_key(
          child_error_args.idempotency_key,
          parent.instance_id
        )
    }
  end

  # D-204 P7: the landing was skipped (the instance is already terminal or already in ERROR).
  defp skipped?(changes, step_names), do: Map.get(changes, step_names.eligibility) == :skipped

  @doc """
  The step names of the landing at `level` of the propagation chain (D-204 P7).

  Level 0 is the landing of the instance itself (the historical names); level N is the landing
  of the Nth waiting parent above it. The names differ per level because the landings of a
  whole chain share one Multi, and an Ecto.Multi rejects a duplicate step name.
  """
  @spec step_names_for_level(non_neg_integer()) :: map()
  def step_names_for_level(level) when is_integer(level) and level >= 0 do
    if level == 0 do
      @error_step_names
    else
      Map.fetch!(@step_names_by_level, level)
    end
  end

  @doc """
  The failure record of the WAITING PARENT of a child that was CANCELLED (D-204 P7).

  The design record 9.3(c): "a child cancel or ERROR moves the parent to ERROR with a code, so
  the DLQ and retry of the pilot apply". A cancelled child never completes, so without this the
  parent would wait for ever.
  """
  @spec parent_cancel_args(map(), Ecto.UUID.t(), Ecto.UUID.t() | nil, String.t()) :: error_args()
  def parent_cancel_args(parent, child_instance_id, actor_id, idempotency_key) do
    %{
      instance_id: parent.instance_id,
      error_type: :subprocess_child_failed,
      affected: {:node, parent.node_id},
      reason: "sub-process child #{child_instance_id} was cancelled",
      variables: parent.variables,
      details: %{code: "SUB_PROCESS_CHILD_CANCELLED", child_instance_id: child_instance_id},
      labels: parent.labels,
      actor_id: actor_id,
      idempotency_key: SubProcess.derive_parent_failure_key(idempotency_key, parent.instance_id)
    }
  end

  # GH #2830 (decision 0061 rule 1): the landing cancels the instance's pending timers inside its own
  # transaction, under the P_x lock taken above. Same reason and statement as the #2707 settle.
  defp cancel_pending_timers(repo, instance_id, prefix) do
    TaskActivation.cancel_pending_timers(
      repo,
      instance_id,
      DateTime.utc_now(),
      "instance_error",
      prefix
    )
  end

  defp maybe_land_dlq_entry(%Multi{} = multi, _error_args, _prefix, true, _step_names), do: multi

  defp maybe_land_dlq_entry(%Multi{} = multi, error_args, prefix, false, step_names) do
    Multi.run(multi, step_names.dlq_landing, fn _repo, changes ->
      case Map.get(changes, step_names.event) do
        nil -> {:ok, nil}
        event -> land_execution_error_dlq_entry(event, error_args, prefix)
      end
    end)
  end

  # AC2: full_reason is read back directly off the just-persisted
  # EXECUTION_ERROR event's own decoded payload map -- Event.t()'s
  # payload field is already a string-keyed map by the time it comes back
  # from EventStore.append/2 (event.ex:84, event_store.ex:607-641,697-707),
  # so no Jason.decode!/1 call belongs here (design doc §0, §4.3).
  defp land_execution_error_dlq_entry(%{event: event}, error_args, prefix) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    dlq_attrs = %{
      entry_type: Map.get(error_args, :dlq_entry_type, "event"),
      reference_id: Map.get(error_args, :dlq_reference_id),
      instance_id: error_args.instance_id,
      # `reason` is the short-form varchar(255) column (design doc §4.3) --
      # `error_args.reason` is caller-supplied and not itself length-bounded
      # (e.g. a raised exception's message), so it is truncated to fit here;
      # `full_reason` (:text, unbounded) below carries the untruncated value.
      # Truncation must be by CODEPOINT count, not grapheme count:
      # Postgres's varchar(255) limit counts codepoints, while
      # String.slice/3 operates on grapheme clusters -- a string with
      # combining marks (e.g. NFD-decomposed Unicode) can have grapheme
      # length 255 but a codepoint count far above 255, which would raise
      # an unhandled DB length-violation exception inside this Multi.run
      # step. Ecto's own validate_length/3 also counts graphemes by
      # default, so it would not catch this either -- codepoint-based
      # truncation is the precise match for Postgres's varchar(n)
      # semantics.
      reason: error_args.reason |> String.codepoints() |> Enum.take(255) |> Enum.join(),
      full_reason: Map.fetch!(event.payload, "reason"),
      error_detail: Map.get(error_args, :details, %{}),
      first_failed_at: now,
      last_failed_at: now
    }

    case Dlq.enqueue(dlq_attrs, prefix: prefix) do
      {:ok, entry} -> {:ok, entry}
      {:error, changeset} -> {:error, {:dlq_enqueue_failed, changeset}}
    end
  end

  defp maybe_lock_projection(
         %Multi{} = multi,
         _instance_id,
         _prefix,
         %InstanceProjection{},
         _step_names
       ),
       do: multi

  defp maybe_lock_projection(%Multi{} = multi, instance_id, prefix, nil, step_names) do
    Multi.run(multi, step_names.projection_lock, fn repo, _changes ->
      fetch_and_lock_projection(repo, instance_id, prefix)
    end)
  end

  # Same lock/fetch shape as complete_task/3's own M2
  # (fetch_and_lock_instance_projection/3) and cancel_instance/3's own M2
  # (fetch_and_lock_instance_projection_for_cancel/3) -- Ecto's lock/2 query
  # composition, never a hand-written SQL string (INV-7).
  defp fetch_and_lock_projection(repo, instance_id, prefix) do
    InstanceProjection
    |> where([p], p.instance_id == ^instance_id)
    |> lock("FOR UPDATE")
    |> repo.one(prefix: prefix)
    |> case do
      nil -> {:error, {:instance_not_found}}
      %InstanceProjection{} = projection -> {:ok, projection}
    end
  end

  @spec check_eligibility(InstanceProjection.t(), :error | :skip) ::
          {:ok, InstanceProjection.t() | :skipped} | eligibility_error()
  defp check_eligibility(%InstanceProjection{status: status} = projection, :error) do
    cond do
      status in [:completed, :cancelled] -> {:error, {:instance_terminal, status}}
      status == :error -> {:error, {:instance_already_error, projection.error_detail}}
      true -> {:ok, projection}
    end
  end

  # D-204 P7: the tolerant form. The landing of a WAITING PARENT uses it: a parent that was
  # cancelled, or that has already failed, must not roll back the failure of the child that
  # caused it — the child's own landing is the one that has to stand.
  defp check_eligibility(%InstanceProjection{status: status} = projection, :skip) do
    cond do
      status in [:completed, :cancelled] -> {:ok, :skipped}
      status == :error -> {:ok, :skipped}
      true -> {:ok, projection}
    end
  end

  # AC1's four mandatory fields (error_type, affected, reason, variables),
  # all read back verbatim from this one event's payload
  # (lib/letflow/design/req061-execution-error-handling.md §9).
  defp append_execution_error_event(error_args, %InstanceProjection{} = projection, prefix) do
    # Decision 0062 R7a: the labels belong to `variables`; a caller that does not pass them
    # holds the locked projection's variables, so the projection's labels are the match.
    labels = Map.get(error_args, :labels, projection.variable_labels)

    payload =
      %{
        error_type: to_string(error_args.error_type),
        affected: encode_affected(error_args.affected),
        reason: error_args.reason,
        variables: error_args.variables,
        details: Map.get(error_args, :details, %{})
      }
      |> VariableLabels.put_label_field(:labels, labels)
      |> Jason.encode!()

    event_attrs = %{
      instance_id: error_args.instance_id,
      event_type: "EXECUTION_ERROR",
      payload: payload,
      actor_id: error_args.actor_id,
      idempotency_key: error_args.idempotency_key
    }

    # GH #2577 (D-2): a key claimed by another request is reuse. No payload is returned, and
    # the Multi fails before update_projection_to_error runs on the aborted connection.
    case EventStore.append(event_attrs, prefix: prefix) |> IdempotentReplay.fresh() do
      {:ok, result} -> {:ok, result}
      {:error, {:idempotent_replay, _original}} -> {:error, :idempotency_key_reuse}
      {:error, reason} -> {:error, {:event_append_failed, reason}}
    end
  end

  # error_detail (design doc §8) deliberately excludes the variable-map
  # snapshot -- that lives in the EXECUTION_ERROR event's own payload above,
  # the durable, append-only audit record. error_detail is a current-state
  # summary column only.
  defp update_projection_to_error(repo, %InstanceProjection{} = projection, error_args, prefix) do
    error_detail = %{
      "error_type" => to_string(error_args.error_type),
      "affected" => encode_affected(error_args.affected),
      "reason" => error_args.reason,
      "occurred_at" => DateTime.utc_now() |> DateTime.to_iso8601(),
      "details" => Map.get(error_args, :details, %{})
    }

    projection
    |> InstanceProjection.update_changeset(%{status: :error, error_detail: error_detail})
    |> repo.update(prefix: prefix)
  end

  defp encode_affected({:node, node_id}), do: %{"kind" => "node", "node_id" => node_id}
  defp encode_affected({:field, field}), do: %{"kind" => "field", "key" => field}
end
