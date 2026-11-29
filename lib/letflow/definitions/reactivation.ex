defmodule Letflow.Definitions.Reactivation do
  @moduledoc """
  GH #2692 / REQ-515 (decision 0054 D4a.4, open point 9): marks an ACTIVE definition
  `needs_reactivation` when the principal whose authority it was activated under
  (`process_definitions.activated_by`) is gone, deactivated, or no longer holds
  `EntitiesRecordsWrite`.

  The state is a flag on the active row (`needs_reactivation_at` / `needs_reactivation_reason`,
  both NULL when ok), not a fifth `status` value: every reader of `status == :active` and the
  unique active-name index stay untouched. The API shows it as `activation_state`.

  `reconcile_user/2` is public and idempotent. It runs inside the writer's transaction at each
  site that can remove a principal's authority (user deactivation, group member removal, role
  binding writers incl. kind change and move), so the mark is atomic with its cause. Group
  delete (memberless groups only) and IdP sync (adds memberships only) are exempt: they cannot
  remove authority. Residual: if the activator is re-signed and deactivated concurrently, the
  deactivation's row snapshot can miss the re-signed row, which stays unflagged; the run-time
  check still refuses fail-closed. The application
  has no user-delete path; an ABSENT activator is reachable only out of band, and tooling that
  removes a user row calls this function. `Letflow.Engine` stays the fail-closed backstop: its
  run-time check treats an absent or inactive activator as `entity_write_needs_reactivation`.

  Reasons are a closed set (no ids, no free text): `activator_absent`, `activator_deactivated`,
  `activator_lost_entities_records_write`, and `activator_lost_catalogue_permission` (written by
  the run-time authority of a catalogue call: `mark_definition/3`, `mark_lost_call_authority/2`). The audit rows carry no actor (`actor_id: nil`) and
  say so in the row itself: `actor_kind: "system"`, because the caller here is module code and
  not a person (decision (d) of
  `docs/migration/decisions/0094-platform-call-authority.md`; the "nobody" and "the system" are
  told apart by that column). The state projection carries the reason.
  """

  import Ecto.Query

  require Logger

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Identity
  alias Letflow.PlatformTenant
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @type reason ::
          :activator_absent
          | :activator_deactivated
          | :activator_lost_entities_records_write
          | :activator_lost_catalogue_permission

  @doc """
  Marks every ACTIVE, un-flagged definition of tenant schema `prefix` whose recorded activator
  is `user_id` and who no longer qualifies. Returns the ids of the rows marked. A user who still
  holds the authority marks nothing. Idempotent: an already flagged row keeps its first reason.
  """
  @spec reconcile_user(Ecto.UUID.t() | String.t(), String.t()) ::
          {:ok, [Ecto.UUID.t()]} | {:error, term()}
  def reconcile_user(user_id, prefix) when is_binary(user_id) and is_binary(prefix) do
    with {:ok, user_uuid} <- Ecto.UUID.cast(user_id),
         {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix) do
      Repo.transaction(fn -> mark_rows(user_uuid, tenant_id, prefix) end)
    else
      :error -> {:error, :invalid_user_id}
      {:error, _reason} = error -> error
    end
  end

  @doc """
  Marks the ACTIVE definition `id` `needs_reactivation` with `reason`, when it is
  not flagged already. Idempotent: an already flagged row keeps its first reason.

  T-2588 (pilot gap G2): the platform-call authority rule discovers a lost
  permission where the call would run, not where the role binding changed, so
  this is the writer the run-time guard uses. The reason set stays closed.
  """
  @spec mark_definition(Ecto.UUID.t() | String.t(), reason(), String.t()) ::
          {:ok, [Ecto.UUID.t()]} | {:error, term()}
  def mark_definition(id, reason, prefix) when is_binary(prefix) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix) do
      Repo.transaction(fn ->
        row =
          ProcessDefinition
          |> where(
            [d],
            d.id == ^uuid and d.status == :active and is_nil(d.needs_reactivation_at)
          )
          |> lock("FOR UPDATE")
          |> Repo.one(prefix: prefix)

        case row do
          nil -> []
          found -> [mark_row!(found, reason, tenant_id, prefix)]
        end
      end)
      |> case do
        {:ok, ids} -> {:ok, ids}
        {:error, error} -> {:error, error}
      end
    else
      :error -> {:error, :invalid_definition_id}
    end
  end

  @doc """
  The writer of the `module_call` run time (T-3046, D-204 P3): the activator of the definition
  `id` lost the entry's permission, found where the step would have run. Called AFTER the refused
  command rolled back.

  Only a definition the tenant can reactivate is marked
  (`Letflow.Definitions.tenant_may_mutate?/2`). A module-owned row is left alone: a tenant may
  not reactivate it (T-3014) and the module's system activator holds no entry permission, so a
  mark could never be cleared. Its run stays refused until the permission is back.

  Best-effort and total (INV-8): inside a caller's own transaction it writes nothing, and no
  failure changes the refusal the caller already has; the run-time check stays the backstop.
  """
  @spec mark_lost_call_authority(Ecto.UUID.t(), String.t()) :: :ok
  def mark_lost_call_authority(id, prefix) when is_binary(id) and is_binary(prefix) do
    with false <- Repo.in_transaction?(),
         {:ok, definition} <- Definitions.get_by_id(id, prefix: prefix),
         true <- Definitions.tenant_may_mutate?(definition, prefix),
         {:error, reason} <-
           mark_definition(id, :activator_lost_catalogue_permission, prefix) do
      log_mark_failure(id, reason)
    else
      _marked_or_not_applicable -> :ok
    end
  rescue
    exception -> log_mark_failure(id, exception.__struct__)
  end

  # Ids and the failure's tag only (INV-4).
  defp log_mark_failure(id, reason) do
    tag = if is_atom(reason), do: inspect(reason), else: "database_error"
    Logger.warning("could not mark definition #{id} needs_reactivation: #{tag}")
    :ok
  end

  @doc "`reconcile_user/2` for each id; stops at the first error."
  @spec reconcile_users([Ecto.UUID.t() | String.t()], String.t()) ::
          {:ok, [Ecto.UUID.t()]} | {:error, term()}
  def reconcile_users(user_ids, prefix) when is_list(user_ids) do
    Enum.reduce_while(Enum.uniq(user_ids), {:ok, []}, fn user_id, {:ok, acc} ->
      case reconcile_user(user_id, prefix) do
        {:ok, ids} -> {:cont, {:ok, acc ++ ids}}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  @doc """
  `reconcile_users/2` for every current member of group `group_id`. Used by the binding
  writers when a group loses a platform role.
  """
  @spec reconcile_group(Ecto.UUID.t() | String.t(), String.t()) ::
          {:ok, [Ecto.UUID.t()]} | {:error, term()}
  def reconcile_group(group_id, prefix) when is_binary(prefix) do
    user_ids =
      Repo.all(
        from(m in Letflow.Identity.GroupMember,
          where: m.group_id == ^group_id,
          select: m.user_id
        ),
        prefix: prefix
      )

    reconcile_users(user_ids, prefix)
  end

  defp mark_rows(user_id, tenant_id, prefix) do
    rows =
      ProcessDefinition
      |> where([d], d.status == :active and is_nil(d.needs_reactivation_at))
      |> where([d], fragment("?->>'user_id' = ?", d.activated_by, ^user_id))
      |> lock("FOR UPDATE")
      |> Repo.all(prefix: prefix)

    case rows do
      [] ->
        []

      rows ->
        case lost_reason(user_id, tenant_id, prefix) do
          nil -> []
          reason -> Enum.map(rows, &mark_row!(&1, reason, tenant_id, prefix))
        end
    end
  end

  defp lost_reason(user_id, tenant_id, prefix) do
    case Identity.get_user(user_id, prefix: prefix) do
      {:error, :not_found} ->
        :activator_absent

      {:ok, %{status: status}} when status != :active ->
        :activator_deactivated

      {:ok, _user} ->
        roles = Identity.list_effective_role_names(user_id, prefix: prefix)

        case Activator.from_auth_context(
               %{user_id: user_id, roles: roles},
               PlatformTenant.platform_tenant?(tenant_id)
             ) do
          %{entities_records_write?: true} -> nil
          _lost -> :activator_lost_entities_records_write
        end
    end
  end

  defp mark_row!(%ProcessDefinition{id: id} = before, reason, tenant_id, prefix) do
    now = DateTime.utc_now() |> DateTime.truncate(:microsecond)

    seq =
      case Definitions.assign_sequence(tenant_id, prefix) do
        {:ok, seq} -> seq
        {:error, error} -> Repo.rollback(error)
      end

    {1, [updated]} =
      ProcessDefinition
      |> where([d], d.id == ^id)
      |> select([d], d)
      |> Repo.update_all(
        [
          set: [
            needs_reactivation_at: now,
            needs_reactivation_reason: Atom.to_string(reason),
            updated_at: now,
            sequence_number: seq
          ]
        ],
        prefix: prefix
      )

    case Definitions.record_audit(
           "definition.mark_needs_reactivation",
           id,
           before,
           updated,
           prefix
         ) do
      {:ok, _entry} -> id
      {:error, error} -> Repo.rollback(error)
    end
  end
end
