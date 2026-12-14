defmodule Letflow.TenantProvisioner do
  @moduledoc """
  REQ-572 / GH #3252 / decision 0072 (QA only): the context behind the `/admin/v1` provisioner
  routes (`Letflow.Routers.AdminV1`). It makes, reads and moves the lifecycle of a tenant for the
  portfolio front door, with a credential that is bound to no tenant and no user.

  ## Idempotency by the caller's tenant id (D3)

  `create/1` takes the caller's `tenant_id` as `tenants.id`, the slug is `t-` + its 32 hex digits, and
  the whole call runs under a per-tenant session advisory lock, so two concurrent creates of one id are
  serialised (the second sees the first's finished work and answers `:existing`). Every step is
  repeatable: a failure after the tenant commit answers `:internal`, and a repeat with the same
  `tenant_id` completes the missing steps. A replay of a complete tenant writes nothing and ignores
  every body field except `tenant_id`.

  The lock is a SESSION lock (`pg_advisory_lock`), not a row lock: provisioning replays DDL
  migrations, which cannot sit inside one outer transaction, and a row lock held across DDL is not
  an option. The lock is per tenant, so other tenants are not blocked.

  ## Demo cap and alarm (REQ-572 criterion 19)

  A create of a NEW tenant counts the `tenant_lifecycles` rows with tier `demo` and lifecycle not
  `deleted`, under a transaction advisory lock; at `Config.demo_cap/0` it answers
  `{:error, {:limit, :demo_cap, language}}` (409 with `limit: demo_cap_reached`). T-1621 adds two rolling-24 h
  budgets checked first under the same lock: per `source_key` digest and per owner e-mail domain digest
  (`Config.source_daily_budget/0`, `Config.email_domain_daily_budget/0`; 0 = off), answering
  `{:error, {:limit, :source_budget | :email_domain_budget, language}}`. A create that leaves the count at or above `Config.demo_alarm_threshold/0` logs one warning with
  the two integers. A replay of an existing tenant is never refused. The scheduled expire-and-purge is
  `Letflow.TenantProvisioner.Sweep`.

  ## Default modules (T-1580, decision 0072 D8)

  The last step of `complete/6` installs the configured default modules (`Config.default_modules/0`) with
  `Letflow.PlatformFunctions.Impl.TenantInstallDefaultModules.ensure_default_modules/1` (the home of that
  install since T-2590, pilot gap G1b; the platform step `tenant.install_default_modules` calls it too). A failed install never fails the create: `tenant_lifecycles.default_modules_state`
  becomes `failed` with `"<module_id>:<code>"`, and a replay of the create call retries it. Rows made
  before the column existed are `not_applicable` and install nothing.

  ## A failed create does not leave a half-made tenant (T-3233)

  A create that THIS call made (`:created`) and that ends in a hostname conflict is undone by
  `Letflow.TenantPurge.compensate_creation/1` (the tenant is purged, its slug stays reserved), so no
  tenant keeps a schema without an onboarding row. A replay of an existing tenant is never
  compensated, and a transient `:internal` is left to the repeat described above.

  ## What is never done

  No `auth_context` is built, no tenant data is read, no role or credential is created (P4, P5, P7).
  Every raise or exit is rescued at the boundary, logged as exception class plus tenant id only
  (INV-4, INV-8), and answers `{:error, :internal}`. `delete/1` records the deletion request and,
  once the retention has run out, hands over to `Letflow.TenantPurge` (REQ-580), the only code that
  writes `purged_at`.
  """

  import Ecto.Query, only: [from: 2]

  require Logger

  alias Letflow.Identity
  alias Letflow.Identity.OnboardingRecord
  alias Letflow.Identity.PendingAdminGrants
  alias Letflow.Identity.Tenant
  alias Letflow.Oidc.RealmProbe
  alias Letflow.PlatformFunctions.Impl.TenantInstallDefaultModules
  alias Letflow.PlatformFunctions.Impl.TenantProvision
  alias Letflow.PlatformTenant
  alias Letflow.Repo
  alias Letflow.TenantLifecycle
  alias Letflow.TenantProvisioner.Admission
  alias Letflow.TenantProvisioner.Config
  alias Letflow.TenantProvisioner.Lifecycle
  alias Letflow.TenantProvisioner.Register
  alias Letflow.TenantProvisioner.Request
  alias Letflow.TenantProvisioning
  alias Letflow.TenantPurge

  @type create_result ::
          {:ok, :created | :existing | :accepted, map()}
          | {:error,
             {:invalid, String.t()} | :conflict | :internal | {:limit, atom(), String.t()}}

  @doc """
  Creates the tenant of an already-validated request (`Request.parse/1`), or completes/replays it.
  `{:ok, :created, body}` when this call inserted the tenant row, `{:ok, :existing, body}` for a
  replay; the two bodies are identical.
  """
  @spec create(Request.t(), keyword()) :: create_result()
  def create(%{tenant_id: tenant_id} = request, opts \\ []) do
    with {:ok, platform_prefix} <- platform_prefix(),
         {:ok, server_url} <- server_url() do
      if Register.enabled?() do
        # T-2728: the process path. The front gate and the start run under the per-tenant lock; the
        # wait for the instance runs OUTSIDE it (and outside any transaction).
        wait_ms = Keyword.get(opts, :wait_ms, Config.create_wait_seconds() * 1000)
        request = Map.put(request, :route, Keyword.get(opts, :route, :admin_v1_tenants_create))

        tenant_id
        |> with_lock(fn -> Register.admit(request, platform_prefix, server_url) end)
        |> Register.finish(request, server_url, wait_ms)
      else
        # T-3154: the realm is optional only where the registration process can make it. The old
        # synchronous path never creates a realm, so without one it refuses, naming the field.
        if is_nil(request.idp_realm_id) do
          {:error, {:invalid, "idp_realm_id"}}
        else
          with_lock(tenant_id, fn -> do_create(request, platform_prefix, server_url) end)
        end
      end
    end
  end

  @doc false
  # The old path's body, for `Register.admit/3` when a tenant already exists without an admission.
  def create_old_path(request, platform_prefix, server_url),
    do: do_create(request, platform_prefix, server_url)

  @doc """
  The read model of `GET /admin/v1/tenants/:id`: exactly `tenant_id`, `status`, `tier`,
  `created_at`, `expires_at`, `purged_at`. `{:error, :not_found}` for an unknown id, a non-UUID, and a
  tenant without a lifecycle row alike. An OPERATOR tenant (T-4525) answers `{:error, :not_found}`
  too: its row is the marker of the default modules, not a row of this registry (decision 0072 P6),
  so this API keeps refusing it. A purged tenant still answers (`purged_at` set).
  """
  @spec get(term()) :: {:ok, map()} | {:error, :not_found}
  def get(raw_id) do
    with {:ok, id} <- cast_id(raw_id) do
      case Repo.get(Admission, id) do
        # A tenant WITHOUT an admission: today's answer, whatever the setting says (T-2728).
        nil -> get_plain(id)
        %Admission{} = admission -> get_admitted(id, admission)
      end
    else
      _unknown -> {:error, :not_found}
    end
  end

  defp get_plain(id) do
    case Repo.get(Lifecycle, id) do
      # T-4525: an operator tenant's row is the marker of the default modules, not a row of the
      # provisioner's registry (decision 0072 P6): this API keeps answering `:not_found` for it.
      %Lifecycle{} = row ->
        if Lifecycle.operator_row?(row) do
          {:error, :not_found}
        else
          {:ok,
           %{
             tenant_id: row.tenant_id,
             status: row.lifecycle,
             tier: row.tier,
             created_at: iso(row.inserted_at),
             expires_at: iso(row.expires_at),
             purged_at: iso(row.purged_at)
           }}
        end

      nil ->
        {:error, :not_found}
    end
  end

  defp put_handover(base, id) do
    with {:ok, server_url} <- server_url(),
         %OnboardingRecord{hostname: host} when is_binary(host) <-
           Repo.get_by(OnboardingRecord, tenant_id: id) do
      Map.merge(base, %{server_url: server_url, handover: %{login_url: "https://" <> host}})
    else
      _other -> base
    end
  end

  # T-2728 (design 9.3): a tenant made by the process. Order: a non-active lifecycle row, then the
  # instance's end state (failed + closed reason), then completed, else provisioning.
  defp get_admitted(id, admission) do
    lifecycle = Repo.get(Lifecycle, id)

    base = %{
      tenant_id: id,
      tier: admission.tier,
      created_at: iso(admission.inserted_at),
      expires_at: iso(admission.expires_at),
      purged_at: iso(lifecycle && lifecycle.purged_at)
    }

    state =
      if admission.instance_id, do: Register.instance_state(admission.instance_id), else: :running

    cond do
      lifecycle != nil and lifecycle.lifecycle != "active" ->
        {:ok, Map.put(base, :status, lifecycle.lifecycle)}

      state == :failed ->
        {:ok,
         base
         |> Map.put(:status, "failed")
         |> Map.put(:reason, Register.failure_reason(admission.instance_id))}

      state == :completed ->
        {:ok, base |> Map.put(:status, "active") |> put_handover(id)}

      true ->
        {:ok, Map.put(base, :status, "provisioning")}
    end
  end

  @transitions %{
    suspend: %{"active" => {:to, "suspended"}, "suspended" => :noop},
    resume: %{"suspended" => {:to, "active"}, "active" => :noop},
    expire: %{"active" => {:to, "expired"}, "suspended" => {:to, "expired"}, "expired" => :noop}
  }

  @doc """
  Moves a provisioned tenant's lifecycle: `:suspend`, `:resume` or `:expire` (decision 0072 D4
  table). `{:ok, %{tenant_id, status}}`; `{:error, :not_found}` for an unknown or non-provisioned
  id; `{:error, :conflict}` for a move the table refuses (and for the platform tenant).
  """
  @spec transition(term(), :suspend | :resume | :expire) ::
          {:ok, map()} | {:error, :not_found | :conflict | :internal}
  def transition(raw_id, action) when action in [:suspend, :resume, :expire] do
    with {:ok, id} <- cast_id(raw_id),
         {:ok, platform_prefix} <- platform_prefix() do
      with_lock(id, fn -> do_transition(id, action, platform_prefix) end)
    else
      :error -> {:error, :not_found}
      {:error, _} = error -> error
    end
  end

  @doc """
  REQ-572 criterion 18 / REQ-580 criterion 7a: `DELETE /admin/v1/tenants/:id`. One outcome per
  starting state; first match wins, all under the per-tenant lock:

  1. unknown id, non-UUID, no lifecycle row: `{:error, :not_found}`; an OPERATOR tenant (T-4525)
     answers it too, its row being no row of this registry (decision 0072 P6);
  2. already purged: `{:ok, :deleted, body}` and nothing is written;
  3. production tier or `tenant_type`: `{:error, :conflict}` (checked BEFORE the active row, so an
     active production tenant is not deactivated);
  4. `active`: suspend (a conflict for the platform tenant), then store `deletion_requested_at`:
     `{:ok, :accepted, %{tenant_id, status: "suspended"}}`;
  5. `suspended`/`expired`: store `deletion_requested_at` if unset, then `Letflow.TenantPurge.purge/2`:
     `{:ok, :deleted, body}` after a purge, otherwise `{:ok, :accepted, body}` (retention has not run out).

  Storing `deletion_requested_at` writes one `platform.tenant.deletion_requested` audit entry in the
  same transaction, and only when the column was unset; an outcome that changes nothing writes none.
  If the suspend of step 4 commits and the column write fails, a repeat DELETE lands in step 5 and
  stores it (idempotent recovery).
  """
  @spec delete(term()) ::
          {:ok, :accepted | :deleted, map()} | {:error, :not_found | :conflict | :internal}
  def delete(raw_id) do
    with {:ok, id} <- cast_id(raw_id),
         {:ok, platform_prefix} <- platform_prefix() do
      with_lock(id, fn -> do_delete(id, platform_prefix) end)
    else
      :error -> {:error, :not_found}
      {:error, _} = error -> error
    end
  end

  defp do_delete(id, platform_prefix) do
    case Repo.get(Lifecycle, id) do
      nil ->
        {:error, :not_found}

      # T-4525: an operator tenant is not a tenant of the provisioner's registry (decision 0072
      # P6): the credential's own delete does not reach it.
      %Lifecycle{} = row ->
        if Lifecycle.operator_row?(row) do
          {:error, :not_found}
        else
          do_delete_registered(row, id, platform_prefix)
        end
    end
  end

  defp do_delete_registered(%Lifecycle{purged_at: %DateTime{}}, id, _platform_prefix) do
    {:ok, :deleted, %{tenant_id: id, status: "deleted"}}
  end

  defp do_delete_registered(%Lifecycle{} = row, id, platform_prefix) do
    tenant = Repo.get!(Tenant, id)

    cond do
      row.tier == "production" or tenant.tenant_type == "production" ->
        {:error, :conflict}

      row.lifecycle == "active" ->
        with {:ok, _moved} <- do_transition(id, :suspend, platform_prefix),
             :ok <- request_deletion(id, platform_prefix) do
          {:ok, :accepted, %{tenant_id: id, status: "suspended"}}
        end

      true ->
        with :ok <- request_deletion(id, platform_prefix) do
          purge_after_request(id, row.lifecycle)
        end
    end
  end

  defp purge_after_request(id, lifecycle) do
    case TenantPurge.purge(id, :provisioner) do
      {:ok, _purged} -> {:ok, :deleted, %{tenant_id: id, status: "deleted"}}
      {:error, :not_eligible} -> {:ok, :accepted, %{tenant_id: id, status: lifecycle}}
      {:error, :not_found} -> {:error, :not_found}
      {:error, :purge_failed} -> {:error, :internal}
    end
  end

  defp request_deletion(id, platform_prefix) do
    case Repo.get!(Lifecycle, id) do
      %Lifecycle{deletion_requested_at: %DateTime{}} ->
        :ok

      %Lifecycle{} = row ->
        at = DateTime.utc_now()

        result =
          Repo.transaction(fn ->
            with {:ok, _row} <-
                   row |> Ecto.Changeset.change(deletion_requested_at: at) |> Repo.update(),
                 {:ok, _entry} <- audit_deletion_requested(id, at, platform_prefix) do
              :ok
            else
              _failure -> Repo.rollback(:internal)
            end
          end)

        case result do
          {:ok, :ok} -> :ok
          {:error, _reason} -> {:error, :internal}
        end
    end
  end

  defp audit_deletion_requested(id, at, platform_prefix) do
    Letflow.Audit.insert_entry(
      Repo,
      %{
        actor_id: nil,
        action: "platform.tenant.deletion_requested",
        resource_type: "tenant",
        resource_id: id,
        trace_id: nil,
        before_state: nil,
        after_state: %{"tenant_id" => id, "deletion_requested_at" => DateTime.to_iso8601(at)}
      },
      platform_prefix
    )
  end

  # ── create ──────────────────────────────────────────────────────────────

  defp do_create(request, platform_prefix, server_url) do
    tenant = Repo.get(Tenant, request.tenant_id)
    lifecycle = Repo.get(Lifecycle, request.tenant_id)

    case {tenant, lifecycle} do
      {%Tenant{}, nil} ->
        {:error, :conflict}

      {nil, nil} ->
        insert_new(request, platform_prefix, server_url)

      {%Tenant{}, %Lifecycle{lifecycle: "active"}} ->
        complete(request, tenant, lifecycle, platform_prefix, server_url, :existing)

      {%Tenant{}, %Lifecycle{}} ->
        # Suspended or expired before the grant or the bind finished: resume, then repeat.
        {:error, :conflict}
    end
  end

  defp insert_new(request, platform_prefix, server_url) do
    with :ok <- probe_realm(request.idp_realm_id),
         :ok <- not_taken(request) do
      attrs = %{
        id: request.tenant_id,
        slug: Request.slug(request.tenant_id),
        display_name: request.name
      }

      case insert_tenant_and_lifecycle(attrs, request) do
        {:ok, tenant, lifecycle, demo_count} ->
          alarm_if_reached(demo_count)
          complete(request, tenant, lifecycle, platform_prefix, server_url, :created)

        {:error, :exists} ->
          {:error, :conflict}

        {:error, {:limit, which}} ->
          {:error, {:limit, which, request.language}}
      end
    end
  end

  # REQ-572 criterion 19: the demo cap. The advisory transaction lock serialises creates of different
  # tenant ids (the per-tenant session lock of with_lock/2 uses another key, so the two cannot
  # deadlock), so the count cannot be overshot by a race. Only a NEW tenant is checked; a replay of an
  # existing one never reaches this function.
  defp insert_tenant_and_lifecycle(attrs, request) do
    Repo.transaction(fn ->
      Repo.query!(
        "SELECT pg_advisory_xact_lock(hashtextextended('letflow.provisioner.demo_cap', 0))"
      )

      check_budget(
        :source_ip_key,
        request.source_ip_key,
        Config.source_daily_budget(),
        :source_budget
      )

      check_budget(
        :email_domain_key,
        request.email_domain_key,
        Config.email_domain_daily_budget(),
        :email_domain_budget
      )

      demo_count = demo_count()
      if demo_count >= Config.demo_cap(), do: Repo.rollback({:limit, :demo_cap})

      with {:ok, tenant} <- Identity.create_provisioned_tenant(attrs),
           {:ok, lifecycle} <-
             Repo.insert(
               struct(Lifecycle, %{
                 tenant_id: tenant.id,
                 lifecycle: "active",
                 tier: request.tier,
                 language: request.language,
                 expires_at: request.expires_at,
                 source_ip_key: request.source_ip_key,
                 email_domain_key: request.email_domain_key,
                 default_modules_state:
                   if(Config.default_modules() == [], do: "done", else: "pending")
               })
             ) do
        {tenant, lifecycle, demo_count + 1}
      else
        {:error, :exists} -> Repo.rollback(:exists)
        {:error, _changeset} -> Repo.rollback(:exists)
      end
    end)
    |> case do
      {:ok, {tenant, lifecycle, count}} -> {:ok, tenant, lifecycle, count}
      {:error, reason} -> {:error, reason}
    end
  end

  # T-1621: creations by one key in the last 24 h, deleted tenants included (an abuse budget, not a live
  # count). Parameterised on a bytea column (INV-7); a nil key or a budget of 0 skips the check.
  @doc false
  def check_budget(_field, nil, _budget, _which), do: :ok
  def check_budget(_field, _key, 0, _which), do: :ok

  def check_budget(field, key, budget, which) do
    cutoff = DateTime.add(DateTime.utc_now(), -86_400, :second)

    used =
      Repo.aggregate(
        from(l in Lifecycle, where: field(l, ^field) == ^key and l.inserted_at > ^cutoff),
        :count
      ) +
        Repo.aggregate(
          from(a in Admission,
            where:
              field(a, ^field) == ^key and a.inserted_at > ^cutoff and
                fragment(
                  "NOT EXISTS (SELECT 1 FROM tenant_lifecycles l WHERE l.tenant_id = ?)",
                  a.tenant_id
                )
          ),
          :count
        )

    if used >= budget, do: Repo.rollback({:limit, which}), else: :ok
  end

  # T-2728: a process create's RESERVATION (an admission whose lifecycle row is not written yet) counts
  # like the lifecycle row it will become, so the cap holds while instances are in flight.
  @doc false
  def demo_count do
    Repo.aggregate(
      from(l in Lifecycle, where: l.tier == "demo" and l.lifecycle != "deleted"),
      :count
    ) +
      Repo.aggregate(
        from(a in Admission,
          where:
            a.tier == "demo" and
              fragment(
                "NOT EXISTS (SELECT 1 FROM tenant_lifecycles l WHERE l.tenant_id = ?)",
                a.tenant_id
              )
        ),
        :count
      )
  end

  # Counts only (no tenant data): one warning per create that leaves the count at or above the threshold.
  defp alarm_if_reached(count) do
    if count >= Config.demo_alarm_threshold() do
      Logger.warning(
        "provisioner: demo tenant count reached the alarm threshold (count=#{count}, cap=#{Config.demo_cap()})"
      )
    end
  end

  defp complete(request, tenant, lifecycle, platform_prefix, server_url, outcome) do
    with {:ok, tenant} <- ensure_provisioned(tenant),
         {:ok, record} <-
           ensure_onboarding(tenant, request) |> compensate_conflict(tenant, outcome),
         :ok <- ensure_grant(tenant, lifecycle, request, platform_prefix),
         :ok <- ensure_realm(tenant, request, platform_prefix) do
      ensure_default_modules(tenant, lifecycle)

      {:ok, outcome,
       %{
         tenant_id: tenant.id,
         status: "active",
         server_url: server_url,
         handover: %{login_url: "https://" <> record.hostname}
       }}
    end
  end

  # T-3233: a hostname conflict is terminal (a repeat of the call meets the same owner of the host), so
  # a tenant THIS call created (`:created`, never a replay) is undone through `TenantPurge` instead of
  # staying with a schema and no onboarding row. A transient `:internal` is NOT compensated: a repeat of
  # the create with the same tenant id completes it (decision 0072 D3).
  defp compensate_conflict({:error, :conflict} = error, tenant, :created) do
    case TenantPurge.compensate_creation(tenant.id) do
      {:ok, _outcome} ->
        :ok

      {:error, reason} ->
        Logger.error(
          "provisioner: compensation not done (tenant_id=#{inspect(tenant.id)}, reason=#{inspect(reason)})"
        )
    end

    error
  end

  defp compensate_conflict(result, _tenant, _outcome), do: result

  # T-1580: the last step. A failure here never fails the create: the state `failed` (plus
  # "<module_id>:<code>") is recorded and the next replay of the create call retries. Rows made before
  # the column existed are `not_applicable` and are never touched.
  defp ensure_default_modules(tenant, %Lifecycle{default_modules_state: state} = lifecycle)
       when state in ["pending", "failed"] do
    changes =
      case TenantInstallDefaultModules.ensure_default_modules(tenant.id) do
        {:ok, :done} -> [default_modules_state: "done", default_modules_failure: nil]
        {:error, text} -> [default_modules_state: "failed", default_modules_failure: text]
      end

    lifecycle |> Ecto.Changeset.change(changes) |> Repo.update()
    :ok
  rescue
    _error ->
      Logger.error(
        "provisioner: default module state not recorded (tenant_id=#{inspect(tenant.id)})"
      )

      :ok
  end

  defp ensure_default_modules(_tenant, _lifecycle), do: :ok

  defp ensure_provisioned(%Tenant{status: :active} = tenant), do: {:ok, tenant}

  defp ensure_provisioned(%Tenant{id: id}) do
    case TenantProvision.provision_and_migrate(id) do
      {:ok, _registration} -> {:ok, Repo.get!(Tenant, id)}
      {:error, _reason} -> {:error, :internal}
    end
  end

  defp ensure_onboarding(tenant, request) do
    case Repo.get_by(OnboardingRecord, tenant_id: tenant.id) do
      %OnboardingRecord{} = record ->
        {:ok, record}

      nil ->
        case Identity.create_onboarding(%{
               tenant_id: tenant.id,
               slug: tenant.slug,
               hostname: request.hostname
             }) do
          {:ok, record} -> {:ok, record}
          {:error, :duplicate_hostname} -> {:error, :conflict}
          {:error, _other} -> {:error, :internal}
        end
    end
  end

  defp ensure_grant(_tenant, %Lifecycle{owner_grant_stored: true}, _request, _platform_prefix),
    do: :ok

  defp ensure_grant(tenant, lifecycle, request, platform_prefix) do
    with {:ok, prefix} <- TenantProvisioning.schema_name_for_tenant(tenant.id),
         stored when stored in [:ok, :duplicate] <- store_grant(request, prefix, platform_prefix),
         {:ok, _row} <-
           lifecycle |> Ecto.Changeset.change(owner_grant_stored: true) |> Repo.update() do
      :ok
    else
      _failure ->
        Logger.error(
          "provisioner: pending administrator grant not stored (tenant_id=#{inspect(tenant.id)})"
        )

        {:error, :internal}
    end
  end

  defp store_grant(request, prefix, platform_prefix) do
    case PendingAdminGrants.create_provisioned(request.email_key,
           prefix: prefix,
           platform_prefix: platform_prefix
         ) do
      {:ok, _grant} -> :ok
      {:error, :duplicate} -> :duplicate
      {:error, _other} -> :failed
    end
  end

  defp ensure_realm(%Tenant{idp_realm_id: realm}, _request, _platform_prefix)
       when is_binary(realm),
       do: :ok

  defp ensure_realm(tenant, request, platform_prefix) do
    with :ok <- probe_realm(request.idp_realm_id) do
      case Identity.bind_provisioned_realm(tenant.id, request.idp_realm_id,
             platform_prefix: platform_prefix
           ) do
        {:ok, _tenant} -> :ok
        {:error, :realm_already_bound} -> :ok
        {:error, :duplicate_realm} -> {:error, :conflict}
        {:error, _other} -> {:error, :internal}
      end
    end
  end

  @doc false
  def probe_realm(realm) do
    case RealmProbe.verify(realm) do
      :ok -> :ok
      {:error, :not_found} -> {:error, {:invalid, "idp_realm_id"}}
      {:error, :unreachable} -> {:error, :internal}
    end
  end

  @doc false
  def not_taken(request) do
    cond do
      Letflow.TenantHosts.taken?(request.hostname, nil) ->
        {:error, :conflict}

      is_binary(request.idp_realm_id) and
          match?({:ok, _}, Identity.resolve_tenant_by_realm(request.idp_realm_id)) ->
        {:error, :conflict}

      true ->
        :ok
    end
  end

  # ── transitions ─────────────────────────────────────────────────────────

  defp do_transition(id, action, platform_prefix) do
    case Repo.get(Lifecycle, id) do
      nil ->
        {:error, :not_found}

      # T-4525: an operator tenant is not a tenant of the provisioner's registry (decision 0072
      # P6): the credential's own transitions do not reach it.
      %Lifecycle{} = row ->
        if Lifecycle.operator_row?(row) do
          {:error, :not_found}
        else
          do_transition_registered(row, id, action, platform_prefix)
        end
    end
  end

  defp do_transition_registered(
         %Lifecycle{deletion_requested_at: %DateTime{}},
         _id,
         :resume,
         _platform_prefix
       ) do
    # REQ-572 criterion 18(c): once deletion is requested a tenant is never resumed (also after
    # the purge). Expire stays allowed; retention then counts from expires_at.
    {:error, :conflict}
  end

  defp do_transition_registered(
         %Lifecycle{lifecycle: from, purged_at: purged_at} = row,
         id,
         action,
         platform_prefix
       ) do
    case {purged_at, @transitions |> Map.fetch!(action) |> Map.get(from)} do
      {nil, :noop} -> {:ok, %{tenant_id: id, status: from}}
      {nil, {:to, to}} -> apply_transition(row, from, to, platform_prefix)
      {_purged, _} -> {:error, :conflict}
    end
  end

  defp apply_transition(row, from, to, platform_prefix) do
    tenant = Repo.get!(Tenant, row.tenant_id)

    result =
      Repo.transaction(fn ->
        with :ok <- set_tenant_status(tenant, to),
             {:ok, _row} <- row |> Ecto.Changeset.change(lifecycle: to) |> Repo.update(),
             {:ok, _entry} <- audit_change(row.tenant_id, from, to, platform_prefix) do
          :ok
        else
          {:error, :platform_tenant_protected} -> Repo.rollback(:conflict)
          _failure -> Repo.rollback(:internal)
        end
      end)

    case result do
      {:ok, :ok} ->
        if from == "active" and to != "active", do: TenantLifecycle.release_runtime(tenant)
        {:ok, %{tenant_id: row.tenant_id, status: to}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # Suspended -> expired keeps the tenant inactive: nothing to change on the tenants row.
  defp set_tenant_status(%Tenant{status: :inactive}, to) when to != "active", do: :ok

  defp set_tenant_status(%Tenant{slug: slug}, "active") do
    case Identity.reactivate_tenant(slug) do
      {:ok, _tenant} -> :ok
      _failure -> {:error, :status}
    end
  end

  defp set_tenant_status(%Tenant{slug: slug}, _deactivated) do
    case Identity.deactivate_tenant(slug) do
      {:ok, _tenant} -> :ok
      {:error, :platform_tenant_protected} = refused -> refused
      _failure -> {:error, :status}
    end
  end

  defp audit_change(tenant_id, from, to, platform_prefix) do
    Letflow.Audit.insert_entry(
      Repo,
      %{
        actor_id: nil,
        action: "platform.tenant_lifecycle.changed",
        resource_type: "tenant",
        resource_id: tenant_id,
        trace_id: nil,
        before_state: nil,
        after_state: %{"tenant_id" => tenant_id, "from" => from, "to" => to}
      },
      platform_prefix
    )
  end

  # ── plumbing ────────────────────────────────────────────────────────────

  defp platform_prefix do
    case PlatformTenant.platform_prefix() do
      {:ok, prefix} -> {:ok, prefix}
      :error -> {:error, :internal}
    end
  end

  defp server_url do
    case Application.get_env(:letflow, :provisioner_public_base_url) do
      url when is_binary(url) and url != "" -> {:ok, url}
      _unset -> {:error, :internal}
    end
  end

  defp cast_id(raw) when is_binary(raw), do: Ecto.UUID.cast(raw)
  defp cast_id(_raw), do: :error

  defp iso(nil), do: nil
  defp iso(%DateTime{} = at), do: DateTime.to_iso8601(at)

  # The whole call runs under a per-tenant session advisory lock. Any raise or exit is rescued here
  # (fixed log line: exception class and tenant id only) and answers :internal.
  @doc false
  @spec with_lock(term(), (-> result)) :: result | {:error, :internal} when result: term()
  def with_lock(tenant_id, fun) do
    Repo.checkout(fn ->
      Repo.query!("SELECT pg_advisory_lock(hashtextextended($1, 0))", [tenant_id])

      try do
        fun.()
      after
        Repo.query!("SELECT pg_advisory_unlock(hashtextextended($1, 0))", [tenant_id])
      end
    end)
  rescue
    exception ->
      Logger.error(
        "provisioner call failed (tenant_id=#{inspect(tenant_id)}, exception=#{inspect(exception.__struct__)})"
      )

      {:error, :internal}
  catch
    :exit, reason ->
      Logger.error(
        "provisioner call failed (tenant_id=#{inspect(tenant_id)}, exit=#{inspect(exit_tag(reason))})"
      )

      {:error, :internal}
  end

  defp exit_tag({tag, _detail}) when is_atom(tag), do: tag
  defp exit_tag(tag) when is_atom(tag), do: tag
  defp exit_tag(_other), do: :other
end
