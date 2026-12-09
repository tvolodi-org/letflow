defmodule Letflow.Scheduler.MaintenancePlanSweep do
  @moduledoc """
  M-7 C (REQ-922, BP-MAINTENANCE-27, owner D-269): the DAILY SWEEP of the maintenance period plans. Once a
  day per tenant, from a night hour of the tenant's own zone, the system runs the same engine a planner
  runs by hand (`Letflow.Modules.Maintenance.Plans.run/2`) and so makes the due preventive orders.

  A scheduled start path with no human caller, so it has the least authority it can have: the actor is the
  platform sentinel (`Letflow.EventStore.platform_actor_id/0`) with `actor_kind: "system"` (the audit rows
  name no actor, decision 0094 (d)), it passes NO activator and NO roles (it can never activate the order
  definition, `Orders.activator?/1`), and the only writer it reaches is `Orders.create/3` plus the plan's
  own due rows. No permission atom, no route, no migration.

  ## Configuration (`config :letflow, :maintenance_plan_sweep, [...]`, read fresh on every call)

  | Key | Meaning | Default |
  |---|---|---|
  | `enabled` | the sweep runs at all (only the boolean `true`) | `false` -- a new flag defaults off |
  | `hour` | the local hour (0..23, tenant zone) from which the day's sweep may run | `2` |
  | `interval_minutes` | minutes between two checks on one node | `15` |
  | `batch` | the most entries ONE call makes (1..100): keeps one call inside the Poller's task bound | `20` |

  A node that was down at the hour sweeps at its first check after it ("hour reached and day not done").
  The caps of REQ-916 hold per tenant DAY across batches (`Plans.sweep_day/3`).

  `run/2` never raises. A tenant with no plan writes nothing at all.
  """

  require Logger

  alias Letflow.EventStore
  alias Letflow.Identity.TenantTimezone
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @default_hour 2
  @default_interval 15
  @default_batch 20

  @doc "Is the sweep on? Only the boolean `true` turns it on."
  @spec enabled?() :: boolean()
  def enabled?, do: config()[:enabled] == true

  @doc "The local hour from which the day's sweep may run."
  @spec hour() :: 0..23
  def hour do
    case config()[:hour] do
      h when is_integer(h) and h in 0..23 -> h
      _ -> @default_hour
    end
  end

  @doc "Minutes between two checks."
  @spec interval_minutes() :: pos_integer()
  def interval_minutes do
    case config()[:interval_minutes] do
      n when is_integer(n) and n > 0 -> n
      _ -> @default_interval
    end
  end

  @doc "The most entries one call makes."
  @spec batch() :: 1..100
  def batch do
    case config()[:batch] do
      n when is_integer(n) and n in 1..100 -> n
      _ -> @default_batch
    end
  end

  @doc "Is a check due? `nil` (never run on this node) is due."
  @spec due?(DateTime.t() | nil) :: boolean()
  def due?(nil), do: true

  def due?(%DateTime{} = last_run_at),
    do: DateTime.diff(DateTime.utc_now(), last_run_at, :second) >= interval_minutes() * 60

  @doc """
  One check for ONE tenant schema. `opts`: `:now` (a `DateTime`, tests only). Returns `{:ran, summary}` or
  `{:skipped, reason}`; never raises.
  """
  @spec run(String.t(), keyword()) :: {:ran, map()} | {:skipped, atom()}
  def run(prefix, opts \\ []) when is_binary(prefix) do
    now = Keyword.get(opts, :now) || DateTime.utc_now()

    with :ok <- check(enabled?(), :disabled),
         :ok <- check(flag().enabled?(), :module_disabled),
         :ok <- check(installed?(prefix), :not_installed),
         {:ok, zone} <- zone_of(prefix),
         {:ok, today} <- local_today(now, zone),
         :ok <- check(hour_reached?(now, zone), :not_yet),
         :ok <- check(plans().planned?(prefix), :no_plan) do
      locked(prefix, fn -> sweep(prefix, today, zone) end)
    end
  rescue
    error -> failed(prefix, error)
  catch
    kind, _reason -> failed(prefix, kind)
  end

  defp check(true, _reason), do: :ok
  defp check(_other, reason), do: {:skipped, reason}

  defp failed(prefix, what) do
    name = if is_exception(what), do: what.__struct__, else: what
    Logger.warning("maintenance plan sweep failed", schema: prefix, error: inspect(name))
    {:skipped, :error}
  end

  defp sweep(prefix, today, zone) do
    day = plans().sweep_day(prefix, today, zone)

    if day.done? do
      {:skipped, :done_today}
    else
      limit = min(batch(), plans().cap_per_run(prefix) - day.used_total)

      {:ok, summary} =
        plans().run(prefix, %{
          actor_id: EventStore.platform_actor_id(),
          actor_kind: "system",
          today: today,
          trigger: "sweep",
          budget: %{limit: max(limit, 0), used_by_class: day.used_by_class}
        })

      {:ran, summary}
    end
  end

  # A per-tenant session advisory TRY-lock: two nodes never sweep one tenant at once. The lock lives on
  # the checked-out connection, so a task killed at the Poller bound drops it with the connection.
  defp locked(prefix, fun) do
    Repo.checkout(fn ->
      key = "maintenance_plan_sweep:" <> prefix

      case Repo.query!("SELECT pg_try_advisory_lock(hashtextextended($1, 0))", [key]) do
        %{rows: [[true]]} ->
          try do
            fun.()
          after
            Repo.query("SELECT pg_advisory_unlock(hashtextextended($1, 0))", [key])
          end

        _ ->
          {:skipped, :busy}
      end
    end)
  end

  defp installed?(prefix),
    do:
      match?(
        %TenantModule{},
        Repo.get_by(TenantModule, [module_id: "maintenance", status: :active], prefix: prefix)
      )

  defp zone_of(prefix) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix) do
      {:ok, TenantTimezone.of_tenant_id(tenant_id)}
    else
      _ -> {:skipped, :no_tenant}
    end
  end

  defp local_today(now, zone) do
    case Repo.query("SELECT ($1::timestamptz AT TIME ZONE $2)::date", [now, zone]) do
      {:ok, %{rows: [[%Date{} = date]]}} -> {:ok, date}
      _ -> {:skipped, :invalid_timezone}
    end
  end

  defp hour_reached?(now, zone) do
    case TenantTimezone.local_time(now, zone) do
      {:ok, %Time{hour: h}} -> h >= hour()
      _ -> false
    end
  end

  # The maintenance module's files are named by config, not by a compile-time edge: only the module
  # catalog may reference a module subdirectory (decision 0039 D3, `mix letflow.check_boundaries`).
  defp flag, do: Application.fetch_env!(:letflow, :maintenance_plan_ports)[:flag]
  defp plans, do: Application.fetch_env!(:letflow, :maintenance_plan_ports)[:plans]

  defp config, do: Application.get_env(:letflow, :maintenance_plan_sweep, [])
end
