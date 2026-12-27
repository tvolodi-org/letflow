defmodule Letflow.Scheduler.ModuleReminderSweep do
  @moduledoc """
  The generic per-tenant reminder hook (REQ-754 criterion 2).

  A module that wants the platform to remind its tenants declares, in its own manifest, the
  optional key `reminder_function: {module, function}` (see
  `t:Letflow.Modules.Module.manifest/0`). The pair names the module's own entry point: the
  declaring module itself or a module under its namespace, and a function exported with arity 2.
  `Letflow.Modules.Catalog.reminder_function/1` resolves it; an entry that breaks one of those
  rules is skipped and logged there, so a misconfigured declaration never runs module code.

  This sweep is the CALLER of those functions, and the only place the platform applies a module's
  reminder: for every module installed and ACTIVE in the tenant schema it calls the declared
  function as `function(prefix, now)` — the tenant's own prefix and the sweep's clock, never a
  tenant id read from a query result (INV-1).

  ## Shape (the same shape as `Letflow.Scheduler.ScheduledJobSweep`)

  A plain context module: no process, no state, no supervisor child, no `Task`. The Poller calls
  `run/2` once per tenant schema inside its own `run_sweep/4`.

  ## The cadence

  The sweep runs at most once per hour: `due?/2` is the decision, and the Poller owns the one
  timestamp of the pass (the same shape as `Letflow.Scheduler.retention_due?/1` and
  `Letflow.Instances.AbandonedStartSweep.due?/1`). The pass covers every tenant schema in one
  go, so every tenant is swept at most once per hour.

  ## Never raises (INV-8)

  A module's function that raises is logged and skipped: the sweep continues with the next
  module of the same tenant, and the next tenant is a separate task of the Poller. A schema that
  cannot be read at all answers `:ok` as well.
  """

  import Ecto.Query, only: [from: 2]

  require Logger

  alias Letflow.Modules.Catalog
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo

  @interval_seconds 3_600

  @doc """
  True while the sweep is due: it never ran, or its last run is at least an hour old.

  `last_run_at` is the timestamp of the last pass (the Poller's own state); `now` is the clock
  (the real one when the caller passes none).
  """
  @spec due?(DateTime.t() | nil, DateTime.t()) :: boolean()
  def due?(last_run_at, now \\ DateTime.utc_now())

  def due?(nil, _now), do: true

  def due?(%DateTime{} = last_run_at, %DateTime{} = now),
    do: DateTime.diff(now, last_run_at, :second) >= @interval_seconds

  @doc """
  Runs the reminder function of every module installed and active in the tenant schema `prefix`.

  `opts`:

    * `:reminder_function` — the resolver, `(module_id -> {:ok, {module, function}} |
      {:error, :not_found})`; the default is `Letflow.Modules.Catalog.reminder_function/1`. A seam
      for the tests only; the Poller never passes it.

  Always returns `:ok`: a module's function that raises is logged and the sweep goes on.
  """
  @spec run(String.t(), DateTime.t(), keyword()) :: :ok
  def run(prefix, now \\ DateTime.utc_now(), opts \\ []) when is_binary(prefix) do
    resolver = Keyword.get(opts, :reminder_function, &Catalog.reminder_function/1)

    for module_id <- installed_module_ids(prefix) do
      call_reminder(resolver, module_id, prefix, now)
    end

    :ok
  rescue
    _exception -> :ok
  catch
    _kind, _reason -> :ok
  end

  # The module ids of the tenant's own schema, active installs only (a soft uninstall keeps the
  # row with status :uninstalled and must not be reminded).
  defp installed_module_ids(prefix) do
    Repo.all(
      from(t in TenantModule,
        where: t.status == :active,
        select: t.module_id,
        order_by: [asc: t.module_id]
      ),
      prefix: prefix
    )
  end

  defp call_reminder(resolver, module_id, prefix, now) do
    case resolver.(module_id) do
      {:ok, {module, function}} ->
        try do
          apply(module, function, [prefix, now])
        rescue
          error ->
            Logger.warning("module reminder function failed",
              module_id: module_id,
              module: inspect(module),
              function: function,
              error: Exception.message(error)
            )
        catch
          _kind, _reason -> :ok
        end

      _other ->
        :ok
    end
  end
end
