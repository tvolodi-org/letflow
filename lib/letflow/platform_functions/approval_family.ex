defmodule Letflow.PlatformFunctions.ApprovalFamily do
  @moduledoc """
  The CORE family of the catalogue: the two approval calls of the four-eyes gateway (T-3048,
  D-204 task P4; `docs/design/module-process-conversion.md` section 2.3).

      eyes (approval.four_eyes_required, node_id const "approve")
      eyes_gate --[variables.four_eyes == true]--> approve (HUMAN_TASK) -> post
      eyes_gate --(default)--> self (approval.record_self_approval) -> post

  A core entry belongs to neither the platform nor a module (`family: :core`):

    * it is called by a `module_call` step only, in any tenant (no module install rule, not
      "platform tenant only"), and a `platform_call` that names it answers as an unknown name;
    * it has NO permission of its own (`permission: nil`). What a person must hold is the
      `required_permission` of the approval node the call names, read from the instance's pinned
      graph when it runs (`Letflow.Engine.ApprovalStep`);
    * its one input, `node_id`, is a `const` of the definition (activation refuses a variable),
      so no starter and no completer chooses which step's setting is read;
    * its body is the ENGINE's own (`Letflow.Engine.ApprovalStep`), not a write handler: it needs
      the credential of the command that entered the step, which no variable may carry.
  """

  alias Letflow.PlatformFunctions.Entry
  alias Letflow.PlatformFunctions.Entry.Input
  alias Letflow.PlatformFunctions.Entry.Output
  alias Letflow.PlatformFunctions.Entry.SideEffect

  @four_eyes_required "approval.four_eyes_required"
  @record_self_approval "approval.record_self_approval"
  @version "1"

  @doc "The name of the read: must a second person approve?"
  @spec four_eyes_required_name() :: String.t()
  def four_eyes_required_name, do: @four_eyes_required

  @doc "The name of the write: the audit row of a self-approval (four eyes off)."
  @spec record_self_approval_name() :: String.t()
  def record_self_approval_name, do: @record_self_approval

  @doc "The entries this family declares."
  @spec entries() :: [Entry.t()]
  def entries, do: [four_eyes_required(), record_self_approval()]

  defp four_eyes_required do
    entry(
      @four_eyes_required,
      [%Output{name: "four_eyes", type: :boolean}],
      %SideEffect{
        text:
          "reads the tenant's four-eyes setting of an approval step and the caller's credential; " <>
            "writes nothing",
        class: :read
      }
    )
  end

  defp record_self_approval do
    entry(@record_self_approval, [], %SideEffect{
      text: "writes the audit row task.self_approved (self-approved, four-eyes off)",
      class: :write_module_record
    })
  end

  defp entry(name, outputs, side_effect) do
    %Entry{
      name: name,
      family: :core,
      version: @version,
      inputs: [%Input{name: "node_id", type: :string, required: true, source_class: :start}],
      outputs: outputs,
      permission: nil,
      side_effects: [side_effect],
      idempotency_key: ["node_id"],
      platform_tenant_only: false
    }
  end
end
