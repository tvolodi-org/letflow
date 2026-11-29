defmodule Letflow.TenantProvisioning.SchemaAccess do
  @moduledoc """
  T-3248: the one place a per-tenant background sweep asks whether a tenant's
  Postgres schema is still there.

  A tenant's schema is dropped by `Letflow.TenantPurge` (REQ-580). The purge drops
  the schema AND deletes the `tenant_schemas` registration row in ONE transaction,
  so a poller that holds a schema list read a moment earlier can still name a
  tenant whose schema is already gone: the query then raises `Postgrex.Error`
  with the PostgreSQL code `:undefined_table` ("relation service_task_dispatches
  does not exist"). On QA that crashed the service-task dispatch poller and made
  the scheduler's own sweeps write a warning per tick for every purged runner
  tenant -- a log storm, since the runner purges its own tenants at the end of
  every run.

  `with_tenant_schema/2` is the shared shape every such sweep uses:

    * the schema is gone and the tenant is no longer registered (purged) or no
      longer active -> `:gone`: the sweep skips the tenant and writes ONE debug
      line. No error log, no crash, no restart, and the other tenants are served.
    * the schema is gone but the tenant IS still registered and active ->
      `{:error, :schema_unavailable}` plus an ERROR log line: a real defect (the
      schema of a live tenant vanished), never swallowed.
    * any other exception -> re-raised unchanged, so the sweep's own handling
      stays in charge of it.

  `classify_error/2` is the same classification for a call site that already has
  its own broad `rescue` (the script dispatcher, the record-trigger worker, the
  notification step runner): it answers `:gone`, `:schema_unavailable` or
  `:other` and writes the same log line the wrapper writes.

  ## The tenant prefix comes from the registry only

  The schema name is never taken from a request, a row or a caller: the sweeps
  iterate the `tenant_schemas` registry (`Letflow.TenantProvisioning.Registration`),
  and the helper's own status check reads that same registry. Nothing here
  interpolates a schema name into SQL (INV-7).

  ## The status check

  `still_expected?/1` asks the registry and the tenant row: a registration row
  for the schema name, and a tenant that is not `:inactive`. A purged tenant has
  no registration row at all (the purge deletes it), so it is `:gone`. A tenant
  that is registered and active while its schema is gone is a defect and is
  logged as one. A failed check answers "yes" (the conservative side): the
  defect is logged instead of being swallowed.
  """

  require Logger

  alias Letflow.Identity.Tenant
  alias Letflow.Repo
  alias Letflow.TenantProvisioning.Registration

  # The PostgreSQL codes that mean "the schema or the relation is not there".
  # `:undefined_table` is the one QA saw ("relation service_task_dispatches does
  # not exist"); `:invalid_schema_name` and `:undefined_schema` are the other
  # shapes the same condition takes (a schema that never existed, a schema that
  # was dropped while a query was in flight).
  @gone_codes [:undefined_table, :undefined_schema, :invalid_schema_name]

  @type outcome :: :gone | :schema_unavailable | :other
  @type result :: {:ok, term()} | :gone | {:error, :schema_unavailable}

  @doc """
  Runs `fun` for `tenant_schema` and folds a missing schema into one of three
  outcomes. See the moduledoc for the three cases.
  """
  @spec with_tenant_schema(String.t(), (-> term())) :: result()
  def with_tenant_schema(tenant_schema, fun)
      when is_binary(tenant_schema) and is_function(fun, 0) do
    {:ok, fun.()}
  rescue
    error ->
      case classify_error(tenant_schema, error) do
        :gone -> :gone
        :schema_unavailable -> {:error, :schema_unavailable}
        :other -> reraise error, __STACKTRACE__
      end
  end

  @doc """
  Classifies an exception raised by a per-tenant operation: `:gone` (the schema is
  legitimately gone -- one debug line), `:schema_unavailable` (the schema is missing
  for a tenant that is still registered and active -- one error line) or `:other`
  (not a missing schema at all -- the caller keeps its own handling).
  """
  @spec classify_error(String.t(), Exception.t()) :: outcome()
  def classify_error(tenant_schema, error) when is_binary(tenant_schema) do
    if gone_error?(error) do
      if still_expected?(tenant_schema) do
        Logger.error(
          "tenant schema is missing for a registered, active tenant",
          schema: tenant_schema,
          reason: :schema_unavailable
        )

        :schema_unavailable
      else
        Logger.debug(
          "tenant schema is gone, skipping the tenant",
          schema: tenant_schema,
          reason: :schema_unavailable
        )

        :gone
      end
    else
      :other
    end
  end

  defp gone_error?(%Postgrex.Error{postgres: %{code: code}}), do: code in @gone_codes
  defp gone_error?(_error), do: false

  defp still_expected?(tenant_schema) do
    case Repo.get_by(Registration, schema_name: tenant_schema) do
      %Registration{tenant_id: tenant_id} -> tenant_active?(tenant_id)
      _other -> false
    end
  rescue
    _error -> true
  end

  defp tenant_active?(tenant_id) do
    case Repo.get(Tenant, tenant_id) do
      %Tenant{status: :inactive} -> false
      %Tenant{} -> true
      nil -> false
    end
  end
end
