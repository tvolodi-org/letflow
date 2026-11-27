defmodule Letflow.PlatformFunctions.Impl.DefinitionPromoteCheck do
  @moduledoc """
  The body of `definition.promote_check` (T-3021, BP-PLATFORM-14 PROMOTE-1; the
  design record `docs/design-bp-platform-14.md` sections 3 and 6).

  The READ half of the promotion: it answers "what would be promoted, from where, into
  what" and writes NOTHING. The approver sees its outputs -- the source's version, the
  plan's digest and its size, the target's current active version -- before
  `definition.promote` writes anything.

  ## What it does, in order

    1. the cross-tenant guard (`Letflow.PlatformFunctions.PromotionGuard`): the two
       tenants, the source's type, the starter's authority;
    2. the source's ACTIVE definition for the process key -- its version is one of the
       outputs, and a source that has none is `platform_call_source_definition_missing`;
    3. the promotion plan (`Letflow.Definitions.PromotionPlan.compute_promotion_plan/5`),
       computed against the target with the DEFAULT tenant classifier and the DEFAULT
       variable-schema fetcher: both are the product's own, never a copy;
    4. the conflict check (`Letflow.Definitions.PromotionConflict.reject_if_conflicts/4`)
       against the target's current active version -- if the target moved between the
       plan and this check, the promotion is refused.

  ## What it never does

  It never writes (the entry is a READ) and it never raises (INV-8): every failure is
  an `{:error, code}` of the vocabulary of the design record's section 6. The conflict
  DETAIL is not written anywhere: the dispatch row's failure kind is a closed
  vocabulary of codes (INV-4: no tenant text in a log row).
  """

  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Definitions.PromotionAccess
  alias Letflow.Definitions.PromotionConflict
  alias Letflow.Definitions.PromotionDigest
  alias Letflow.Definitions.PromotionPlan
  alias Letflow.PlatformFunctions.PromotionGuard
  alias Letflow.Repo

  @typedoc "The stable code of a refused check."
  @type refusal ::
          :platform_call_arg_invalid
          | :platform_call_promotion_conflict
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
         {:ok, source_row} <- source_definition(ctx),
         {:ok, plan} <- plan(ctx),
         :ok <- conflicts(ctx, plan) do
      {:ok, outputs(source_row, plan)}
    end
  rescue
    _error -> {:error, :platform_call_promotion_failed}
  catch
    _kind, _reason -> {:error, :platform_call_promotion_failed}
  end

  def run(_other), do: {:error, :platform_call_arg_invalid}

  # The source's ACTIVE definition for the key: the thing that would be copied.
  defp source_definition(ctx) do
    case Repo.get_by(ProcessDefinition, [name: ctx.process_key, status: :active],
           prefix: ctx.source_prefix
         ) do
      %ProcessDefinition{} = row -> {:ok, row}
      nil -> {:error, :platform_call_source_definition_missing}
    end
  end

  # The plan, computed with the product's own defaults. The permission checker is the
  # promotion code's own (`PromotionAccess.checker_for/1`), built from the STARTER's
  # context: the approver's context is never borrowed.
  defp plan(ctx) do
    opts = [permission_checker: PromotionAccess.checker_for(PromotionGuard.auth_context(ctx))]

    case PromotionPlan.compute_promotion_plan(
           ctx.starter,
           ctx.source_tenant_id,
           ctx.target_tenant_id,
           ctx.process_key,
           opts
         ) do
      {:ok, plan} -> {:ok, plan}
      {:error, :forbidden} -> {:error, :platform_call_promotion_forbidden}
      {:error, :invalid_promotion_source} -> {:error, :platform_call_promotion_source_invalid}
      {:error, :invalid_tenant_id} -> {:error, :platform_call_promotion_tenant_refused}
      # An empty plan means the target already carries this definition: there is
      # nothing to promote, and the promotion conflicts with the target's state.
      {:error, :empty_plan} -> {:error, :platform_call_promotion_conflict}
      {:error, _other} -> {:error, :platform_call_promotion_failed}
    end
  end

  # The conflict re-check against the target's CURRENT active version: the target
  # moved between the plan and this check.
  defp conflicts(ctx, plan) do
    case PromotionConflict.reject_if_conflicts(
           ctx.starter,
           ctx.target_tenant_id,
           [ctx.process_key],
           [plan.base_version]
         ) do
      :ok -> :ok
      {:error, {:conflicts, _details}} -> {:error, :platform_call_promotion_conflict}
      {:error, :invalid_tenant_id} -> {:error, :platform_call_promotion_tenant_refused}
      {:error, _other} -> {:error, :platform_call_promotion_failed}
    end
  end

  defp outputs(source_row, plan) do
    %{
      "source_version" => source_row.version,
      "plan_digest" => PromotionDigest.compute_plan_digest(plan),
      "plan_entry_count" => length(plan.entries),
      "target_active_version" => plan.base_version || ""
    }
  end
end
