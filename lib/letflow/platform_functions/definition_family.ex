defmodule Letflow.PlatformFunctions.DefinitionFamily do
  @moduledoc """
  The definition family's catalogue entries: promoting a tested process definition
  into another tenant (T-3021, BP-PLATFORM-14 PROMOTE-1; the design record
  `docs/design-bp-platform-14.md` sections 3, 6 and 10).

  These are DECLARATIONS, like `Letflow.PlatformFunctions.TenantFamily`'s: the
  function name, the typed inputs and their source classes, the outputs, the
  permission the activator and the starter must hold, the side effects, the
  idempotency key and the fact that the whole family runs only in the platform
  tenant (INV-10). The bodies live in `lib/letflow/platform_functions/impl/`.

  ## Why a family of its own

  The tenant family is the tenant REGISTRATION chain and its permission is
  `:TenantsManage`. Promoting a definition is a different operation with a
  different permission (`:PromotionsManage`, the atom the promotion routes
  already declare), so it is a family of its own -- a separate module that
  declares its own entries, read by the compiled catalogue through
  `config :letflow, :platform_functions` (decision record
  `docs/migration/decisions/0094-platform-call-authority.md`, decision (a)).

  ## The two entries

      definition.promote_check -> definition.promote

  `definition.promote_check` is a READ: it runs the cross-tenant guard, reads
  the source's active version, computes the promotion plan against the target and
  the conflict check, and writes NOTHING. It exists so the approver sees the plan
  before anything is written (the same split as `tenant.validate` /
  `tenant.create`).

  `definition.promote` is the WRITE: it re-runs the guard (the world may have
  changed during the approval) and copies the source's active definition into the
  target tenant as a new active version.

  ## The inputs are start or step, never person

  `source_tenant_id` and `target_tenant_id` are START inputs (the start form of
  the person who started the instance, confirmed by an approver before the write)
  and `process_key` is a start input too. `source_version` is a STEP input: it
  comes from the output of `definition.promote_check`, never from a human task's
  completer. A write-like entry may not declare a `:person` input at all (the
  T-2430 rule carried over by source class), so the destination is never
  something a completer can decide.

  ## The idempotency key

  `definition.promote_check` is keyed by the three values that make the same
  question the same question: the source tenant, the target tenant and the
  process key.

  `definition.promote` is keyed by `target_tenant_id`, `process_key` and
  `source_version`: the version is what makes a promotion a promotion, so a
  repeat of the same promotion is the same call (the first result is returned)
  and a promotion of another version is another call.

  ## The four decisions of the design record (PM, 27 Nov 2026)

  The design record `docs/design-bp-platform-14.md` section 9 leaves four
  questions to the owner or the PM. The PM approved the record's own
  recommendations, and this family is built on them:

    1. WHO STARTS: the platform administrator only. The tenant administrator
       keeps the existing own-tenant route
       (`POST /tenants/:test_tenant_id/promote/:process_key`); the process is
       the PLATFORM OPERATOR's path. The guard proves it at run time: the
       starter must hold `:PromotionsManage` WITH platform scope, so a
       company administrator of the platform tenant (who holds the permission
       and no platform scope) is refused.
    2. THE TARGET'S TYPE: any active tenant is accepted. The code classifies
       only the SOURCE (a production source is refused); the target is
       accepted whatever its `tenant_type` is, because a stricter rule would be
       a new rule.
    3. NO CODE-LEVEL DESTRUCTIVE GUARD: the catalogue carries no flag that
       says "this write may not run against a tenant the scenario did not
       make". The throwaway-tenant rule of `docs/bp/platform.md` is enough,
       and a scenario that changes a company's definitions runs only against
       tenants the scenario itself created.
    4. THE APPROVER: the approver holds `:PromotionsManage` (the permission of
       both entries). Whether a ONE-PERSON COMPANY may self-approve with a
       switch is decided later: the approval step is a separate build task, and
       it must read the approval-rules mechanism before it offers the switch.
  """

  alias Letflow.PlatformFunctions.Entry
  alias Letflow.PlatformFunctions.Entry.Input
  alias Letflow.PlatformFunctions.Entry.Output
  alias Letflow.PlatformFunctions.Entry.SideEffect

  @permission :PromotionsManage
  @version "1"

  @doc """
  The entries this family declares, in chain order.
  """
  @spec entries() :: [Entry.t()]
  def entries do
    [promote_check(), promote()]
  end

  @doc """
  The permission atom every entry of the family requires.
  """
  @spec permission() :: atom()
  def permission, do: @permission

  # The READ half: what the approver sees before anything is written.
  defp promote_check do
    %Entry{
      name: "definition.promote_check",
      family: :platform,
      version: @version,
      inputs: [
        %Input{name: "source_tenant_id", type: :uuid, required: true, source_class: :start},
        %Input{name: "target_tenant_id", type: :uuid, required: true, source_class: :start},
        %Input{name: "process_key", type: :string, required: true, source_class: :start}
      ],
      outputs: [
        %Output{name: "source_version", type: :string},
        %Output{name: "plan_digest", type: :string},
        %Output{name: "plan_entry_count", type: :integer},
        %Output{name: "target_active_version", type: :string}
      ],
      permission: @permission,
      side_effects: [
        %SideEffect{
          text:
            "reads the source and the target tenant and answers the promotion plan; writes nothing",
          class: :read
        }
      ],
      idempotency_key: ["source_tenant_id", "target_tenant_id", "process_key"],
      platform_tenant_only: true
    }
  end

  # The WRITE half: the copy itself.
  #
  # The side-effect class: the closed list of classes is `:read`,
  # `:write_tenant_registry`, `:ddl` and `:outbound`, and there is no class for
  # "a definition row". The write here is a row of the TARGET tenant's own
  # registry of process definitions, so it takes `:write_tenant_registry` -- the
  # same reasoning `tenant.set_script_policy` used for the policy row of a
  # registered tenant. What matters for the fence is that the entry is WRITE-LIKE
  # (`Letflow.PlatformFunctions.Entry.write_like?/1`): a write-like entry may
  # read no variable a human task may write, and a graph that carries a foreign
  # source next to it is refused.
  defp promote do
    %Entry{
      name: "definition.promote",
      family: :platform,
      version: @version,
      inputs: [
        %Input{name: "source_tenant_id", type: :uuid, required: true, source_class: :start},
        %Input{name: "target_tenant_id", type: :uuid, required: true, source_class: :start},
        %Input{name: "process_key", type: :string, required: true, source_class: :start},
        %Input{name: "source_version", type: :string, required: true, source_class: :step}
      ],
      outputs: [
        %Output{name: "promoted_definition_id", type: :uuid},
        %Output{name: "promoted_version", type: :string}
      ],
      permission: @permission,
      side_effects: [
        %SideEffect{
          text: "writes a new version of a process definition into the target tenant",
          class: :write_tenant_registry
        }
      ],
      idempotency_key: ["target_tenant_id", "process_key", "source_version"],
      platform_tenant_only: true
    }
  end
end
