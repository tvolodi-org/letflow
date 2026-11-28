defmodule Letflow.PlatformFunctions.PromotionGuard do
  @moduledoc """
  The CROSS-TENANT guard of the promotion process (T-3021, BP-PLATFORM-14 PROMOTE-1;
  the design record `docs/design-bp-platform-14.md` section 3, the guard of the
  process that BP-17 leaves open).

  The route's own guard (`Letflow.Api.TenantTarget.authorize_target_tenant/2`)
  answers "may this caller name this tenant id" -- it is for a request path with a
  company token, and it does not fit a platform step: a step has no request, no
  company token and no `auth_context`; it runs in the PLATFORM tenant (INV-10),
  and the destination becomes an explicit step input. So the process needs its own
  guard, and this module is it.

  ## One implementation for both bodies

  `definition.promote_check` and `definition.promote` are SIBLING paths to the same
  write, so they call ONE guard here: a check that exists on one path and not on
  the other is a hole (the SF-04 rule of the security classes). The guard is not a
  body of the catalogue, so it lives beside the family module and not under
  `impl/`: the failure-vocabulary probe reads the implementation directory and
  expects every module there to be a REGISTERED body.

  ## The checks, in order

    0. the ARGUMENT shape: the process key is a non-empty bounded string
       (SF-01: the byte bound runs before any per-character work);
    1. both tenant ids are canonical UUIDs (`Letflow.PlatformTenant.uuid?/1`);
    2. the source is not the target;
    3. both tenants exist, are active, are not purged and are provisioned;
    4. the source is not a production tenant, and the target is not the platform
       tenant itself;
    5. the STARTER is an ACTIVE user who still holds `:PromotionsManage` with
       platform scope.

  Step 0 of the design record (the step runs in the platform tenant) is proven by
  `Letflow.PlatformFunctions.Guard` before any body runs, and re-proven here by the
  platform prefix the starter is read from: a body that cannot reach the platform
  tenant's own event store has no starter and no authority.

  ## ONE code for the tenant refusals

  An unknown id, a malformed id, an inactive tenant, a purged tenant and a tenant
  that was never provisioned all answer `platform_call_promotion_tenant_refused`:
  a caller may not tell them apart (INV-5, no oracle -- SF-06). A production
  source answers `platform_call_promotion_source_invalid` (the existing
  `invalid_promotion_source` rule of the promotion code), and a starter without the
  authority answers `platform_call_promotion_forbidden` (the design's section 6
  maps the guard's step f to that code; a step with no recorded starter is a
  starter without the authority).

  ## Who the starter is

  The STARTER of the instance: the `actor_id` of the instance's own
  `INSTANCE_STARTED` event in the platform tenant (engine-owned), never a variable
  a starter or a completer can set. The approver's context is never borrowed: the
  authority that runs the call is the authority that asked for it.

  The CREDENTIAL that started the instance is a different question, and it is
  answered at the START gate (`Letflow.Definitions.StartPermission`): a start of a
  definition that calls a platform-only entry whose permission is a tenant-scope
  permission needs `:PLATFORM_ADMIN` among the roles the caller PRESENTED, so a
  narrow token of a platform administrator is refused there, before anything is
  armed. What this guard re-checks is the starter's CURRENT authority: the roles
  the identity store holds for that user at the moment the step runs, and the
  fact that the user row is still ACTIVE. A starter whose roles were revoked, or
  whose user was deactivated, after the start is refused here.

  Never raises (INV-8): every failure is an `{:error, code}`.
  """

  alias Letflow.Api.Authorization
  alias Letflow.Definitions.PromotionPlan
  alias Letflow.EventStore
  alias Letflow.Identity
  alias Letflow.Identity.Tenant
  alias Letflow.PlatformFunctions.Impl.SystemCaller
  alias Letflow.PlatformFunctions.Impl.TenantCreate
  alias Letflow.PlatformTenant
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @typedoc "The stable code of a refused promotion step."
  @type refusal ::
          :platform_call_arg_invalid
          | :platform_call_promotion_forbidden
          | :platform_call_promotion_source_invalid
          | :platform_call_promotion_tenant_refused

  @typedoc "What the guard proves about one promotion call."
  @type context :: %{
          source_tenant_id: String.t(),
          target_tenant_id: String.t(),
          process_key: String.t(),
          source_prefix: String.t(),
          target_prefix: String.t(),
          starter: String.t(),
          roles: [String.t()]
        }

  @doc """
  Runs the whole guard over the resolved arguments of one promotion call.

  `inputs` are the entry's declared input names to their values; `dispatch` is the
  dispatcher's own map (its `instance_id` names the instance whose start event
  carries the starter).
  """
  @spec check(map(), map()) :: {:ok, context()} | {:error, refusal()}
  def check(inputs, dispatch) when is_map(inputs) and is_map(dispatch) do
    with :ok <- process_key(Map.get(inputs, "process_key")),
         {:ok, source_id} <- uuid(Map.get(inputs, "source_tenant_id")),
         {:ok, target_id} <- uuid(Map.get(inputs, "target_tenant_id")),
         :ok <- distinct(source_id, target_id),
         {:ok, source_prefix} <- tenant(source_id),
         {:ok, target_prefix} <- tenant(target_id),
         :ok <- source_not_production(source_id),
         :ok <- target_not_platform(target_id),
         {:ok, starter} <- starter(Map.get(dispatch, :instance_id)),
         {:ok, roles} <- authorized(starter) do
      {:ok,
       %{
         source_tenant_id: source_id,
         target_tenant_id: target_id,
         process_key: Map.get(inputs, "process_key"),
         source_prefix: source_prefix,
         target_prefix: target_prefix,
         starter: starter,
         roles: roles
       }}
    end
  end

  def check(_inputs, _dispatch), do: {:error, :platform_call_arg_invalid}

  # The process key is a start value: bounded before any per-character work
  # (SF-01). The shared length rule of the family is `tenant.create`'s.
  defp process_key(key), do: TenantCreate.bounded(key)

  defp uuid(value) do
    if PlatformTenant.uuid?(value),
      do: {:ok, value},
      else: {:error, :platform_call_promotion_tenant_refused}
  end

  defp distinct(source_id, target_id) do
    if String.downcase(source_id) == String.downcase(target_id),
      do: {:error, :platform_call_promotion_tenant_refused},
      else: :ok
  end

  # Guard d: unknown, inactive, purged and never-provisioned all answer the SAME
  # code (no oracle). The reads happen only after both ids proved to be UUIDs.
  defp tenant(tenant_id) do
    with %Tenant{} = tenant <- Repo.get(Tenant, tenant_id),
         :ok <- active(tenant),
         :ok <- not_purged(tenant_id),
         {:ok, schema} <- TenantProvisioning.registered_schema(tenant_id) do
      {:ok, schema}
    else
      _unknown_inactive_purged_or_unprovisioned ->
        {:error, :platform_call_promotion_tenant_refused}
    end
  end

  defp active(%Tenant{status: :active}), do: :ok
  defp active(_tenant), do: {:error, :platform_call_promotion_tenant_refused}

  defp not_purged(tenant_id) do
    if Identity.tenant_purged?(tenant_id),
      do: {:error, :platform_call_promotion_tenant_refused},
      else: :ok
  end

  # Guard e, first half: the source may not be a production tenant. The rule is
  # the promotion code's own (`PromotionPlan.default_tenant_classifier/1`), reused
  # and not copied, so the two cannot drift apart on what "production" means.
  defp source_not_production(source_id) do
    case PromotionPlan.default_tenant_classifier(source_id) do
      :production -> {:error, :platform_call_promotion_source_invalid}
      :test -> :ok
    end
  end

  # Guard e, second half: the target may not be the platform tenant itself -- the
  # platform's own definitions are not a company's production tenant.
  defp target_not_platform(target_id) do
    if PlatformTenant.platform_tenant?(target_id),
      do: {:error, :platform_call_promotion_tenant_refused},
      else: :ok
  end

  # Guard f: the starter of the instance, read from the engine's own start event.
  defp starter(instance_id) when is_binary(instance_id) do
    with {:ok, prefix} <- platform_prefix(),
         {:ok, events} <- EventStore.read(instance_id, prefix: prefix, up_to_sequence: 1),
         %{actor_id: actor_id} when is_binary(actor_id) <-
           Enum.find(events, &(&1.event_type == "INSTANCE_STARTED")) do
      {:ok, actor_id}
    else
      _no_platform_tenant_or_no_starter -> {:error, :platform_call_promotion_forbidden}
    end
  end

  defp starter(_instance_id), do: {:error, :platform_call_promotion_forbidden}

  # The starter's effective role names in the platform tenant: the authority the
  # step runs under. The approver's roles are never read here.
  #
  # The starter must hold the entry's permission WITH platform scope: the
  # permission alone is not enough (a company administrator of the platform tenant
  # holds `:PromotionsManage` and may not promote across tenants), and platform
  # scope alone is not enough either.
  #
  # The starter's user row must also be ACTIVE: a user deactivated after the
  # start keeps their group memberships, so the roles alone would still say
  # PLATFORM_ADMIN (T-3021, security gate finding).
  defp authorized(starter) do
    with {:ok, prefix} <- platform_prefix(),
         %Identity.User{} = user <- Repo.get(Identity.User, starter, prefix: prefix),
         true <- Identity.active_user?(user) do
      roles = Identity.list_effective_role_names(starter, prefix: prefix)
      facts = PlatformTenant.scope_facts(PlatformTenant.configured_id(), roles)

      allowed =
        facts.platform_scope? and
          Authorization.has_permission_in_scope?(
            Authorization.roles_from_strings(roles),
            :PromotionsManage,
            true
          )

      if allowed, do: {:ok, roles}, else: {:error, :platform_call_promotion_forbidden}
    else
      _no_platform_tenant_or_no_active_starter -> {:error, :platform_call_promotion_forbidden}
    end
  end

  @doc """
  The auth context of the starter: the same shape the promotion routes build from a
  request, with the platform tenant as the tenant and the starter's OWN roles.

  It is what `Letflow.Definitions.PromotionAccess.checker_for/1` and
  `Letflow.Definitions.Activator.from_auth_context/2` read, so the promotion write
  path runs under the authority of the person who asked for it -- never under the
  approver's.
  """
  @spec auth_context(context()) :: map()
  def auth_context(%{starter: starter, roles: roles}) do
    %{user_id: starter, tenant_id: PlatformTenant.configured_id(), roles: roles}
  end

  @doc """
  The schema of the platform tenant, `{:ok, prefix}`, or `:error` when none is
  configured.
  """
  @spec platform_prefix() :: {:ok, String.t()} | :error
  def platform_prefix, do: SystemCaller.platform_prefix()
end
