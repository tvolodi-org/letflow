defmodule Letflow.Engine.WriteTargets do
  @moduledoc """
  T-2430 (audit T-2429): a `module_writes` target must come from engine-owned data, never from a
  variable the completer of a human task can overwrite.

  `POST /tasks/:id/complete` hands the whole request body to the engine as the task's output, and
  a `module_writes` argument `%{"var" => name}` is read from the MERGED variables, so a completer
  who sends `name` in the body decides what the handler writes (another document, another posting,
  another entry to reverse; the four-eyes pair of one instance is then bypassed with the values of
  another). This module is the one place that names those keys.

  ## Rule

  `refused_keys/3`: of the keys of a task completion's output, every key a `module_call` step
  declares it WRITES (T-3451: engine-owned, with no exception), and every key that ANY node of the
  instance's PINNED graph reads as a `module_writes` `var` argument is refused, and so is every
  key a `platform_call` step (T-2588) or a NOTIFICATION step (T-2592) reads: the recipient's
  variable and the variables of a notification's values are decided by the person who started
  the process, never by the person who completes a task in it. The exception is a key the
  node being completed declares as a person's input: a name in its `completer_inputs` attribute (a
  list of strings) or a property of its own `form_schema` (the form the person fills at that node;
  the maintenance `work_done` text). A pack states that explicitly per node; the scan test
  `write_target_sources_scan_test.exs` lists every such pair. The engine answers a refusal as a
  retryable 422 `output_refused` and writes nothing, like the `_sys` refusal. Every other write
  input is supplied at instance start (`Engine.create/2` from module code).

  ## Start rule (T-2444, T-2443 review of T-2430)

  The same hole is open at instance START: `POST /instances` takes `initial_variables` from the
  caller, and the first node of a module definition reads the write targets from them. A definition
  any node of which carries `module_writes`, `module_task` (T-4436) or a `module_call` (T-3192), its own or a SUB_PROCESS
  child's (T-3101, T-3046), is therefore started only by module code
  (`Engine.create/2` with `module_start: true`, variables built server-side from issued documents).
  `module_only?/2` is the one test of that. A caller that is not module code (the public route, a
  scheduled job, a SUB_PROCESS node of a tenant parent) is answered as for an unknown definition
  (INV-5): this refuses every write-target key at once, so no per-key list is needed on the start side.
  No shipped pack declares a start-node input over a write key, so no exception exists.

  Pure and total (INV-8): a malformed attribute is read as "none declared" on the declaring side
  (so more is refused, never less) and as "reads nothing" on the reading side.
  """

  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.Graph.Node
  alias Letflow.Definitions.ModuleCalls
  alias Letflow.Definitions.NotifyCalls
  alias Letflow.Definitions.PlatformCalls
  alias Letflow.Engine.RequiredOutputs
  alias Letflow.Engine.SubProcess

  @doc """
  The variable names any node of `graph` reads through a `module_writes` `var` argument,
  plus the ones a `platform_call` step reads (T-2588, pilot gap G2): a catalogue call reads
  its arguments from the start variables or from an earlier platform step's output, never
  from a person, so its keys are refused in a completion body exactly like a module
  handler's write targets.

  The keys a NOTIFICATION step reads (T-2592, pilot gap G4) are refused there too: the
  recipient's variable and the variables of the values are decided by the person who
  started the process, never by the person who completes a task in it (the address of a
  message and its text are the definition's business, not the completer's).
  """
  @spec write_read_keys(Graph.t() | term()) :: MapSet.t(String.t())
  def write_read_keys(%Graph{nodes: nodes}) when is_list(nodes) do
    write_read_keys_of_nodes(nodes)
  end

  def write_read_keys(_other), do: MapSet.new()

  @doc """
  The same set as `write_read_keys/1`, but for a list of nodes only.

  D-204 P7 (the foreign-source rule of the design record 9.2(b)): the rule is about the steps
  that run AFTER a SUB_PROCESS node, so the caller reads the keys of those nodes alone -- a
  whole-graph set would also carry the keys of the steps BEFORE the node, which the child's
  output can never reach.
  """
  @spec write_read_keys_of_nodes([Graph.Node.t()]) :: MapSet.t(String.t())
  def write_read_keys_of_nodes(nodes) when is_list(nodes) do
    nodes
    |> Enum.flat_map(&node_read_keys/1)
    |> Kernel.++(PlatformCalls.read_keys(nodes))
    |> Kernel.++(ModuleCalls.read_keys(nodes))
    |> Kernel.++(NotifyCalls.read_keys(nodes))
    |> MapSet.new()
  end

  @doc """
  `write_read_keys/1` of the graph plus those of every SUB_PROCESS child it starts, transitively
  (T-3101, pilot gap G-SUB-2): a child inherits the parent's variables, so a key a child's
  `module_writes` reads is a write target of the whole instance tree. Children are resolved in the
  tenant schema `prefix` (the active version of each named child); an unresolved child reads nothing.
  """
  @spec write_read_keys(Graph.t() | term(), String.t() | nil) :: MapSet.t(String.t())
  def write_read_keys(graph, prefix) do
    graph
    |> SubProcess.child_definitions_of_graph(prefix)
    |> Enum.reduce(write_read_keys(graph), fn definition, acc ->
      case Letflow.Engine.build_graph(definition.graph) do
        {:ok, child_graph} -> MapSet.union(acc, write_read_keys(child_graph))
        _not_a_graph -> acc
      end
    end)
  end

  @doc """
  True when any node of `graph` carries a non-empty `module_writes` list: a definition only its
  module may start (T-2444). A graph that is not a `%Graph{}` is `false` (the caller's own graph
  check refuses it).
  """
  @spec module_writes?(Graph.t() | term()) :: boolean()
  def module_writes?(%Graph{nodes: nodes}) when is_list(nodes) do
    Enum.any?(nodes, fn
      %Node{attributes: %{"module_writes" => [_ | _]}} -> true
      _other -> false
    end)
  end

  def module_writes?(_other), do: false

  @doc """
  True when any node of `graph` carries `"module_task": true` (T-4436): a step only its module
  completes, because the module's own routes hold the rules of the step. Such a definition is
  module-only too, and the generic task routes refuse its tasks (`Letflow.Tasks.generic_access/2`).
  """
  @spec module_task?(Graph.t() | term()) :: boolean()
  def module_task?(%Graph{nodes: nodes}) when is_list(nodes),
    do: Enum.any?(nodes, &match?(%Node{attributes: %{"module_task" => true}}, &1))

  def module_task?(_other), do: false

  @doc """
  True when `graph`, or any SUB_PROCESS child it starts (transitively), writes module data from
  the instance variables: a non-empty `module_writes` list (`module_writes?/1`, T-3101, pilot gap
  G-SUB-1) or a `module_call` step (T-3046, D-204 P3). Such a definition is module-only: a parent
  with neither of its own passes its start variables to the child that has one.
  """
  @spec module_only?(Graph.t() | term(), String.t() | nil) :: boolean()
  def module_only?(graph, prefix) do
    own_module_write?(graph) or
      graph
      |> SubProcess.child_definitions_of_graph(prefix)
      |> Enum.any?(fn definition ->
        case Letflow.Engine.build_graph(definition.graph) do
          {:ok, child_graph} -> own_module_write?(child_graph)
          _not_a_graph -> false
        end
      end)
  end

  defp own_module_write?(graph),
    do: module_writes?(graph) or module_task?(graph) or ModuleCalls.declares_call?(graph)

  @doc """
  The names the node declares as a person's input: its `completer_inputs` list and the properties
  of its `form_schema` (`[]` when absent or malformed).
  """
  @spec completer_inputs(Node.t() | term()) :: [String.t()]
  def completer_inputs(%Node{attributes: attributes}) when is_map(attributes) do
    listed =
      case Map.get(attributes, "completer_inputs") do
        list when is_list(list) -> Enum.filter(list, &(is_binary(&1) and &1 != ""))
        _other -> []
      end

    form =
      case Map.get(attributes, "form_schema") do
        %{"properties" => props} when is_map(props) -> Map.keys(props)
        _other -> []
      end

    Enum.uniq(listed ++ form)
  end

  def completer_inputs(_node), do: []

  @doc """
  The keys of `output_variables` that `node_id`'s completion may not set, sorted. With a tenant
  `prefix` the refused set includes the write-read keys of the SUB_PROCESS children (T-3101).
  """
  @spec refused_keys(Graph.t() | term(), String.t() | nil, map(), String.t() | nil) :: [
          String.t()
        ]
  def refused_keys(graph, node_id, output_variables, prefix \\ nil)

  def refused_keys(%Graph{nodes: nodes} = graph, node_id, output_variables, prefix)
      when is_list(nodes) and is_map(output_variables) do
    # T-3451: what a `module_call` step writes is engine-owned, so no completion may set it
    # either (activation refuses a graph whose `completer_inputs` names such a key).
    outputs = MapSet.new(ModuleCalls.output_keys(nodes))
    read = graph |> write_read_keys(prefix) |> MapSet.union(outputs)

    if MapSet.size(read) == 0 do
      []
    else
      allowed = nodes |> Enum.find(&(&1.id == node_id)) |> completer_inputs()

      output_variables
      |> Map.keys()
      |> Enum.filter(&is_binary/1)
      |> Enum.filter(
        &(MapSet.member?(read, &1) and (&1 not in allowed or MapSet.member?(outputs, &1)))
      )
      |> Enum.sort()
    end
  end

  def refused_keys(_graph, _node_id, _output_variables, _prefix), do: []

  @doc """
  T-5445 (audit T-5436 finding 10): the keys of a completion this step may not set, sorted:
  a change of a variable the instance already holds that the step was never declared to
  decide, and a planted name another step decides or reads.

  A step may always set a name it declares (`completer_inputs`, a property of its
  `form_schema` or of the task's own form, a `required_outputs` name, `decision` on an
  `approval_route` step) and a name whose current value is the one this same step wrote
  itself the last time (a rework loop). Otherwise a name another node declares is refused, and:

    * a NEW name the definition (or a SUB_PROCESS child of it) mentions is refused unless this
      step's own `entity_writes` or `module_writes` read it, or a condition reads it DIRECTLY
      after this step (no other HUMAN_TASK in between): an earlier completer cannot plant the
      value a later gateway or write reads;
    * an EXISTING name nothing in the definition mentions (and no script, plugin or service
      can read) is a free value and may be changed, except that in a SUB_PROCESS child only
      a value an earlier completion of the child wrote is free (never an inherited one);
    * an EXISTING name something reads may be changed only when an earlier completion wrote it
      (never a start, system or service variable) and this step and every step that wrote it
      decide it directly (each decides its own gateway).

  A refusal does not depend on the submitted value, so the answer does not tell a guess from a
  miss. A `module_task` step is completed by module code only and is not judged here.

  Options: `:form_schema` (the task's own form), `:completions` (`{node_id, output_variables}`
  of the instance's completed tasks, oldest first), `:child_graphs` (the SUB_PROCESS children),
  `:child_instance?` (the completing instance is a SUB_PROCESS child).
  """
  @spec overwritten_keys(Graph.t() | term(), String.t(), map(), map(), keyword()) :: [String.t()]
  def overwritten_keys(%Graph{nodes: nodes} = graph, node_id, current, submitted, opts)
      when is_list(nodes) and is_map(current) and is_map(submitted) do
    case Enum.find(nodes, &(&1.id == node_id)) do
      %Node{attributes: %{"module_task" => true}} ->
        []

      node ->
        declared = declared_outputs(node, Keyword.get(opts, :form_schema))

        facts = %{
          graph: graph,
          graphs: [graph | Keyword.get(opts, :child_graphs, [])],
          node_id: node_id,
          current: current,
          completions: Keyword.get(opts, :completions, []),
          child_instance?: Keyword.get(opts, :child_instance?, false),
          declared_elsewhere:
            nodes
            |> Enum.reject(&(&1.id == node_id))
            |> Enum.flat_map(&declared_outputs(&1, nil))
            |> MapSet.new()
        }

        submitted
        |> Map.keys()
        |> Enum.filter(&(&1 not in declared and refused_free_key?(&1, facts)))
        |> Enum.sort()
    end
  end

  def overwritten_keys(_graph, _node_id, _current, _submitted, _opts), do: []

  # A name the completing step does not declare.
  defp refused_free_key?(key, %{current: current, node_id: node_id} = facts) do
    own_previous =
      facts.completions
      |> Enum.filter(fn {id, output} -> id == node_id and Map.has_key?(output, key) end)
      |> List.last()

    cond do
      match?({_id, _output}, own_previous) and Map.has_key?(current, key) and
          elem(own_previous, 1)[key] === current[key] ->
        false

      MapSet.member?(facts.declared_elsewhere, key) ->
        true

      not Map.has_key?(current, key) ->
        mentioned?(facts.graphs, key) and not decides?(facts.graph, node_id, key) and
          not own_write_input?(facts.graph, node_id, key)

      true ->
        writers = for {id, output} <- facts.completions, Map.has_key?(output, key), do: id

        cond do
          # nothing reads it: free to change, except that a SUB_PROCESS child may not change
          # what it inherited (the parent's conditions are not in the child's graphs)
          not (mentioned?(facts.graphs, key) or opaque_reader?(facts.graphs)) ->
            writers == [] and facts.child_instance?

          writers == [] ->
            true

          true ->
            not Enum.all?([node_id | writers], &decides?(facts.graph, &1, key))
        end
    end
  end

  # True when a condition between `node_id` and the next HUMAN_TASKs reads `key`.
  defp decides?(%Graph{nodes: nodes, edges: edges}, node_id, key) do
    stops = for %Node{id: id, node_type: :HUMAN_TASK} <- nodes, into: MapSet.new(), do: id
    pattern = word(key)

    decides?(edges, [node_id], MapSet.new([node_id]), stops, pattern)
  end

  defp decides?(_edges, [], _seen, _stops, _pattern), do: false

  defp decides?(edges, [id | rest], seen, stops, pattern) do
    out = Enum.filter(edges, &(&1.source == id))

    Enum.any?(out, &(is_binary(&1.condition) and Regex.match?(pattern, &1.condition))) or
      (
        next =
          for %{target: t} <- out,
              not MapSet.member?(seen, t),
              not MapSet.member?(stops, t),
              uniq: true,
              do: t

        decides?(edges, next ++ rest, Enum.into(next, seen), stops, pattern)
      )
  end

  # True when the completing step's own writes read `key`: the value is that step's input.
  defp own_write_input?(%Graph{nodes: nodes}, node_id, key) do
    case Enum.find(nodes, &(&1.id == node_id)) do
      %Node{attributes: attributes} when is_map(attributes) ->
        mentions?(Map.take(attributes, ["entity_writes", "module_writes"]), word(key))

      _other ->
        false
    end
  end

  # Attributes that are prose or declarations, never a read of a variable. Under one of these
  # names a map is not prose (an entity write's field `label` reads a variable).
  @not_reads ~w(role label title description completer_inputs required_outputs)

  # An over-approximation on purpose: any condition or attribute string that carries `key` as
  # a whole word counts as a read, so a new kind of reader is covered without a list of kinds.
  defp mentioned?(graphs, key) do
    pattern = word(key)

    Enum.any?(graphs, fn %Graph{nodes: nodes, edges: edges} ->
      Enum.any?(edges, &(is_binary(&1.condition) and Regex.match?(pattern, &1.condition))) or
        Enum.any?(nodes, &mentions?(&1.attributes, pattern))
    end)
  end

  defp mentions?(value, pattern) when is_binary(value), do: Regex.match?(pattern, value)
  defp mentions?(list, pattern) when is_list(list), do: Enum.any?(list, &mentions?(&1, pattern))

  defp mentions?(map, pattern) when is_map(map) do
    Enum.any?(map, fn {name, value} ->
      (is_map(value) or name not in @not_reads) and
        (mentions?(value, pattern) or (name == "interface" and mentions_key?(value, pattern)))
    end)
  end

  defp mentions?(_other, _pattern), do: false

  # A SUB_PROCESS `interface` names variables by map key too.
  defp mentions_key?(map, pattern) when is_map(map),
    do: Enum.any?(map, fn {k, v} -> mentions?(k, pattern) or mentions_key?(v, pattern) end)

  defp mentions_key?(list, pattern) when is_list(list),
    do: Enum.any?(list, &mentions_key?(&1, pattern))

  defp mentions_key?(value, pattern), do: mentions?(value, pattern)

  # A step whose reads the graph does not show (a script, a plugin, a catalogued service).
  defp opaque_reader?(graphs) do
    Enum.any?(graphs, fn %Graph{nodes: nodes} ->
      Enum.any?(nodes, fn node ->
        Enum.any?(
          ~w(script_key validation_script_key plugin_handler service_id),
          &Map.has_key?(node.attributes || %{}, &1)
        )
      end)
    end)
  end

  defp word(key),
    do: Regex.compile!("(?<![A-Za-z0-9_])" <> Regex.escape(to_string(key)) <> "(?![A-Za-z0-9_])")

  defp declared_outputs(node, task_form_schema) do
    approval =
      case node do
        %Node{attributes: %{"approval_route" => route}} when not is_nil(route) -> ["decision"]
        _other -> []
      end

    form =
      case task_form_schema do
        %{"properties" => props} when is_map(props) -> Map.keys(props)
        _other -> []
      end

    completer_inputs(node) ++ RequiredOutputs.required_outputs(node) ++ approval ++ form
  end

  defp node_read_keys(%Node{attributes: %{"module_writes" => writes}}) when is_list(writes) do
    for %{"args" => args} <- writes,
        is_map(args),
        %{"var" => var} <- Map.values(args),
        is_binary(var),
        do: var
  end

  defp node_read_keys(_node), do: []
end
