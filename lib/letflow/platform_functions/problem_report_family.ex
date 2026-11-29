defmodule Letflow.PlatformFunctions.ProblemReportFamily do
  @moduledoc """
  The problem report family's catalogue entries (T-3022, BP-PLATFORM-12 G1; the
  design record `docs/design-bp-platform-12.md` sections 4, 5 and 10).

  These are DECLARATIONS, like `Letflow.PlatformFunctions.TenantFamily`'s and
  `Letflow.PlatformFunctions.DefinitionFamily`'s: the function name, the typed inputs
  and their source classes, the outputs, the permission the activator and the starter
  must hold, the side effects, the idempotency key and the fact that the whole family
  runs only in the platform tenant (INV-10). The bodies live in
  `lib/letflow/platform_functions/impl/`.

  ## The two entries

      problem_report.read -> problem_report.require_closed

  `problem_report.read` is a READ: it reads the report the platform owner is about to
  handle and answers its status and its number. It exists so the next steps work on
  FACTS (the status of the report, its number) and not on the text a company wrote.

  `problem_report.require_closed` is a READ too: it passes when the report is closed
  (`answered`, `fixed` or `not_done`) and is refused with
  `platform_call_report_not_closed` while the report is still open. It is retryable by
  design: the owner decides the report through the inbox route and the failed step is
  retried (`Letflow.Instances.StepRetry`).

  ## The permission

  `:ProblemReportsManage`, the PLATFORM-scope atom the owner inbox routes already
  declare (`GET /platform-problem-reports` and the decision route). The family therefore
  requires the same authority as the routes that do the deciding: a holder of the atom is
  the platform administrator of the platform tenant, and nobody else.

  The open point D4 of the design record asked whether the catalogue validator accepts a
  permission other than `:TenantsManage`. It does: `Letflow.PlatformFunctions.Entry`
  validates that the permission is an ATOM, not WHICH atom, and the activator evaluates
  the compiled catalogue's own permission atoms
  (`Letflow.PlatformFunctions.Catalog.permission_atoms/0`), so `:ProblemReportsManage` is
  evaluated and recorded in the signed `activated_by` document exactly like
  `:TenantsManage` is. The family keeps its own atom; it does not borrow the tenant
  family's.

  ## The inputs are start, never person

  `report_id` is a START input in both entries: the id of the report comes from the
  start form of the person who started the instance (the platform owner, who holds the
  permission), never from the completer of the human task in the middle of the process.
  A human task's completer may not decide what the platform steps read (the T-2430 rule
  carried over by source class).

  ## The idempotency key

  Both entries are keyed by the report itself: the report is what the process is about,
  so a repeat of the same step is the same call (the first result is returned) and a
  second instance for the same report is refused as a key reuse rather than handled
  twice.
  """

  alias Letflow.PlatformFunctions.Entry
  alias Letflow.PlatformFunctions.Entry.Input
  alias Letflow.PlatformFunctions.Entry.Output
  alias Letflow.PlatformFunctions.Entry.SideEffect

  @permission :ProblemReportsManage
  @version "1"

  @doc """
  The entries this family declares, in chain order.
  """
  @spec entries() :: [Entry.t()]
  def entries do
    [read(), require_closed()]
  end

  @doc """
  The permission atom every entry of the family requires.
  """
  @spec permission() :: atom()
  def permission, do: @permission

  # The READ: the status and the number of the report, and nothing else. The customer's
  # text never leaves the platform schema (INV-4), so the outputs carry two words.
  defp read do
    %Entry{
      name: "problem_report.read",
      family: :platform,
      version: @version,
      inputs: [%Input{name: "report_id", type: :uuid, required: true, source_class: :start}],
      outputs: [
        %Output{name: "report_status", type: :string},
        %Output{name: "report_number", type: :string}
      ],
      permission: @permission,
      side_effects: [
        %SideEffect{
          text: "reads the report of the platform inbox and answers its status and its number",
          class: :read
        }
      ],
      idempotency_key: ["report_id"],
      platform_tenant_only: true
    }
  end

  # The closing CHECK: it reads the same report and passes only when it is closed. It
  # writes nothing, so its side-effect class is the read class as well.
  defp require_closed do
    %Entry{
      name: "problem_report.require_closed",
      family: :platform,
      version: @version,
      inputs: [%Input{name: "report_id", type: :uuid, required: true, source_class: :start}],
      outputs: [],
      permission: @permission,
      side_effects: [
        %SideEffect{
          text: "reads the report and answers whether it is closed; writes nothing",
          class: :read
        }
      ],
      idempotency_key: ["report_id"],
      platform_tenant_only: true
    }
  end
end
