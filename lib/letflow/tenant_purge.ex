defmodule Letflow.TenantPurge do
  @moduledoc """
  REQ-580 / GH #3292 / REQ-572 / decision 0072 D4 (QA only): the one place that purges a tenant.

  A deactivated provisioned tenant whose retention has run out loses its data: the tenant schema is
  dropped (with every aside copy a restore left of it, `Letflow.TenantPurge.Aside`), its registration, login-directory and global-table rows are deleted, the `tenants` row is
  kept (id, slug, `idp_realm_id`, status `:inactive`, `display_name` set to `"purged"`) and its
  `tenant_lifecycles` row is marked `deleted` with `purged_at`. Everything runs in one transaction
  under the per-tenant advisory lock of `Letflow.TenantProvisioner`; a failure rolls it all back and
  answers `{:error, :purge_failed}`.

  ## Eligibility (each failure is `{:error, :not_eligible}` and writes nothing)

  The tenants row is `:inactive`, the lifecycle is `suspended` or `expired`, neither
  `tenants.tenant_type` nor the lifecycle `tier` is `production`, and the retention has run out:
  `now >= reference + retention_days`, where the reference is `expires_at` for an `expired` tenant and
  `deletion_requested_at` otherwise (nil: not eligible). `retention_days` is a setting
  (`LETFLOW_PROVISIONER_RETENTION_DAYS`, default 30, `Letflow.TenantProvisioner.Config`). A platform
  tenant, an unknown id and a tenant without a lifecycle row are all `{:error, :not_found}`. A purged
  tenant answers `{:ok, :already_purged}` and nothing is written (idempotent).

  An OPERATOR tenant (one the operator registered: a lifecycle row with the tier `operator`, T-4525)
  is purged by the operator's own rule, not by the provisioner's: only the platform route may purge
  it, it must be `:inactive` and a `test` tenant, and the retention counts from the deactivation
  (`tenants.updated_at`, T-2747).

  ## Invariants

  * INV-1/6: the schema name is derived from the id of the LOCKED lifecycle row, never from the
    request. The only interpolations into SQL are that name (`"tenant_" <> 32 hex`) and the names of
    its aside copies, each matched whole by `Letflow.TenantPurge.Aside.parse/1` (INV-7).
  * INV-2/5: unknown, platform and unprovisioned tenants are the same atom, so HTTP bodies are equal.
  * INV-8: every raise is rescued at the boundary and logged as exception class plus tenant id only.
  * INV-10: the platform route is PLATFORM-scope; the provisioner route is the write credential.
  * The realm is deleted by infra's reaper only when `GET /admin/v1/tenants/:id` shows `purged_at`.
    The row in `tenant_lifecycles` is never deleted, so the slug and hostname stay reserved.

  ## Compensation of a failed creation (T-3233)

  `compensate_creation/1` is the one purge that skips the eligibility and the retention: it undoes a
  tenant whose creation chain ended in a terminal failure (a schema and a `tenant_schemas` row, no
  onboarding or lifecycle rows). It is NOT a route and not a trigger a caller names: its only callers
  are `Letflow.PlatformFunctions.CreationCompensation` (the process chain, which proves the instance
  itself created the tenant) and `Letflow.TenantProvisioner` (the old create path, same proof by the
  `:created` outcome). It never touches the platform tenant, drops the schema through the same
  `purge_rows/6` as every purge, and leaves the same markers (lifecycle `deleted` with `purged_at`,
  slug and hostname reserved).

  ## Not designed here

  Backups and replicas (a purge does not erase from them), multi-node, early erasure, production
  tenants. The scheduled sweep is `Letflow.TenantProvisioner.Sweep`, which calls this function with
  `trigger: :sweep` and an injected clock `now:`. QA only.
  """

  import Ecto.Query, only: [from: 2, where: 3]

  require Logger

  alias Letflow.Audit
  alias Letflow.Identity.Tenant
  alias Letflow.PlatformTenant
  alias Letflow.Repo
  alias Letflow.TenantProvisioner
  alias Letflow.TenantProvisioner.Config
  alias Letflow.TenantProvisioner.Lifecycle
  alias Letflow.TenantProvisioning
  alias Letflow.TenantPurge.Aside

  @type trigger :: :provisioner | :platform_admin | :sweep | :compensation
  @type result ::
          {:ok, :purged | :already_purged}
          | {:error, :not_found | :not_eligible | :purge_failed}

  # Global tables holding a tenant's rows, as {table, column}. Fixed at compile time (no names from
  # input). Order: the rollout outcomes reference entity_column_promotions, so they go first.
  # The fleet driver's per-tenant outcomes (RU-S6) reference the tenant by an FK without cascade, so they go too.
  # Kept on purpose: tenant_lifecycles, onboarding_registry (reserve slug and hostname),
  # event_history_retirement_outcomes (counts only, no personal data), tenants (by id).
  @removed_tables [
    {"platform_migration_rollout_outcomes", :tenant_id},
    {"platform_module_rollout_outcomes", :tenant_id},
    {"entity_column_promotions", :tenant_id},
    {"secrets", :tenant_id},
    {"tenant_memberships", :tenant_id},
    {"public_read_handles", :tenant_id},
    {"entity_constraint_activations", :tenant_id},
    {"solution_pack_installs", :tenant_id},
    {"solution_pack_artefact_bases", :tenant_id},
    {"pack_update_resolutions", :tenant_id},
    {"service_catalog", :owner_tenant_id},
    {"tenant_login_directory", :tenant_id},
    {"tenant_schemas", :tenant_id}
  ]

  @doc false
  @spec removed_tables() :: [{String.t(), atom()}]
  def removed_tables, do: @removed_tables

  @doc "Purges the tenant with `purge/3`'s defaults (`:provisioner`, the real clock)."
  @spec purge(term(), trigger()) :: result()
  def purge(raw_id, trigger), do: purge(raw_id, trigger, [])

  @doc """
  Purges one tenant. `opts`: `now:` (a `DateTime`, the clock for the retention test) and `actor_id:`
  (the PLATFORM_ADMIN user id, for the audit entry of `:platform_admin`).
  """
  @spec purge(term(), trigger(), keyword()) :: result()
  def purge(raw_id, trigger, opts)
      when trigger in [:provisioner, :platform_admin, :sweep] and is_list(opts) do
    with {:ok, id} <- cast_id(raw_id),
         {:ok, platform_prefix} <- platform_prefix() do
      now = Keyword.get(opts, :now) || DateTime.utc_now()
      actor_id = Keyword.get(opts, :actor_id)

      case TenantProvisioner.with_lock(id, fn ->
             run(id, trigger, now, actor_id, platform_prefix)
           end) do
        {:error, :internal} -> {:error, :purge_failed}
        other -> other
      end
    else
      :error -> {:error, :not_found}
      {:error, :internal} -> {:error, :purge_failed}
    end
  end

  @doc """
  Compensation of a failed creation (see the moduledoc). The caller has already proved that the tenant
  was created by the failed chain itself, never adopted. The tenant is deactivated, then purged by the
  same code as every purge (one transaction, the per-tenant lock). A platform tenant and an unknown id
  are `{:error, :not_found}`; a purged tenant answers `{:ok, :already_purged}`.
  """
  @spec compensate_creation(term()) :: result()
  def compensate_creation(raw_id) do
    with {:ok, id} <- cast_id(raw_id),
         {:ok, platform_prefix} <- platform_prefix() do
      case TenantProvisioner.with_lock(id, fn -> run_compensation(id, platform_prefix) end) do
        {:error, :internal} -> {:error, :purge_failed}
        other -> other
      end
    else
      :error -> {:error, :not_found}
      {:error, :internal} -> {:error, :purge_failed}
    end
  end

  defp run_compensation(id, platform_prefix) do
    now = DateTime.utc_now()

    result =
      Repo.transaction(fn ->
        Repo.query!("SET LOCAL lock_timeout = '5s'")

        tenant = Repo.one(from(t in Tenant, where: t.id == ^id, lock: "FOR UPDATE"))
        row = Repo.one(from(l in Lifecycle, where: l.tenant_id == ^id, lock: "FOR UPDATE"))

        cond do
          PlatformTenant.platform_tenant?(id) -> Repo.rollback(:not_found)
          tenant == nil -> Repo.rollback(:not_found)
          row != nil and row.purged_at != nil -> :already_purged
          true -> compensate(tenant, row, now, platform_prefix)
        end
      end)

    case result do
      {:ok, outcome} -> {:ok, outcome}
      {:error, :not_found} -> {:error, :not_found}
      {:error, _other} -> {:error, :purge_failed}
    end
  rescue
    exception ->
      Logger.error(
        "tenant compensation failed (tenant_id=#{inspect(id)}, exception=#{inspect(exception.__struct__)})"
      )

      {:error, :purge_failed}
  end

  defp compensate(tenant, row, now, platform_prefix) do
    from(t in Tenant, where: t.id == ^tenant.id) |> Repo.update_all(set: [status: :inactive])

    row =
      row ||
        Repo.insert!(%Lifecycle{
          tenant_id: tenant.id,
          lifecycle: "deleted",
          tier: "demo",
          language: "en",
          deletion_requested_at: now,
          purged_at: now
        })

    purge_rows(row, tenant, :compensation, now, nil, platform_prefix)
  end

  @doc """
  The purge marker of a tenant: `purged_at` as ISO-8601 or nil. For route answers.

  The marker is the row's OWN `purged_at`, read from the lifecycle row (T-4525): an operator
  tenant's row is invisible to the provisioner's registry (decision 0072 P6), but the purge of
  such a tenant still answers the moment of the purge.
  """
  @spec marker(term()) :: String.t() | nil
  def marker(raw_id) do
    with {:ok, id} <- Ecto.UUID.cast(raw_id),
         %Lifecycle{purged_at: %DateTime{} = at} <- Repo.get(Lifecycle, id) do
      DateTime.to_iso8601(at)
    else
      _unknown -> nil
    end
  end

  defp run(id, trigger, now, actor_id, platform_prefix) do
    result =
      Repo.transaction(fn ->
        Repo.query!("SET LOCAL lock_timeout = '5s'")

        row = Repo.one(from(l in Lifecycle, where: l.tenant_id == ^id, lock: "FOR UPDATE"))

        cond do
          PlatformTenant.platform_tenant?(id) -> Repo.rollback(:not_found)
          row == nil -> purge_unprovisioned(id, trigger, now, actor_id, platform_prefix)
          row.purged_at != nil -> :already_purged
          operator_row?(row) -> purge_unprovisioned(id, trigger, now, actor_id, platform_prefix)
          true -> do_purge(row, trigger, now, actor_id, platform_prefix)
        end
      end)

    case result do
      {:ok, outcome} -> {:ok, outcome}
      {:error, reason} when reason in [:not_found, :not_eligible] -> {:error, reason}
      {:error, _other} -> {:error, :purge_failed}
    end
  rescue
    exception ->
      Logger.error(
        "tenant purge failed (tenant_id=#{inspect(id)}, exception=#{inspect(exception.__struct__)})"
      )

      {:error, :purge_failed}
  end

  defp do_purge(row, trigger, now, actor_id, platform_prefix) do
    tenant = Repo.get(Tenant, row.tenant_id)

    unless eligible?(row, tenant, now), do: Repo.rollback(:not_eligible)

    purge_rows(row, tenant, trigger, now, actor_id, platform_prefix)
  end

  @doc false
  # T-3444: the drop of one aside copy, for the purge above and `Letflow.TenantPurge.Aside.sweep/1`.
  # It lives here so that every drop of a schema stays in this file. The name must be a whole
  # aside name (`Aside.parse/1`), so only its characters reach SQL (INV-7); raises otherwise.
  @spec drop_aside_schema!(String.t()) :: :ok
  def drop_aside_schema!(name) do
    {:ok, _parsed} = Aside.parse(name)
    Repo.query!(~s(DROP SCHEMA IF EXISTS "#{name}" CASCADE))
    :ok
  end

  defp purge_rows(row, _tenant, trigger, now, actor_id, platform_prefix) do
    # The id of the LOCKED row, never the argument (INV-1/6).
    {:ok, schema} = TenantProvisioning.schema_name_for_tenant(row.tenant_id)
    tables = count_tables(schema)

    # The one interpolation: schema_name_for_tenant/1 yields "tenant_" <> 32 hex (INV-7).
    Repo.query!(~s(DROP SCHEMA IF EXISTS "#{schema}" CASCADE))
    # T-3444: the copies a restore kept hold the same data and go in the same transaction.
    Enum.each(Aside.names_for_tenant(schema), &drop_aside_schema!/1)

    Enum.each(@removed_tables, fn {table, column} ->
      table
      |> Ecto.Queryable.to_query()
      |> where([t], field(t, ^column) == type(^row.tenant_id, :binary_id))
      |> Repo.delete_all()
    end)

    from(t in Tenant, where: t.id == ^row.tenant_id)
    |> Repo.update_all(set: [display_name: "purged"])

    from(l in Lifecycle, where: l.tenant_id == ^row.tenant_id)
    |> Repo.update_all(set: [lifecycle: "deleted", purged_at: now, updated_at: now])

    {:ok, _entry} =
      Audit.insert_entry(
        Repo,
        %{
          actor_id: actor_id,
          action: "platform.tenant.purged",
          resource_type: "tenant",
          resource_id: row.tenant_id,
          trace_id: nil,
          before_state: nil,
          after_state: %{
            "tenant_id" => row.tenant_id,
            "purged_at" => DateTime.to_iso8601(now),
            "trigger" => Atom.to_string(trigger),
            "tables_dropped" => tables
          }
        },
        platform_prefix
      )

    :purged
  end

  # T-2747: a tenant made through the Register Tenant form (`POST /onboarding`) has no lifecycle row.
  # T-4525: such a tenant now carries the OPERATOR row (the tier `operator`), so this path answers
  # for it as well -- the operator's own rule, unchanged.
  # Only the PLATFORM_ADMIN route may purge it; the provisioner and the sweep keep `:not_found`.
  # Eligible: `:inactive`, `tenant_type == "test"`, retention counted from the deactivation
  # (`tenants.updated_at`). A lifecycle row (`deleted`, `purged_at`) is inserted as the purge marker,
  # so reactivation is refused and the slug stays reserved, as for a provisioned tenant.
  defp purge_unprovisioned(id, :platform_admin, now, actor_id, platform_prefix) do
    tenant = Repo.one(from(t in Tenant, where: t.id == ^id, lock: "FOR UPDATE"))

    cond do
      tenant == nil ->
        Repo.rollback(:not_found)

      tenant.status != :inactive or tenant.tenant_type != "test" or
          DateTime.compare(
            now,
            DateTime.add(
              DateTime.from_naive!(tenant.updated_at, "Etc/UTC"),
              Config.retention_days() * 86_400,
              :second
            )
          ) == :lt ->
        Repo.rollback(:not_eligible)

      true ->
        row = marker_row(id, now)
        # The row is now `deleted`; do_purge/5 demands suspended/expired, so purge by hand.
        purge_rows(row, tenant, :platform_admin, now, actor_id, platform_prefix)
    end
  end

  defp purge_unprovisioned(_id, _trigger, _now, _actor_id, _platform_prefix),
    do: Repo.rollback(:not_found)

  # The marker row: a tenant without one gets it inserted, a tenant that carries the operator row
  # (T-4525) keeps that row -- `purge_rows/6` writes `lifecycle` and `purged_at` on it either way.
  defp marker_row(id, now) do
    case Repo.get(Lifecycle, id) do
      nil ->
        Repo.insert!(%Lifecycle{
          tenant_id: id,
          lifecycle: "deleted",
          tier: "demo",
          language: "en",
          deletion_requested_at: now,
          purged_at: now
        })

      row ->
        row
    end
  end

  # An operator tenant's row (T-4525): the tier `operator` names the row's origin. Its purge is the
  # operator's rule (T-2747), not the provisioner's: only the platform route may purge it, and the
  # retention counts from the deactivation.
  defp operator_row?(row), do: Lifecycle.operator_row?(row)

  defp eligible?(_row, nil, _now), do: false

  defp eligible?(%Lifecycle{} = row, %Tenant{} = tenant, now) do
    reference = if row.lifecycle == "expired", do: row.expires_at, else: row.deletion_requested_at

    tenant.status == :inactive and row.lifecycle in ["suspended", "expired"] and
      tenant.tenant_type != "production" and row.tier != "production" and reference != nil and
      DateTime.compare(now, DateTime.add(reference, Config.retention_days() * 86_400, :second)) !=
        :lt
  end

  defp count_tables(schema) do
    %{rows: [[count]]} =
      Repo.query!(
        "SELECT count(*) FROM information_schema.tables WHERE table_schema = $1",
        [schema]
      )

    count
  end

  defp platform_prefix do
    case PlatformTenant.platform_prefix() do
      {:ok, prefix} -> {:ok, prefix}
      :error -> {:error, :internal}
    end
  end

  defp cast_id(raw) when is_binary(raw), do: Ecto.UUID.cast(raw)
  defp cast_id(_raw), do: :error
end
