defmodule Letflow.Release do
  @moduledoc """
  GH #2567 -- operator backfills for a release, which has no Mix. Run them with

      bin/letflow eval "Letflow.Release.backfill_script_hmac_secrets()"
      bin/letflow eval "Letflow.Release.backfill_login_directory()"

  Each wrapper delegates to the same core function as its Mix task
  (`Letflow.Scripts.HmacSecret.Backfill.run/1`,
  `Letflow.LoginDirectory.Backfill.run/1`), so the two paths cannot drift. Calling a
  `Mix.Tasks.*` module from a release is not supported; use these.

  Each wrapper loads the app, starts the few applications `Letflow.Repo` needs and the Repo
  itself (small pool), and nothing else: no endpoint, no pollers, so it is safe next to a
  running node. Then it prints counts and exits non-zero (`System.halt(1)`) if any tenant
  failed. Do not call them through `rpc`: the halt would stop the live node.

  ## Output (INV-4)

  Counts and fixed tokens only: tenants processed, created, already present, failed. Never a key,
  a pepper, an email address or a tenant id; a failure is a count, not a reason string. Both
  backfills are idempotent: a re-run creates nothing.

  T-1568 adds `restore_smoke/1`, the app-side check of the backup restore test
  (`Letflow.Release.RestoreSmoke`, `docs/runbooks/backup-restore.md`).

  T-2220 adds `tenant_onboarding_check/2`, the read-only check of one onboarded tenant
  (`Letflow.Release.TenantOnboardingCheck`, `docs/runbooks/production-tenant-onboarding.md`).
  T-2257 extends it to the complete first-use report, with stable text and JSON output.

  REQ-792 adds `backfill_event_types/1`, which registers the NODE_ENTERED event type for
  tenants that predate it.

  See `docs/runbooks/release-backfills.md`. `Letflow.Release.IdempotencySquats` and the other
  `Letflow.Release.*` modules are separate operator entry points.

  T-3439 adds the operator pause of ONE tenant (`pause_tenant/1`, `resume_tenant/1`): its
  background work stops (timers, task dispatchers, record triggers, notification sends,
  retention fanout) while its `status` is unchanged, for example during a one-tenant restore.
  See `docs/runbooks/backup-restore.md`, "Pause one tenant".

  T-3440 adds restore mode for ONE tenant (`hold_outbound/1`, `release_outbound/1`): its
  outgoing mail and webhooks wait until an operator releases them. See the same runbook,
  "Hold a tenant's outgoing mail and webhooks".

  T-3441 adds the two operator steps of a one-tenant restore: `restore_check/1` checks ONE
  restored schema against a backup manifest (the same `key=value` lines
  `scripts/backup/manifest.sql` prints, plus the table count and the tenant's own
  migration version), and `migrate_tenant/1` replays the tenant-scoped migrations for
  ONE restored schema and reports its version before and after. Neither is an HTTP route.
  See `docs/runbooks/backup-restore.md`, "Restore one tenant".

  T-0934 adds the built-in role group check and heal (`check_platform_role_groups/1`,
  `backfill_platform_roles/1`); see the runbook's "Platform role groups" section.

  GH 2579 adds the PLATFORM_ADMIN token inventory and the explicit re-mint act:

      bin/letflow eval "Letflow.Release.platform_admin_token_inventory()"
      bin/letflow eval "Letflow.Release.reissue_platform_admin_token(\"<tenant>\", \"<token>\", \"<operator>\", cause: \"<reason>\", plaintext_file: \"<path>\")"

  Their output is ids, schema names, timestamps and counts; a tenant id and a schema name are not
  secrets. Neither prints a token value, hash or name. The re-mint writes the new value to the
  `plaintext_file` it is given and never to stdout. See `docs/runbooks/platform-admin-token-reissue.md`.
  """

  alias Letflow.EventStore.Registry, as: EventTypeRegistry
  alias Letflow.Identity.PlatformAdminTokens
  alias Letflow.Identity.RoleBackfill
  alias Letflow.LoginDirectory.Backfill, as: LoginDirectoryBackfill
  alias Letflow.Scripts.HmacSecret.Backfill, as: HmacSecretBackfill
  alias Letflow.TenantProvisioning

  @app :letflow
  @repo_apps [:crypto, :ssl, :telemetry, :ecto_sql, :postgrex]
  @backfilled_event_types ["NODE_ENTERED"]

  @type summary :: %{
          required(:processed) => non_neg_integer(),
          required(:created) => non_neg_integer(),
          required(:already_present) => non_neg_integer(),
          required(:failed) => non_neg_integer()
        }

  @doc """
  Creates the per-tenant script-input HMAC key for every registered tenant that has none
  (GH 2534 7b-1). Options (for tests): `:registrations` (default every registered tenant),
  `:halt` (default `true`), `:start` (default `true`).
  """
  @spec backfill_script_hmac_secrets(keyword()) :: {:ok | :error, summary()}
  def backfill_script_hmac_secrets(opts \\ []) do
    maybe_start(opts)

    registrations =
      Keyword.get_lazy(opts, :registrations, &TenantProvisioning.list_registrations/0)

    {created, present, failed} =
      HmacSecretBackfill.run(registrations)

    summary = %{
      processed: length(registrations),
      created: created,
      already_present: present,
      failed: length(failed)
    }

    finish("script HMAC backfill", summary, opts)
  end

  @doc """
  REQ-792 -- registers the event types in `@backfilled_event_types` (NODE_ENTERED) for every
  registered tenant that lacks them, from the same seed attrs a new tenant gets. A tenant
  that already has the row, or whose schema is gone or not provisioned, counts as already
  present (as `TenantProvisioning.Backfill.run/1` skips them); any other error, or a raise,
  counts as failed. Options: `:registrations`, `:halt`, `:start`.
  """
  @spec backfill_event_types(keyword()) :: {:ok | :error, summary()}
  def backfill_event_types(opts \\ []) do
    maybe_start(opts)

    registrations =
      Keyword.get_lazy(opts, :registrations, &TenantProvisioning.list_registrations/0)

    outcomes =
      for registration <- registrations, name <- @backfilled_event_types do
        register_event_type(name, registration)
      end

    summary = %{
      processed: length(registrations),
      created: Enum.count(outcomes, &(&1 == :created)),
      already_present: Enum.count(outcomes, &(&1 == :present)),
      failed: Enum.count(outcomes, &(&1 == :failed))
    }

    finish("event type backfill", summary, opts)
  end

  defp register_event_type(name, registration) do
    attrs = TenantProvisioning.platform_event_type_seed_attrs(name)

    case EventTypeRegistry.register_type(attrs, registration.tenant_id) do
      {:ok, _} -> :created
      {:error, :duplicate_event_type_version} -> :present
      {:error, :tenant_not_provisioned} -> :present
      {:error, :tenant_schema_missing} -> :present
      {:error, _} -> :failed
    end
  rescue
    _ -> :failed
  end

  @doc """
  Backfills the platform tenant-login directory from every registered tenant's active users
  (REQ-435). `already_present` is the user keys that already had a row. Options: `:dry_run`
  (default `false`), plus the test options of `backfill_script_hmac_secrets/1`.
  """
  @spec backfill_login_directory(keyword()) :: {:ok | :error, summary()}
  def backfill_login_directory(opts \\ []) do
    maybe_start(opts)

    case LoginDirectoryBackfill.run(dry_run: Keyword.get(opts, :dry_run, false)) do
      {:ok, %{tenants: tenants, failed: failed}} ->
        keys = Enum.sum(Enum.map(tenants, & &1.keys))
        inserted = Enum.sum(Enum.map(tenants, & &1.inserted))

        summary = %{
          processed: length(tenants) + length(failed),
          created: inserted,
          already_present: keys - inserted,
          failed: length(failed)
        }

        finish("login directory backfill", summary, opts)

      {:error, :pepper_unavailable} ->
        IO.puts("login directory backfill: the login directory pepper configuration is missing")
        halt_or_return({:error, empty_summary(1)}, opts)
    end
  end

  @doc """
  T-0934 -- read-only check that every registered tenant holds every built-in role group
  (`Letflow.Identity.RoleBackfill.missing_role_groups/1`). Prints one `MISSING_ROLE_GROUPS`
  line per tenant with a gap (schema name and role names) and a `SUMMARY` line. A tenant with
  a gap makes the result `{:error, _}` (non-zero exit), so a release step can gate on it.
  Heal with `backfill_platform_roles/1`. Options: `:halt`, `:start`, `:registrations`.
  """
  @spec check_platform_role_groups(keyword()) :: {:ok | :error, map()}
  def check_platform_role_groups(opts \\ []) do
    maybe_start(opts)

    registrations =
      Keyword.get_lazy(opts, :registrations, &TenantProvisioning.list_registrations/0)

    case RoleBackfill.missing_role_groups(registrations: registrations) do
      {:ok, gaps} ->
        Enum.each(gaps, fn gap ->
          IO.puts(
            "MISSING_ROLE_GROUPS schema=#{gap.schema_name} roles=#{Enum.join(gap.missing, ",")}"
          )
        end)

        IO.puts(
          "SUMMARY tenants=#{length(registrations)} with_missing_role_groups=#{length(gaps)}"
        )

        summary = %{tenants: length(registrations), with_missing_role_groups: length(gaps)}
        halt_or_return({if(gaps == [], do: :ok, else: :error), summary}, opts)

      {:error, :check_failed} ->
        IO.puts("SUMMARY role group check failed: a tenant schema could not be read")

        halt_or_return(
          {:error, %{tenants: length(registrations), with_missing_role_groups: -1}},
          opts
        )
    end
  end

  @doc """
  T-0934 -- seeds the missing built-in role groups for every registered tenant (the same
  `Letflow.Identity.RoleBackfill.run/1` as `mix letflow.backfill_platform_roles`), for a
  release that has no Mix. `created` is the tenants seeded, `already_present` the tenants that
  were complete. A tenant seeded here has its `role_claims_synced_at` markers reset, so the
  next login re-syncs its roles (ISS-0910). Options: `:halt`, `:start`.
  """
  @spec backfill_platform_roles(keyword()) :: {:ok | :error, summary()}
  def backfill_platform_roles(opts \\ []) do
    maybe_start(opts)

    case RoleBackfill.run() do
      {:ok, %{seeded: seeded, unchanged: unchanged}} ->
        summary = %{
          processed: length(seeded) + length(unchanged),
          created: length(seeded),
          already_present: length(unchanged),
          failed: 0
        }

        finish("platform role backfill", summary, opts)

      {:error, {:backfill_failed, _tenant_id, _reason}} ->
        finish("platform role backfill", empty_summary(1), opts)
    end
  end

  @doc """
  GH 2579 -- read-only inventory of the standing PLATFORM_ADMIN tokens with no expiry, per
  registered tenant. Prints one `PA_TOKEN_NO_EXPIRY` line per token (ids and timestamps, never the
  value, hash or name), one `TENANT` line per tenant and one `SUMMARY` line. A tenant that fails
  is counted in `errored` and the others still run. Options: `:registrations` (default every
  registered tenant), `:halt` (default `true`: `System.halt(1)` when a tenant errored), `:start`
  (default `true`).
  """
  @spec platform_admin_token_inventory(keyword()) :: {:ok | :error, map()}
  def platform_admin_token_inventory(opts \\ []) do
    maybe_start(opts)

    registrations =
      Keyword.get_lazy(opts, :registrations, &TenantProvisioning.list_registrations/0)

    summary =
      Enum.reduce(
        registrations,
        %{non_expiring_platform_admin: 0, legacy_no_issuer: 0, errored: 0},
        &inventory_tenant/2
      )

    IO.puts(
      "SUMMARY tenants=#{length(registrations)} " <>
        "non_expiring_platform_admin=#{summary.non_expiring_platform_admin} " <>
        "legacy_no_issuer=#{summary.legacy_no_issuer} errored=#{summary.errored}"
    )

    status = if summary.errored == 0, do: :ok, else: :error
    halt_or_return({status, summary}, opts)
  end

  defp inventory_tenant(registration, acc) do
    rows = PlatformAdminTokens.inventory(registration.schema_name)
    Enum.each(rows, &IO.puts(format_inventory_row(registration, &1)))
    legacy = Enum.count(rows, &is_nil(&1.issuer_user_id))

    IO.puts(
      "TENANT tenant=#{registration.tenant_id} schema=#{registration.schema_name} " <>
        "non_expiring_platform_admin=#{length(rows)} legacy_no_issuer=#{legacy} errored=0"
    )

    %{
      acc
      | non_expiring_platform_admin: acc.non_expiring_platform_admin + length(rows),
        legacy_no_issuer: acc.legacy_no_issuer + legacy
    }
  rescue
    # A failure is a count, not a reason string (the module's INV-4 output rule).
    _exception ->
      IO.puts(
        "TENANT tenant=#{registration.tenant_id} schema=#{registration.schema_name} errored=1"
      )

      %{acc | errored: acc.errored + 1}
  end

  defp format_inventory_row(registration, row) do
    "PA_TOKEN_NO_EXPIRY tenant=#{registration.tenant_id} schema=#{registration.schema_name} " <>
      "token_id=#{row.id} owner_user_id=#{row.owner_user_id} " <>
      "issuer_user_id=#{row.issuer_user_id || "legacy"} " <>
      "created_at=#{DateTime.to_iso8601(row.created_at)} " <>
      "last_used_at=#{if row.last_used_at, do: DateTime.to_iso8601(row.last_used_at), else: "never"}"
  end

  @doc """
  GH 2579 -- the explicit act for ONE non-expiring PLATFORM_ADMIN token: mints a replacement
  owned by the same user with an expiry inside the cap, writes its value to `:plaintext_file`
  (created exclusively, never printed), and revokes the old token. Both audit entries carry the
  `:cause`, the operator as actor and one trace id. See `Letflow.Identity.PlatformAdminTokens`
  and `docs/runbooks/platform-admin-token-reissue.md`.

  Options: `:cause` (required), `:days` (default the cap), `:plaintext_file` (required), and for
  tests `:halt` (default `true`), `:start` (default `true`), `:write_plaintext`.
  Prints one `REISSUE` line on success, one `ERROR <reason>` line on failure.
  """
  @spec reissue_platform_admin_token(String.t(), String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, term()}
  def reissue_platform_admin_token(tenant_id, token_id, operator_id, opts \\ []) do
    maybe_start(opts)
    core_opts = Keyword.take(opts, [:cause, :days, :plaintext_file, :write_plaintext])

    result =
      Letflow.Obs.Logger.with_trace(fn ->
        PlatformAdminTokens.reissue(tenant_id, token_id, operator_id, core_opts)
      end)

    case result do
      {:ok, done} ->
        IO.puts(
          "REISSUE old_token_id=#{done.old_token_id} new_token_id=#{done.new_token_id} " <>
            "owner_user_id=#{done.owner_user_id} " <>
            "expires_at=#{DateTime.to_iso8601(done.expires_at)} cause_recorded=true " <>
            "plaintext_file=#{done.plaintext_file}"
        )

      {:error, reason} ->
        IO.puts("ERROR #{reason_label(reason)}")
    end

    halt_or_return(result, opts)
  end

  @doc """
  T-1568 -- smoke check of a RESTORED database for `scripts/backup/restore_test.sh`: prints one
  `smoke=...` line (counts and fixed tokens) and halts non-zero on failure. Options (tests):
  `:registrations`, `:halt` (default `true`), `:start` (default `true`).
  """
  @spec restore_smoke(keyword()) :: {:ok | :error, map()}
  def restore_smoke(opts \\ []) do
    maybe_start(opts)
    result = Letflow.Release.RestoreSmoke.run(Keyword.take(opts, [:registrations]))
    IO.puts(Letflow.Release.RestoreSmoke.format_line(result))
    halt_or_return(result, opts)
  end

  @doc """
  T-3439 -- pauses the background work of ONE tenant, named by its schema (`tenant_<id>`):
  sets `tenant_schemas.paused_at`, which every background reader of the registry honours from
  its next tick. Work already running in a tick is not interrupted, and HTTP requests are not
  refused (deactivate the tenant for that). Refuses a name that is not in the registry and the
  platform tenant. Prints one `TENANT_PAUSE` line, or `ERROR <reason>` and halts non-zero.
  Idempotent. Options (tests): `:halt`, `:start` (both default `true`).
  """
  @spec pause_tenant(term(), keyword()) :: {:ok, map()} | {:error, atom()}
  def pause_tenant(schema_name, opts \\ []) do
    maybe_start(opts)
    report_pause(TenantProvisioning.pause_schema(schema_name), opts)
  end

  @doc """
  T-3439 -- lifts the pause of ONE tenant (see `pause_tenant/2`). Also refuses an inactive
  tenant (`tenant_inactive`): reactivate it instead, which clears the pause.
  """
  @spec resume_tenant(term(), keyword()) :: {:ok, map()} | {:error, atom()}
  def resume_tenant(schema_name, opts \\ []) do
    maybe_start(opts)
    report_pause(TenantProvisioning.resume_schema(schema_name), opts)
  end

  @doc """
  T-3440 -- restore mode: holds the outgoing mail and webhooks of ONE tenant, named by its
  schema, until `release_outbound/2`. A pending notification step stays pending and unclaimed.
  A send already in progress is not interrupted. The pause and the status are not changed.
  Refuses a name that is not in the registry and the platform tenant. Prints one
  `TENANT_OUTBOUND` line, or `ERROR <reason>` and halts non-zero. Idempotent. Options (tests):
  `:halt`, `:start` (both default `true`).
  """
  @spec hold_outbound(term(), keyword()) :: {:ok, map()} | {:error, atom()}
  def hold_outbound(schema_name, opts \\ []) do
    maybe_start(opts)
    report_hold(TenantProvisioning.hold_outbound_schema(schema_name), opts)
  end

  @doc """
  T-3440 -- releases the hold of ONE tenant (see `hold_outbound/2`): every pending notification
  step is sent from the next tick.
  """
  @spec release_outbound(term(), keyword()) :: {:ok, map()} | {:error, atom()}
  def release_outbound(schema_name, opts \\ []) do
    maybe_start(opts)
    report_hold(TenantProvisioning.release_outbound_schema(schema_name), opts)
  end

  defp report_hold({:ok, registration}, _opts) do
    held_at = registration.outbound_held_at

    IO.puts(
      "TENANT_OUTBOUND schema=#{registration.schema_name} held=#{not is_nil(held_at)} " <>
        "held_at=#{if held_at, do: NaiveDateTime.to_iso8601(held_at), else: "none"}"
    )

    {:ok, Map.take(registration, [:tenant_id, :schema_name, :outbound_held_at])}
  end

  defp report_hold({:error, reason} = error, opts) do
    IO.puts("ERROR #{reason}")
    halt_or_return(error, opts)
  end

  # The name is printed only once the registry has confirmed it: a refused argument is not
  # echoed.
  defp report_pause({:ok, registration}, _opts) do
    paused_at = registration.paused_at

    IO.puts(
      "TENANT_PAUSE schema=#{registration.schema_name} paused=#{not is_nil(paused_at)} " <>
        "paused_at=#{if paused_at, do: NaiveDateTime.to_iso8601(paused_at), else: "none"}"
    )

    {:ok, Map.take(registration, [:tenant_id, :schema_name, :paused_at])}
  end

  defp report_pause({:error, reason} = error, opts) do
    IO.puts("ERROR #{reason}")
    halt_or_return(error, opts)
  end

  @doc """
  T-3441 (P2) -- the operator's check of ONE restored tenant schema against a backup
  manifest: prints the `key=value` lines `scripts/backup/manifest.sql` prints for that
  schema, the table count of the schema and the migration version the tenant's OWN
  `schema_migrations` table records. A schema name outside the registry is refused and
  never reaches SQL. Options (tests): `:manifest` (the expected manifest lines or a
  map), `:halt` (default `true`), `:start` (default `true`).
  See `Letflow.Release.RestoreCheck` and `docs/runbooks/backup-restore.md`.
  """
  @spec restore_check(term(), keyword()) :: {:ok, map()} | {:error, atom()}
  def restore_check(schema_name, opts \\ []) do
    maybe_start(opts)

    case Letflow.Release.RestoreCheck.run(schema_name, Keyword.take(opts, [:manifest])) do
      {:ok, summary} ->
        Enum.each(Letflow.Release.RestoreCheck.format_lines(summary), &IO.puts/1)

        if summary.mismatches == [] do
          {:ok, summary}
        else
          IO.puts("ERROR manifest_differs keys=#{Enum.join(summary.mismatches, ",")}")
          halt_or_return({:error, :manifest_differs}, opts)
        end

      {:error, reason} ->
        IO.puts("ERROR #{error_token(reason)}")
        halt_or_return({:error, reason}, opts)
    end
  end

  @doc """
  T-3441 (P3) -- replays the tenant-scoped migrations for ONE restored tenant schema
  (named by its schema) and reports that tenant's own migration version before and
  after. No other tenant's schema is touched. Options (tests): `:halt` (default
  `true`), `:start` (default `true`).
  See `Letflow.TenantProvisioning.replay_migrations_for_schema/1`.
  """
  @spec migrate_tenant(term(), keyword()) :: {:ok, map()} | {:error, term()}
  def migrate_tenant(schema_name, opts \\ []) do
    maybe_start(opts)

    case TenantProvisioning.replay_migrations_for_schema(schema_name) do
      {:ok, summary} ->
        IO.puts(
          "TENANT_MIGRATION schema=#{summary.schema_name} " <>
            "version_before=#{summary.version_before} version_after=#{summary.version_after} " <>
            "applied=#{length(summary.applied)}"
        )

        {:ok, summary}

      {:error, reason} ->
        IO.puts("ERROR #{error_token(reason)}")
        halt_or_return({:error, reason}, opts)
    end
  end

  @doc """
  T-3442 (P4) -- after the schema swap of ONE tenant's restore: ends the app's sessions that
  still hold its ASIDE tables. Prints `TENANT_PLANS`, and `ERROR <reason>` with a non-zero
  halt. Options (tests): `:halt`, `:start`. See `Letflow.Release.CachedPlans`.
  """
  @spec drop_cached_plans(term(), keyword()) :: {:ok, map()} | {:error, atom()}
  def drop_cached_plans(schema_name, opts \\ []) do
    maybe_start(opts)

    case Letflow.Release.CachedPlans.run(schema_name) do
      {:ok, summary} ->
        IO.puts(plans_line(summary))
        {:ok, summary}

      {:error, {:stale_sessions_remain = reason, summary}} ->
        IO.puts(plans_line(summary))
        IO.puts("ERROR #{reason}")
        halt_or_return({:error, reason}, opts)

      {:error, reason} ->
        IO.puts("ERROR #{error_token(reason)}")
        halt_or_return({:error, reason}, opts)
    end
  end

  defp plans_line(summary) do
    "TENANT_PLANS schema=#{summary.schema_name} aside_schemas=#{summary.aside_schemas} " <>
      "terminated=#{summary.terminated} remaining=#{summary.remaining}"
  end

  @doc """
  T-3444 (P6) -- after a restore of ONE tenant committed: writes `platform.tenant.restored` into
  the PLATFORM tenant's audit chain, with the operator's platform-admin user id as the actor.
  Prints one `TENANT_RESTORE_AUDIT` line, or `ERROR <reason>` and halts non-zero. Options (tests):
  `:halt`, `:start`. The fields of `details`: see `Letflow.Release.RestoreAudit`.
  """
  @spec record_tenant_restore(term(), term(), term(), keyword()) ::
          {:ok, map()} | {:error, atom()}
  def record_tenant_restore(schema_name, operator_id, details, opts \\ []) do
    maybe_start(opts)

    case Letflow.Release.RestoreAudit.run(schema_name, operator_id, details) do
      {:ok, summary} ->
        IO.puts(
          "TENANT_RESTORE_AUDIT schema=#{summary.schema_name} " <>
            "aside=#{summary.aside_name || "none"} " <>
            "drop_after=#{summary.aside_drop_after || "none"}"
        )

        {:ok, summary}

      {:error, reason} ->
        IO.puts("ERROR #{error_token(reason)}")
        halt_or_return({:error, reason}, opts)
    end
  end

  @doc """
  T-2220 -- read-only first-use report of one onboarded tenant (tenant, realm, host, modules,
  stock definitions/types/tables, roles, organisation links and settings); prints stable text,
  or one JSON object with `format: :json`, and halts non-zero on a RED check.
  See `Letflow.Release.TenantOnboardingCheck` for the options.
  Test options: `:halt`, `:start` (both default `true`).
  """
  @spec tenant_onboarding_check(term(), keyword()) :: {:ok | :error, map()}
  def tenant_onboarding_check(slug, opts \\ []) do
    maybe_start(opts)

    result =
      Letflow.Release.TenantOnboardingCheck.run(
        slug,
        Keyword.drop(opts, [:start, :halt, :format])
      )

    report = elem(result, 1)

    case Keyword.get(opts, :format, :text) do
      :json -> IO.puts(Letflow.Release.TenantOnboardingCheck.format_json(report))
      "json" -> IO.puts(Letflow.Release.TenantOnboardingCheck.format_json(report))
      _ -> Enum.each(Letflow.Release.TenantOnboardingCheck.format_lines(report), &IO.puts/1)
    end

    halt_or_return(result, opts)
  end

  defp reason_label(%Ecto.Changeset{}), do: "changeset_invalid"
  # A raised exception can carry server text (a Postgrex detail); print its module only.
  defp reason_label({:transaction_failed, %mod{}}), do: "transaction_failed:#{inspect(mod)}"
  defp reason_label(reason), do: inspect(reason)

  # The token of a failure of the one-tenant restore tools (T-3441): an atom as itself,
  # a tagged exception as its module only -- never an exception string (INV-4). The
  # family prints "ERROR <token>", like `report_pause/2` and `report_hold/2` do.
  defp error_token(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp error_token({:migration_failed, %mod{}}), do: "migration_failed:#{inspect(mod)}"

  defp error_token({:event_type_seed_failed, reason}) when is_atom(reason),
    do: "event_type_seed_failed:#{reason}"

  defp error_token({:event_type_seed_failed, _reason}), do: "event_type_seed_failed:reason"
  # A struct carries server text (a Postgrex detail): its module would do, but a bare
  # token says less about a shape this function does not know.
  defp error_token(%_{}), do: "unknown_reason"
  defp error_token(reason), do: inspect(reason)

  defp empty_summary(failed), do: %{processed: 0, created: 0, already_present: 0, failed: failed}

  defp finish(label, summary, opts) do
    IO.puts(
      "#{label}: #{summary.processed} tenant(s) processed, #{summary.created} created, " <>
        "#{summary.already_present} already present, #{summary.failed} failed"
    )

    status = if summary.failed == 0, do: :ok, else: :error
    halt_or_return({status, summary}, opts)
  end

  defp halt_or_return({:error, _} = result, opts) do
    if Keyword.get(opts, :halt, true), do: System.halt(1), else: result
  end

  defp halt_or_return(result, _opts), do: result

  defp maybe_start(opts) do
    if Keyword.get(opts, :start, true), do: start_repo()
  end

  # Only what the Repo needs, never `Application.ensure_all_started(:letflow)`.
  defp start_repo do
    Application.load(@app)
    Enum.each(@repo_apps, &Application.ensure_all_started/1)

    case Letflow.Repo.start_link(pool_size: 2) do
      {:ok, _pid} -> :ok
      {:error, {:already_started, _pid}} -> :ok
    end
  end
end
