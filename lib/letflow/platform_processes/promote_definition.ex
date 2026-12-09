defmodule Letflow.PlatformProcesses.PromoteDefinition do
  @moduledoc """
  The DOCUMENT of `platform.promote_definition` version "1" (T-3031, BP-PLATFORM-14 PROMOTE-3;
  `docs/design-bp-platform-14.md` sections 3 and 10): the platform operator promotes a tested
  process definition of one tenant into another tenant as a platform process. Seeded like
  `ScriptPolicyDefinition` (`Letflow.PlatformProcesses.Seed`, `definition:` option).

  ## The graph

      start -> check (platform_call `definition.promote_check`)
            -> approve (HUMAN_TASK, an approval route stage of module `platform`)
            -> promote (platform_call `definition.promote`) -> end

  A rejection on the route stage cancels the instance (`Letflow.Approval.Stage`), so the graph has
  no gateway: `promote` runs only after the stage is complete.

  ## The approval is the module route, not a hand-drawn task

  The `approve` node carries `approval_route`; WHO approves and HOW MANY come from the route row
  of the module `platform` (`Letflow.Approval.Routes`), set by the tenant administrator. The node
  names the module as a STRING (`"platform"`) and not as `true`: `true` means "the module that
  owns the definition" (`process_definitions.owner_module`), and a seeded platform definition
  carries no owner stamp, so `true` would read as "no stage" and the promotion would run with no
  approval. No separation-of-duties workaround is drawn: the starter cannot decide (defect class
  D-11, closed by the route), and `distinct_from` is not used.

  Without a route row the start is refused (`Letflow.PlatformProcesses.start_promote_definition/2`,
  `{:error, :approval_route_missing}`, a 422 for a caller): never an unapproved promotion.

  ## The start variables and who may start

  `source_tenant_id`, `target_tenant_id` and `process_key`, all from the start event alone: the
  approval task declares no input a completer could use to change them (decision 0094 (b)). The
  start permission is `PromotionsManage`, the catalogue's own; a non-holder gets the answer of an
  unknown definition. The write step re-checks the starter's authority at run time.
  """

  alias Letflow.PlatformFunctions.DefinitionFamily

  @name "platform.promote_definition"
  @version "1"
  @start_permission "PromotionsManage"
  @route_module "platform"
  @description "Promote a tested process definition into another tenant, after the approval route of the platform."

  @spec name() :: String.t()
  def name, do: @name

  @spec version() :: String.t()
  def version, do: @version

  @spec description() :: String.t()
  def description, do: @description

  @spec start_permission() :: String.t()
  def start_permission, do: @start_permission

  @doc "The module whose approval route the `approve` stage reads."
  @spec route_module() :: String.t()
  def route_module, do: @route_module

  @doc "The graph. Pure."
  @spec graph() :: map()
  def graph do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        call_node("check", "definition.promote_check", start_args()),
        approve_node(),
        call_node("promote", "definition.promote", start_args(["source_version"])),
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        edge("e1", "start", "check"),
        edge("e2", "check", "approve"),
        edge("e3", "approve", "promote"),
        edge("e4", "promote", "end")
      ]
    }
  end

  @doc "The typed variables: the three of the start and what the two steps write."
  @spec variable_schemas() :: [%{variable_key: String.t(), json_schema: map()}]
  def variable_schemas do
    for key <-
          ~w(source_tenant_id target_tenant_id process_key source_version plan_digest
             target_active_version promoted_definition_id promoted_version) do
      %{variable_key: key, json_schema: %{"type" => "string"}}
    end ++ [%{variable_key: "plan_entry_count", json_schema: %{"type" => "integer"}}]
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

  # The route stage: the role and the number come from the route row at run time. The task
  # declares no completer input (the decision is not a variable of the process). The graph check
  # (CHK-09) wants a `role` on every HUMAN_TASK: it is only the fallback, `Approval.Stage.address/2`
  # replaces the assignee with the route's role or person when the task is opened.
  defp approve_node do
    %{
      "id" => "approve",
      "node_type" => "HUMAN_TASK",
      "label" => "Approve the promotion",
      "attributes" => %{"approval_route" => @route_module, "role" => "PLATFORM_ADMIN"}
    }
  end

  defp start_args(extra \\ []) do
    for key <- ["source_tenant_id", "target_tenant_id", "process_key"] ++ extra,
        into: %{},
        do: {key, %{"var" => key}}
  end

  defp edge(id, source, target), do: %{"id" => id, "source" => source, "target" => target}

  defp call_node(id, function, args) do
    entry = Enum.find(DefinitionFamily.entries(), &(&1.name == function))

    %{
      "id" => id,
      "node_type" => "SERVICE_TASK",
      "attributes" => %{
        "platform_call" => %{
          "function" => function,
          "args" => args,
          "reads" => Map.new(entry.inputs, &{&1.name, type_name(&1.type)}),
          "writes" => Map.new(entry.outputs, &{&1.name, type_name(&1.type)})
        }
      }
    }
  end

  defp type_name(:integer), do: "integer"
  defp type_name(type) when type in [:string, :uuid], do: "string"
end
