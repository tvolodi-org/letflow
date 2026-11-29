defmodule Letflow.PlatformFunctions.Impl.DefinitionPromote do
  @moduledoc """
  The body of `definition.promote` (T-3021, BP-PLATFORM-14 PROMOTE-1; the design
  record `docs/design-bp-platform-14.md` sections 3 and 6).

  The WRITE half of the promotion: it copies the source's active definition into the
  target tenant as a new active version. The copy itself is NOT re-implemented here:
  the whole write path of the product (`Letflow.Definitions.Promotion.promote_active_definition/5`,
  with its plan, its conflict check, its audit row and its event) is called, not copied.

  ## What it does, in order

    1. the cross-tenant guard (`Letflow.PlatformFunctions.PromotionGuard`), AGAIN: the
       world may have changed during the approval -- a tenant may have been suspended
       or purged, the source may have become a production tenant, and the starter may
       have lost the authority;
    2. the repeat: the target already carries the row THIS call wrote (this starter,
       and a promotion audit entry naming this source tenant), so the FIRST result is
       returned and nothing is written a second time;
    3. the approved version: the source's CURRENT active version must still be the one
       the approver saw (`source_version`, a `:step` input from `definition.promote_check`).
       A source that moved on answers `platform_call_promotion_conflict`; a source that
       has no active definition for the key at all answers
       `platform_call_source_definition_missing`;
    4. the promotion itself.

  ## Who the actor is

  A platform step has no request and no operator of its own
  (`Letflow.PlatformFunctions.Impl.SystemCaller`), but the promotion write path needs
  one: it stamps the new row's `created_by` and writes the audit entry. The person is
  therefore the STARTER of the instance, read by the guard from the engine's own
  `INSTANCE_STARTED` event -- never a variable a starter or a completer can set, and
  never the approver's context.

  ## What it never does

  It never raises (INV-8): every failure is an `{:error, code}` of the vocabulary of
  the design record's section 6. A failure of the event append AFTER the row has
  committed is `platform_call_promotion_failed` and the version pointer stays moved --
  the gap the promotion code's own moduledoc states.
  """

  alias Letflow.Audit.Entry, as: AuditEntry
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Definitions.Promotion
  alias Letflow.Definitions.PromotionAccess
  alias Letflow.EventStore.PlatformEvents
  alias Letflow.PlatformFunctions.Impl.TenantCreate
  alias Letflow.PlatformFunctions.PromotionGuard
  alias Letflow.Repo

  import Ecto.Query, only: [from: 2]

  @typedoc "The stable code of a refused promotion."
  @type refusal ::
          :platform_call_arg_invalid
          | :platform_call_promotion_conflict
          | :platform_call_promotion_duplicate_version
          | :platform_call_promotion_failed
          | :platform_call_promotion_forbidden
          | :platform_call_promotion_source_invalid
          | :platform_call_promotion_tenant_refused
          | :platform_call_source_definition_missing

  @doc """
  Runs the step over the resolved arguments.

  `context` carries the resolved `inputs` (the entry's declared input names to their
  values) and the `dispatch` (the dispatcher's own map, whose `instance_id` names the
  instance whose start event carries the starter).
  """
  @spec run(map()) :: {:ok, map()} | {:error, refusal()}
  def run(%{inputs: inputs, dispatch: dispatch}) when is_map(inputs) and is_map(dispatch) do
    with {:ok, ctx} <- PromotionGuard.check(inputs, dispatch),
         {:ok, source_version} <- approved_version(inputs),
         {:ok, promoted} <- promote(ctx, source_version) do
      {:ok,
       %{
         "promoted_definition_id" => promoted.definition_id,
         "promoted_version" => promoted.version
       }}
    end
  rescue
    _error -> {:error, :platform_call_promotion_failed}
  catch
    _kind, _reason -> {:error, :platform_call_promotion_failed}
  end

  def run(_other), do: {:error, :platform_call_arg_invalid}

  # The approved version: the one `definition.promote_check` read and the approver saw.
  # It is a step output, so it is bounded like any other input (SF-01).
  defp approved_version(inputs) do
    version = Map.get(inputs, "source_version")

    with :ok <- TenantCreate.bounded(version), do: {:ok, version}
  end

  # The repeat comes FIRST: a call that already happened answers with its first
  # result, and the world is not read again.
  defp promote(ctx, source_version) do
    case replay(ctx, source_version) do
      {:ok, result} -> {:ok, result}
      :no_replay -> write(ctx, source_version)
    end
  end

  # The target already carries a row for this key and this version. It is THIS call's
  # result only when the starter wrote it (the promotion stamps the actor as the row's
  # `created_by`) AND the promotion's own audit entry of that row names the same source
  # tenant (written in the transaction that activated the row, so a row nobody promoted
  # has none). Any other row is not our result: the promotion runs and answers
  # `platform_call_promotion_duplicate_version` for it. A later status of the row (a
  # newer version deprecated it) does not undo the first result.
  defp replay(ctx, source_version) do
    row =
      Repo.get_by(ProcessDefinition, [name: ctx.process_key, version: source_version],
        prefix: ctx.target_prefix
      )

    case row do
      %ProcessDefinition{id: id, version: version, created_by: created_by} ->
        if same_actor?(created_by, ctx.starter) and promoted_from_source?(ctx, id),
          do: {:ok, %{definition_id: id, version: version}},
          else: :no_replay

      nil ->
        :no_replay
    end
  end

  defp promoted_from_source?(ctx, definition_id) do
    query =
      from(a in AuditEntry,
        where:
          a.resource_type == "definition" and a.resource_id == ^definition_id and
            a.action == "definition.promote",
        select: a.after_state
      )

    query
    |> Repo.all(prefix: ctx.target_prefix)
    |> Enum.any?(&match?(%{"source_tenant_id" => id} when id == ctx.source_tenant_id, &1))
  end

  defp same_actor?(created_by, starter) when is_binary(created_by) and is_binary(starter),
    do: String.downcase(created_by) == String.downcase(starter)

  defp same_actor?(_created_by, _starter), do: false

  # The approved version must still be the source's active version.
  defp write(ctx, source_version) do
    with :ok <- source_unchanged(ctx, source_version) do
      call(ctx)
    end
  end

  defp source_unchanged(ctx, source_version) do
    case Repo.get_by(ProcessDefinition, [name: ctx.process_key, status: :active],
           prefix: ctx.source_prefix
         ) do
      nil ->
        {:error, :platform_call_source_definition_missing}

      %ProcessDefinition{version: version} ->
        if version == source_version,
          do: :ok,
          else: {:error, :platform_call_promotion_conflict}
    end
  end

  # The write path of the product, called and not copied.
  defp call(ctx) do
    case Promotion.promote_active_definition(
           ctx.starter,
           ctx.source_tenant_id,
           ctx.target_tenant_id,
           ctx.process_key,
           opts(ctx)
         ) do
      {:ok, result} ->
        {:ok, result}

      {:error, :forbidden} ->
        {:error, :platform_call_promotion_forbidden}

      {:error, :invalid_promotion_source} ->
        {:error, :platform_call_promotion_source_invalid}

      {:error, :invalid_tenant_id} ->
        {:error, :platform_call_promotion_tenant_refused}

      {:error, :source_definition_missing} ->
        {:error, :platform_call_source_definition_missing}

      {:error, {:conflicts, _details}} ->
        {:error, :platform_call_promotion_conflict}

      {:error, :duplicate_version} ->
        {:error, :platform_call_promotion_duplicate_version}

      {:error, _other} ->
        {:error, :platform_call_promotion_failed}
    end
  end

  # The options of the promotion write path: the authority of the starter (the same
  # shape the promotion routes build from a request), the activator that signs the
  # promoted version, and the event appender of the product.
  defp opts(ctx) do
    auth_context = PromotionGuard.auth_context(ctx)

    [
      activator: Activator.from_auth_context(auth_context, true),
      permission_checker: PromotionAccess.checker_for(auth_context),
      event_appender: &PlatformEvents.append_definition_promoted/2
    ]
  end
end
