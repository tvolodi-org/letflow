defmodule Letflow.Definitions.SubProcessRoutes do
  @moduledoc """
  The DEFINITION-time rule of a SUB_PROCESS node's ROUTE attributes (T-3463): a child
  carries none.

      attributes["endpoint"]   :: "https://..."   # the route of a SERVICE_TASK
      attributes["service_id"] :: "svc.example"
      attributes["script_key"] :: "a_script"

  A `:SUB_PROCESS` node is reached by its `definition_name` and has NO dispatch of its own:
  the engine starts the child by name and reads only its `interface`
  (`Letflow.Engine.SubProcess`). The three attributes above are the routes of a
  `:SERVICE_TASK` -- an inline HTTP call, a catalogue service, a tenant script -- and a
  child that wears one routes NOTHING: the attribute is inert.

  So the rule is DEFENCE IN DEPTH, not the fix of a defect. The independent read of the
  product (the team repository's `docs/subprocess-endpoint-read.md`, T-3461) found no
  dispatcher that acts on those attributes of a SUB_PROCESS node; the rule refuses a shape
  that would otherwise stay inert, so that a later change which DOES read them cannot be
  built on a graph that carries them.

  It is the twin of the node-type fences of `Letflow.Definitions.NotifyCalls`,
  `Letflow.Definitions.PlatformCalls` and `Letflow.Definitions.ModuleCalls`: each of those
  refuses its own attribute on a node of the wrong type, and this one refuses the ROUTE
  attributes on a node of the wrong type. The G2-A rule itself (a child whose interface
  declares no outputs is not a foreign source) is NOT touched by it.

  ## The refusals

  ONE fixed code, at node index 0: `:sub_process_route_not_supported`.

  ## Where the rule is asked

    * the SAVE path: the graph check beside CHK-18 in `Letflow.Definitions.Graph`
      (`check_sub_process_routes/1`), so a draft that carries the attribute never reaches
      the table;
    * the four switch-on doors: `Letflow.Definitions.check_sub_process_routes/2` (activate,
      reactivate, version rollback, promotion apply), so a version stored before the rule
      existed is refused when it is switched on again.

  A definition that is ALREADY ACTIVE keeps running: the fence is at activation, not at
  dispatch (nothing at dispatch reads these attributes of a child).

  ## Purity

  Depends on Elixir/Erlang stdlib only -- no `Letflow.Repo`, no `Ecto.Changeset`, no
  `Logger.*`, no clock read, no HTTP/file/process-mailbox call anywhere, matching
  `Letflow.Definitions.Graph`'s own zero-I/O contract.
  """

  alias Letflow.Definitions.Graph

  # The routes of a SERVICE_TASK. A SUB_PROCESS node reaches its child by name, so it has
  # no route of its own.
  @route_attributes ["endpoint", "service_id", "script_key"]

  @typedoc "One violation inside a node: a stable code."
  @type violation :: %{index: non_neg_integer(), code: atom()}

  @doc """
  The violations of one node: a SUB_PROCESS node that carries a route attribute is
  refused with ONE code; a node of any other type, and a SUB_PROCESS node that carries
  none, are not this rule's business.

  An attribute counts as carried when the key is present with a value that is not `nil` --
  the same reading as the sibling fences use for a route they conflict with
  (`Letflow.Definitions.PlatformCalls`).
  """
  @spec violations(Graph.Node.t()) :: [violation()]
  def violations(%Graph.Node{node_type: :SUB_PROCESS, attributes: attributes})
      when is_map(attributes) do
    if Enum.any?(@route_attributes, &(Map.get(attributes, &1) != nil)) do
      [%{index: 0, code: :sub_process_route_not_supported}]
    else
      []
    end
  end

  def violations(%Graph.Node{node_type: :SUB_PROCESS}), do: []

  def violations(_node), do: []
end
