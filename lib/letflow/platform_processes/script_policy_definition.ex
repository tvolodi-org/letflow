defmodule Letflow.PlatformProcesses.ScriptPolicyDefinition do
  @moduledoc """
  The DOCUMENT of `platform.set_script_policy` version "1" (T-3024, BP-PLATFORM-04 G2;
  `docs/design-bp-platform-04.md` sections 3, 4 and 8): set ONE platform-owned script policy of
  ONE tenant as a platform process. Seeded like `TenantLifecycleDefinition`
  (`Letflow.PlatformProcesses.Seed`, `definition:` option).

  ## The graph (version "2")

      start -> loosen_gate
      loosen_gate --[loosening change]--> request -> approve -> approval_gate
      loosen_gate --(default)--> set_policy (platform_call `tenant.set_script_policy`)
      approval_gate --[variables.approved == true]--> set_policy
      approval_gate --(default)--> end
      set_policy -> end

  ## The start variables and who may start

  `tenant_id` (the target tenant), `setting` (`kill_switch` | `solo_audited`), `value` (boolean)
  and `reason` (text). A missing value or one of the wrong type does not start an instance. The
  `setting` enum of the variable schema is not enforced at the start: the step body refuses
  another `setting`, or a bad reason, and writes nothing. The start permission is
  `TenantsManage`, the catalogue's own, so a caller of a company tenant gets the answer of an
  unknown definition. As with the two `PUT /tenants/:slug/script-policy/*` routes, only an
  interactive sign-in may do it: a start with an API token gets the same unknown-definition
  answer (`Letflow.Definitions.StartPermission`). The person the audit names is the STARTER of
  the instance, read by the body from the engine's own start event.

  ## The approval of a loosening change (G3)

  Switching the kill switch OFF, or allowing solo-audited, waits for two tasks: the starter
  confirms the request (`request`, assignee the starter) and a second platform administrator
  answers `approved` (`approve`, `distinct_from` the request). The tenant's four-eyes switch of the
  step `approve` (the approval rules of the platform tenant) lets the starter approve; the engine
  audits that as `task.self_approved`. A rejection ends the instance and changes nothing. The step
  body checks the approval again (`Letflow.PlatformProcesses.ScriptPolicyApproval`), and neither
  task is completed with an API token.

  ## The target cannot be changed by a completer

  The `request` task declares no input and `approve` declares `approved` only, so every argument of
  the call comes from the start event alone: a completion that carries `tenant_id`, `setting`,
  `value` or `reason` is refused, and a later version that lets a human task write one of them --
  a start-form task included -- is refused at activation (decision 0094 (b),
  `Letflow.Definitions.PlatformCalls`).

  The optional notification of the design record is not part of this version.

  Version "1" had the `set_policy` step alone; the seed writes "2" over it and switches it on.
  """

  alias Letflow.PlatformFunctions.TenantFamily
  alias Letflow.PlatformProcesses.ScriptPolicyApproval

  @name "platform.set_script_policy"
  @version "2"
  @start_permission "TenantsManage"
  @function "tenant.set_script_policy"
  @description "Set a tenant's script kill switch or its solo-audited allowance, with a reason."

  @spec name() :: String.t()
  def name, do: @name

  @spec version() :: String.t()
  def version, do: @version

  @spec description() :: String.t()
  def description, do: @description

  @spec start_permission() :: String.t()
  def start_permission, do: @start_permission

  @doc "The graph. Pure."
  @spec graph() :: map()
  def graph do
    request = ScriptPolicyApproval.request_node()
    approve = ScriptPolicyApproval.approval_node()
    answer = ScriptPolicyApproval.answer_key()

    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{"id" => "loosen_gate", "node_type" => "EXCLUSIVE_GATEWAY"},
        request_task(request),
        approval_task(approve, request, answer),
        %{"id" => "approval_gate", "node_type" => "EXCLUSIVE_GATEWAY"},
        set_policy_node(),
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        edge("e1", "start", "loosen_gate"),
        conditional(
          "e2",
          "loosen_gate",
          request,
          ~s[(variables.setting == "kill_switch" && variables.value == false) || ] <>
            ~s[(variables.setting == "solo_audited" && variables.value == true)]
        ),
        default_edge("e3", "loosen_gate", "set_policy"),
        edge("e4", request, approve),
        edge("e5", approve, "approval_gate"),
        conditional("e6", "approval_gate", "set_policy", "variables.#{answer} == true"),
        default_edge("e7", "approval_gate", "end"),
        edge("e8", "set_policy", "end")
      ]
    }
  end

  defp request_task(id) do
    %{
      "id" => id,
      "node_type" => "HUMAN_TASK",
      "label" => "Confirm the request",
      "attributes" => %{"role" => "PLATFORM_ADMIN", "assignee_type" => "STARTER"}
    }
  end

  defp approval_task(id, request, answer) do
    %{
      "id" => id,
      "node_type" => "HUMAN_TASK",
      "label" => "Approve the loosening change",
      "attributes" => %{
        "role" => "PLATFORM_ADMIN",
        "distinct_from" => [request],
        "completer_inputs" => [answer],
        "required_outputs" => [answer],
        "form_schema" => %{
          "type" => "object",
          "properties" => %{answer => %{"type" => "boolean", "title" => "Approve"}},
          "required" => [answer]
        }
      }
    }
  end

  defp edge(id, source, target), do: %{"id" => id, "source" => source, "target" => target}

  defp conditional(id, source, target, condition),
    do: Map.put(edge(id, source, target), "condition", condition)

  defp default_edge(id, source, target),
    do: Map.put(edge(id, source, target), "is_default", true)

  @doc """
  The typed variables: the four of the start, the approval's answer, and the two the step writes
  (a step mapping may name declared variables only).
  """
  @spec variable_schemas() :: [%{variable_key: String.t(), json_schema: map()}]
  def variable_schemas do
    [
      %{variable_key: "tenant_id", json_schema: %{"type" => "string"}},
      %{
        variable_key: "setting",
        json_schema: %{"type" => "string", "enum" => ["kill_switch", "solo_audited"]}
      },
      %{variable_key: "value", json_schema: %{"type" => "boolean"}},
      %{variable_key: "reason", json_schema: %{"type" => "string"}},
      %{variable_key: ScriptPolicyApproval.answer_key(), json_schema: %{"type" => "boolean"}},
      %{variable_key: "kill_switch_on", json_schema: %{"type" => "string"}},
      %{variable_key: "solo_audited_allowed", json_schema: %{"type" => "string"}}
    ]
  end

  @doc "The attributes of a definition of this document (no `created_by`)."
  @spec attrs() :: map()
  def attrs do
    %{
      name: @name,
      version: @version,
      description: @description,
      graph: graph(),
      start_permission: @start_permission
    }
  end

  # Every argument is a variable of the same name, read with the catalogue input's own type; the
  # step writes the two outputs the function answers.
  defp set_policy_node do
    entry = Enum.find(TenantFamily.entries(), &(&1.name == @function))

    %{
      "id" => "set_policy",
      "node_type" => "SERVICE_TASK",
      "attributes" => %{
        "platform_call" => %{
          "function" => @function,
          "args" => Map.new(entry.inputs, &{&1.name, %{"var" => &1.name}}),
          "reads" => Map.new(entry.inputs, &{&1.name, type_name(&1.type)}),
          "writes" => Map.new(entry.outputs, &{&1.name, type_name(&1.type)})
        }
      }
    }
  end

  # A uuid is a string in the instance variables.
  defp type_name(:boolean), do: "boolean"
  defp type_name(type) when type in [:string, :uuid], do: "string"
end
