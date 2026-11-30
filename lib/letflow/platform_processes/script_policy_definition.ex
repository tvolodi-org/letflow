defmodule Letflow.PlatformProcesses.ScriptPolicyDefinition do
  @moduledoc """
  The DOCUMENT of `platform.set_script_policy` version "1" (T-3024, BP-PLATFORM-04 G2;
  `docs/design-bp-platform-04.md` sections 3, 4 and 8): set ONE platform-owned script policy of
  ONE tenant as a platform process. Seeded like `TenantLifecycleDefinition`
  (`Letflow.PlatformProcesses.Seed`, `definition:` option).

  ## The graph

      start -> set_policy (platform_call `tenant.set_script_policy`) -> end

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

  ## The target cannot be changed by a completer

  The graph has no HUMAN_TASK, no SUB_PROCESS and no script, so every argument of the call comes
  from the start event alone, and a later version that lets a human task write one of them --
  a start-form task included -- is refused at activation (decision 0094 (b),
  `Letflow.Definitions.PlatformCalls`).

  The second-holder approval for a loosening change (and the optional notification) is not part of
  this version: it is gap G3 of the design record.
  """

  alias Letflow.PlatformFunctions.TenantFamily

  @name "platform.set_script_policy"
  @version "1"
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
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        set_policy_node(),
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "set_policy"},
        %{"id" => "e2", "source" => "set_policy", "target" => "end"}
      ]
    }
  end

  @doc """
  The typed variables: the four of the start, and the two the step writes (a step mapping may
  name declared variables only).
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
