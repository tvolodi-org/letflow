defmodule Letflow.Engine.ServiceTaskDispatcher.Poller do
  @moduledoc """
  Supervised `GenServer` ticker for REQ-214's SERVICE_TASK dispatch
  orchestration. Mirrors `Letflow.Scheduler.Poller`'s shape (design
  `lib/letflow/design/service_task_dispatcher.md` §7) at the scope this
  requirement needs — no REQ-188/194/199/201-style feature accretion
  (retention, metrics, alerts, ordering all belong to
  `Letflow.Scheduler.Poller` specifically and are not duplicated here).

  `init/1` schedules its first `:tick` message with ZERO delay, so a
  restart catches up on missed dispatches with no special-cased recovery
  logic — identical rationale to `Letflow.Scheduler.Poller`.

  ## Boot-gating (design §8, INV-STD-7)

  This `GenServer`'s own first tick queries `Letflow.Repo` from a process
  no test process is an ancestor of — under `Ecto.Adapters.SQL.Sandbox`'s
  default `:manual` mode (this project's test mode) that raises
  `DBConnection.OwnershipError` on every tick, repeatedly, until the
  supervisor's restart intensity is exceeded and `Letflow.Supervisor` (and
  everything under it, including `Letflow.Repo`) shuts down — the exact
  same hazard `Letflow.Scheduler.Poller`'s own `:start_scheduler` gate
  exists to prevent (`lib/letflow/application.ex`'s `scheduler_children/0`
  comment). This module carries the identical hazard and MUST use the
  identical gating convention — but a NEW, distinct config key,
  `:start_service_task_dispatcher`, not a reuse of `:start_scheduler` (the
  two pollers are independent concerns with independent poll cadences,
  per REQ-214's own text — `lib/letflow/application.ex`'s
  `service_task_dispatcher_children/0`).

  `config :letflow, :service_task_dispatcher, [...]`
  (`Letflow.Engine.ServiceTaskDispatcher`'s own accessors) is read fresh on
  every tick, so a runtime override takes effect on the very next tick.
  Jitter is applied only to the inter-tick scheduling delay, never to any
  `next_attempt_at` value.

  ## Stuck-advance sweep (GH #2688 / REQ-513)

  Each tick also runs `StuckSweep.run_all/4`, gated to at most one sweep per
  `stuck_advance_sweep_interval_ms` and skipped entirely while `stuck_advance_mode` is `:off`
  (the default). Per-tenant keyset cursors and the tenant rotation live in this process's state
  only; a restart starts the walk over.

  ## A tenant whose schema is gone (T-3248)

  The schema list is read once per tick, so a tenant purged in between (the purge drops the
  schema and deletes its registration row in one transaction) can still be named by the list
  this tick iterates. The query then raises `Postgrex.Error` with the code `:undefined_table`
  -- which crashed this process (and with it the dispatch of every other tenant) until
  T-3248. `poll_schemas/1` now runs every tenant's poll through
  `Letflow.TenantProvisioning.SchemaAccess.with_tenant_schema/2`: a purged tenant is skipped
  quietly (one debug line, no error log, no crash, the other tenants are served), while a
  tenant that is still registered and active without its schema is a real defect and is
  logged as an error.

  ## A tenant whose poll raises (T-5444)

  Any other raise out of one tenant's poll is rescued per tenant: it is logged (schema and
  exception module only), that tenant is skipped for this tick and the others are served.
  This process is shared by every tenant; a crash loop in it trips the pollers breaker.

  ## One tenant never waits for another (T-5445)

  A tick does not poll in this process. Each tenant's poll runs in its own task, at most one
  per tenant and `max_concurrent_tenants` at a time; a tenant whose host does not answer
  keeps one task busy and the other tenants are served. Tenants that found no free slot
  wait in a queue and are started, oldest first, as tasks finish.
  """

  use GenServer

  require Logger

  alias Letflow.Engine.ServiceTaskDispatcher
  alias Letflow.Engine.ServiceTaskDispatcher.StuckSweep
  alias Letflow.Repo
  alias Letflow.TenantProvisioning.Registration
  alias Letflow.TenantProvisioning.SchemaAccess

  import Ecto.Query

  @type state :: %{
          optional(:task_supervisor) => pid(),
          optional(:running) => %{reference() => String.t()},
          optional(:queue) => [String.t()],
          last_tick_started_at: DateTime.t() | nil,
          last_sweep_at: DateTime.t() | nil,
          stuck_cursors: %{String.t() => StuckSweep.cursor()},
          sweep_rotation: non_neg_integer()
        }

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(_opts) do
    GenServer.start_link(__MODULE__, initial_state(), name: __MODULE__)
  end

  @impl true
  def init(state) do
    # Linked: the per-tenant tasks stop when this process stops.
    {:ok, task_supervisor} = Task.Supervisor.start_link()
    Process.send_after(self(), :tick, 0)

    {:ok, Map.merge(state, %{task_supervisor: task_supervisor, running: %{}, queue: []})}
  end

  @impl true
  def handle_info(:tick, state) do
    now = DateTime.utc_now()

    new_state =
      case fetch_tenant_schemas() do
        {:ok, schemas} ->
          state = enqueue(state, schemas)

          %{maybe_sweep(state, schemas, now) | last_tick_started_at: now}

        :error ->
          %{state | last_tick_started_at: now}
      end

    schedule_next_tick()

    {:noreply, new_state}
  end

  def handle_info({ref, _result}, state) when is_reference(ref) do
    Process.demonitor(ref, [:flush])
    {:noreply, finished(state, ref)}
  end

  def handle_info({:DOWN, ref, :process, _pid, _reason}, state),
    do: {:noreply, finished(state, ref)}

  # A tenant already running or queued is not added again.
  defp enqueue(%{task_supervisor: _} = state, schemas) do
    busy = Map.values(state.running)
    waiting = Enum.filter(state.queue, &(&1 in schemas))
    new = Enum.reject(schemas, &(&1 in busy or &1 in waiting))

    start_queued(%{state | queue: waiting ++ new})
  end

  # A state with no task supervisor is not the running process (`init/1` adds it): it is
  # `handle_info/2` called as a plain function on `initial_state/0`, which polls in the caller.
  defp enqueue(state, schemas) do
    _ = poll_schemas(schemas)
    state
  end

  defp finished(state, ref),
    do: start_queued(%{state | running: Map.delete(state.running, ref)})

  defp start_queued(%{queue: [schema | rest]} = state) do
    if map_size(state.running) < ServiceTaskDispatcher.max_concurrent_tenants() do
      task =
        Task.Supervisor.async_nolink(state.task_supervisor, fn -> poll_schemas([schema]) end)

      start_queued(%{state | queue: rest, running: Map.put(state.running, task.ref, schema)})
    else
      state
    end
  end

  defp start_queued(state), do: state

  @doc """
  One tick over `schemas`: polls the due dispatches of every tenant.

  A tenant whose schema was purged between the schema list and the query is skipped
  quietly (T-3248): one debug line, no error log, no crash of this process, and the
  other tenants of the list are served. A tenant whose schema is missing while it is
  still registered and active is a real defect -- it is logged as an error by
  `Letflow.TenantProvisioning.SchemaAccess` and that tenant is skipped for this tick
  only, so the other tenants are still served.

  Returns one `{schema, outcome}` pair per tenant: `:served` (the poll ran),
  `:gone` (the schema is gone and the tenant is purged), `:schema_unavailable`
  (the schema is missing for a registered, active tenant) or `:failed` (the poll
  raised for another reason).
  """
  @spec poll_schemas([String.t()]) ::
          [{String.t(), :served | :gone | :schema_unavailable | :failed}]
  def poll_schemas(schemas) when is_list(schemas) do
    Enum.map(schemas, fn schema_name -> {schema_name, poll_schema(schema_name)} end)
  end

  defp poll_schema(schema_name) do
    case SchemaAccess.with_tenant_schema(schema_name, fn ->
           ServiceTaskDispatcher.poll_and_dispatch(schema_name)
         end) do
      {:ok, _result} -> :served
      :gone -> :gone
      {:error, :schema_unavailable} -> :schema_unavailable
    end
  rescue
    exception -> report_failed_tenant(schema_name, exception.__struct__)
  catch
    kind, _value -> report_failed_tenant(schema_name, kind)
  end

  defp report_failed_tenant(schema_name, raised) do
    Logger.error(
      "service_task poll failed for a tenant: tenant_schema=#{schema_name} " <>
        "exception=#{inspect(raised)}"
    )

    :failed
  end

  @doc false
  @spec initial_state() :: state()
  def initial_state do
    %{last_tick_started_at: nil, last_sweep_at: nil, stuck_cursors: %{}, sweep_rotation: 0}
  end

  # GH #2688 / REQ-513: the stuck-`advanced` sweep, at most once per
  # `stuck_advance_sweep_interval_ms`, and only when its mode is not `:off`. The tenant order
  # rotates each sweep so a budget spent on early tenants cannot starve the later ones.
  defp maybe_sweep(state, schemas, now) do
    mode = ServiceTaskDispatcher.stuck_advance_mode()

    if mode != :off and sweep_due?(state.last_sweep_at, now) do
      cursors =
        schemas
        |> rotate(state.sweep_rotation)
        |> StuckSweep.run_all(state.stuck_cursors, now, mode)
        |> Map.take(schemas)

      %{
        state
        | last_sweep_at: now,
          stuck_cursors: cursors,
          sweep_rotation: state.sweep_rotation + 1
      }
    else
      state
    end
  end

  defp sweep_due?(nil, _now), do: true

  defp sweep_due?(last, now),
    do:
      DateTime.diff(now, last, :millisecond) >=
        ServiceTaskDispatcher.stuck_advance_sweep_interval_ms()

  defp rotate([], _n), do: []

  defp rotate(schemas, n) do
    {head, tail} = Enum.split(schemas, rem(n, length(schemas)))
    tail ++ head
  end

  defp tenant_schemas do
    Registration
    |> where([r], not is_nil(r.migrations_applied_at))
    |> where([r], is_nil(r.paused_at))
    |> select([r], r.schema_name)
    |> Repo.all()
  end

  # Mirrors Letflow.Scheduler.Poller's own fetch_tenant_schemas/0 -- a
  # fully-unreachable database must not crash this GenServer.
  defp fetch_tenant_schemas do
    {:ok, tenant_schemas()}
  rescue
    _error -> :error
  end

  defp schedule_next_tick do
    delay = ServiceTaskDispatcher.poll_interval_ms() + jitter_extra_ms()
    Process.send_after(self(), :tick, delay)
  end

  defp jitter_extra_ms do
    case ServiceTaskDispatcher.jitter_ms() do
      0 -> 0
      jitter_ms -> :rand.uniform(jitter_ms + 1) - 1
    end
  end
end
