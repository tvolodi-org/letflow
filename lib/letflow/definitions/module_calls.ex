defmodule Letflow.Definitions.ModuleCalls do
  @moduledoc """
  The DEFINITION-time rules of a SERVICE_TASK node's `module_call` (T-3045, D-204 task P2a of
  `docs/design-module-process-conversion.md` section 6.1): a step bound to a MODULE FAMILY entry
  of the compiled catalogue (`Letflow.PlatformFunctions.ModuleFamily`).

      attributes["module_call"] :: %{
        "function" => "<module id>.<handler>",
        "args"     => %{"<input>" => %{"var" => name} | %{"const" => json}},
        "reads"    => ..., "writes" => ...          # the typed mapping, as for a platform call
      }

  It is the twin of `Letflow.Definitions.PlatformCalls`, with three differences:

    * the entry is a MODULE entry (`Entry.module_family?/1`) or a CORE one (`Entry.core?/1`, the
      approval calls, T-3048); a platform entry named here is the same
      `:module_call_function_unknown` as an unknown name, so the step kind cannot be used to
      reach the platform family;
    * the tenant rule is the module's (`Letflow.PlatformFunctions.ModuleTenantRule`: installed in
      THIS tenant, manifest hash accepted), not "platform tenant only"; any tenant may carry the
      step, and the module rule decides whether it may be switched on;
    * the authority is the activator's: the signed `activated_by` document records the entry's
      permission (`required_permissions/1`, `function_names/1`), exactly as for a platform call.
      The run time reads that signed document and no owner stamp or body hash
      (`Letflow.Engine.ModuleStep`; decision 0094, amendment for module families).

  ## The refusals (activation)

  One fixed, closed list of codes, all at node index 0: `:module_call_malformed`,
  `:module_call_unknown_key`, `:module_call_node_type_not_supported`,
  `:conflicting_module_call_routes`, `:module_call_function_unknown`,
  `:module_call_activator_required`, `:module_call_permission_required`,
  `:module_call_module_not_installed`, `:module_call_module_hash_mismatch`,
  `:module_call_module_upgrade_required`, `:module_call_foreign_source_refused`,
  `:module_call_input_source_refused`, `:module_call_arg_unknown`, `:module_call_arg_missing`,
  `:module_call_arg_source_invalid`, `:module_call_arg_sys_reference`,
  `:module_call_writes_unsupported`, `:module_call_entry_not_supported` and
  `:module_call_approval_path_missing`.

  ## The foreign source, and the child that merges nothing (T-3449)

  A write-like entry sits beside no foreign source (`:module_call_foreign_source_refused`): a
  node that merges its own output into the instance variables could overwrite a value the call
  reads. A SUB_PROCESS node is NOT one when its `interface` is well formed and declares
  `"outputs": []` explicitly: such a child merges nothing back
  (`Letflow.Engine.SubProcess.build_parent_merge_variables/2`). With no interface the child
  merges EVERYTHING, so that node stays refused, and so does an interface that is malformed,
  omits `outputs` or declares any output. The interface is an attribute of the PARENT's node, so
  activation and the run-time guard read it from the graph alone. The platform-call fence is not
  narrowed (decision 0094, amendment of 2026-11-30).

  ## The approval-path fence (T-3048, D-204 task P4, design 2.3)

  A tenant copy of a process must not drop the approval before a posting
  (`approval_path_violations/1`). Every `module_call` step whose entry posts a ledger
  (`:ledger_post`) is refused when some path from the START reaches it that passes neither

    * a HUMAN_TASK whose `required_permission` is the entry's permission, nor
    * the four-eyes gateway: an edge from an `approval.four_eyes_required` step that names such a
      task (`node_id` const) into an EXCLUSIVE_GATEWAY.

  The fence reads the shape of the graph only. What really happened is checked again when the
  posting runs (`Letflow.Engine.ApprovalStep.evidence/4`), so a gateway whose branches skip both
  the task and `approval.record_self_approval` posts nothing.

  ## The core calls (T-3048)

  A core entry has no permission of its own and no module to install. Its `node_id` must be a
  `const`, and its `writes` must declare exactly the entry's outputs with their types
  (`%{"four_eyes" => "boolean"}`), under no name a human task of the graph may write (T-3451),
  else `:module_call_arg_source_invalid` / `:module_call_writes_unsupported`: the engine
  returns those values itself.

  ## What the run time can do (T-3192, P2b)

  The step runs in the transaction that ENTERS its node (section 3.2;
  `Letflow.Engine.ModuleStep`). Two limits of that are refused at activation, so no version can be
  switched on that the engine could not run as written:

    * `:module_call_writes_unsupported` -- `writes` may name only outputs of the entry, each
      with its type (T-3451; `Letflow.Engine.ModuleOutputs`), none a reserved key or a name a
      human task of the graph may write, and a posting entry declares none;
    * `:module_call_entry_not_supported` -- the step must be entered by the START or by a human
      task completion, directly or through gateways and other `module_call` steps. A step behind a
      timer, an asynchronous service or script step, a sub-process or an escalating human task
      has no such command to run in (`entry_path_violations/1`).

  The person-source rule has a second half (T-3353): a write-like entry reads no variable a
  READ-ONLY step of the graph carries a person's value into. The taint is asked of the whole
  graph, so a read-only step of either step kind may carry the value.
  """

  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.PlatformCalls
  alias Letflow.Definitions.SubProcessInterface
  alias Letflow.Engine.ModuleOutputs
  alias Letflow.Engine.VariableMerge
  alias Letflow.Engine.WriteTargets
  alias Letflow.PlatformFunctions.ApprovalFamily
  alias Letflow.PlatformFunctions.Catalog
  alias Letflow.PlatformFunctions.Entry
  alias Letflow.PlatformFunctions.ModuleTenantRule

  @attribute "module_call"
  @call_keys ["function", "args", "reads", "writes"]
  @node_types [:SERVICE_TASK]
  @conflicting_attributes [
    "endpoint",
    "service_id",
    "script_key",
    "platform_call",
    "notify",
    "entity_writes",
    "module_writes"
  ]

  @typedoc "One violation inside a node: a stable code."
  @type violation :: %{index: non_neg_integer(), code: atom()}

  @doc """
  The nodes of `nodes` that declare a `module_call`, as `{node, raw_call}`, in graph order. A
  node whose attribute is present but malformed is declared (and refused), never skipped.
  """
  @spec declared_nodes([Graph.Node.t()]) :: [{Graph.Node.t(), term()}]
  def declared_nodes(nodes) when is_list(nodes) do
    for %Graph.Node{attributes: attributes} = node <- nodes,
        is_map(attributes),
        Map.get(attributes, @attribute) != nil,
        do: {node, Map.get(attributes, @attribute)}
  end

  @doc "True when the graph declares at least one `module_call` step."
  @spec declares_call?(Graph.t() | [Graph.Node.t()] | term()) :: boolean()
  def declares_call?(%Graph{nodes: nodes}) when is_list(nodes), do: declared_nodes(nodes) != []
  def declares_call?(nodes) when is_list(nodes), do: declared_nodes(nodes) != []
  def declares_call?(_other), do: false

  @doc """
  The MODULE or CORE entry a call names, or `{:error, :not_found}`. A platform entry is not
  found here.
  """
  @spec entry(map() | term()) :: {:ok, Entry.t()} | {:error, :not_found}
  def entry(call) when is_map(call) do
    with name when is_binary(name) <- function_name(call),
         {:ok, entry} <- Catalog.fetch(name),
         true <- Entry.module_family?(entry) or Entry.core?(entry) do
      {:ok, entry}
    else
      _no_module_entry -> {:error, :not_found}
    end
  end

  def entry(_call), do: {:error, :not_found}

  @doc """
  The permission atoms the declared steps require (the entries' permissions), sorted, one per
  distinct permission: what the activator must hold and what the signed document records. A core
  entry adds none.
  """
  @spec required_permissions([Graph.Node.t()]) :: [atom()]
  def required_permissions(nodes) when is_list(nodes) do
    nodes
    |> declared_nodes()
    |> Enum.flat_map(fn {_node, call} ->
      case entry(call) do
        {:ok, %Entry{permission: nil}} -> []
        {:ok, entry} -> [entry.permission]
        {:error, :not_found} -> []
      end
    end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  @doc "The sorted, de-duplicated names of the module functions the declared steps call."
  @spec function_names([{Graph.Node.t(), term()}]) :: [String.t()]
  def function_names(declared) do
    declared
    |> Enum.flat_map(fn {_node, call} ->
      case entry(call) do
        {:ok, entry} -> [entry.name]
        {:error, :not_found} -> []
      end
    end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  @doc """
  The variable names the declared steps READ that no person may write: the `var` arguments of the
  inputs whose source class is not `:person`. The engine refuses these keys in a task completion
  body (the T-2430 rule, carried over by source class; `WriteTargets.write_read_keys/1`).
  """
  @spec read_keys([Graph.Node.t()]) :: [String.t()]
  def read_keys(nodes) when is_list(nodes) do
    nodes
    |> declared_nodes()
    |> Enum.flat_map(fn {_node, call} -> trusted_vars(call) end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  @doc """
  The `{node_id, code}` of every `module_call` step of `graph` that could be entered by something
  other than a start or a human task completion (see the moduledoc). Walks the edges backwards
  from each step through gateways and other `module_call` steps; every origin it reaches must be
  the START or a HUMAN_TASK without an escalation timer.
  """
  @spec entry_path_violations(Graph.t()) :: [%{node_id: String.t(), index: 0, code: atom()}]
  def entry_path_violations(%Graph{nodes: nodes, edges: edges}) do
    by_id = Map.new(nodes, &{&1.id, &1})
    incoming = Enum.group_by(edges, & &1.target, & &1.source)

    for {node, _call} <- declared_nodes(nodes),
        not supported_entry?([node.id], MapSet.new(), by_id, incoming),
        do: %{node_id: node.id, index: 0, code: :module_call_entry_not_supported}
  end

  defp supported_entry?([], _seen, _by_id, _incoming), do: true

  defp supported_entry?([id | rest], seen, by_id, incoming) do
    incoming
    |> Map.get(id, [])
    |> Enum.reduce_while({rest, seen}, fn source, {queue, seen} ->
      cond do
        MapSet.member?(seen, source) ->
          {:cont, {queue, seen}}

        true ->
          case origin_kind(Map.get(by_id, source)) do
            :origin -> {:cont, {queue, MapSet.put(seen, source)}}
            :pass -> {:cont, {[source | queue], MapSet.put(seen, source)}}
            :refused -> {:halt, :refused}
          end
      end
    end)
    |> case do
      :refused -> false
      {queue, seen} -> supported_entry?(queue, seen, by_id, incoming)
    end
  end

  defp origin_kind(%Graph.Node{node_type: :START}), do: :origin

  defp origin_kind(%Graph.Node{node_type: :HUMAN_TASK, attributes: attributes}) do
    if is_map(attributes) and Map.get(attributes, "escalation_timer_duration") != nil,
      do: :refused,
      else: :origin
  end

  defp origin_kind(%Graph.Node{node_type: type})
       when type in [:EXCLUSIVE_GATEWAY, :PARALLEL_GATEWAY],
       do: :pass

  defp origin_kind(%Graph.Node{node_type: :SERVICE_TASK} = node),
    do: if(pure_module_call?(node), do: :pass, else: :refused)

  defp origin_kind(_other), do: :refused

  @doc """
  The `{node_id, :module_call_approval_path_missing}` of every posting `module_call` step of
  `graph` that a path from the START reaches without an approval (see the moduledoc).
  """
  @spec approval_path_violations(Graph.t()) :: [%{node_id: String.t(), index: 0, code: atom()}]
  def approval_path_violations(%Graph{nodes: nodes, edges: edges} = graph) do
    starts = for %Graph.Node{node_type: :START, id: id} <- nodes, do: id
    outgoing = Enum.group_by(edges, & &1.source, & &1.target)

    for {node, call} <- declared_nodes(nodes),
        {:ok, entry} <- [entry(call)],
        posting?(entry),
        approvals = approval_node_ids(graph, entry.permission),
        node.id in unapproved_reach(starts, outgoing, approvals, gateway_edges(graph, approvals)),
        do: %{node_id: node.id, index: 0, code: :module_call_approval_path_missing}
  end

  @doc "True when the entry posts a ledger: the call that needs an approval before it."
  @spec posting?(Entry.t()) :: boolean()
  def posting?(%Entry{side_effects: side_effects}),
    do: Enum.any?(side_effects, &(&1.class == :ledger_post))

  @doc """
  The ids of the HUMAN_TASK nodes of `graph` whose `required_permission` is `permission`: the
  approval steps of a posting that needs it.
  """
  @spec approval_node_ids(Graph.t(), atom()) :: MapSet.t(String.t())
  def approval_node_ids(%Graph{nodes: nodes}, permission) when is_atom(permission) do
    wanted = Atom.to_string(permission)

    for %Graph.Node{node_type: :HUMAN_TASK, id: id, attributes: %{} = attributes} <- nodes,
        Map.get(attributes, "required_permission") == wanted,
        into: MapSet.new(),
        do: id
  end

  @doc """
  The `{node, target node id}` of every `approval.four_eyes_required` step of `graph`: the step
  and the approval node its `node_id` const names.
  """
  @spec four_eyes_steps(Graph.t()) :: [{Graph.Node.t(), String.t()}]
  def four_eyes_steps(%Graph{nodes: nodes}) do
    name = ApprovalFamily.four_eyes_required_name()

    for {node, %{"function" => ^name, "args" => %{"node_id" => %{"const" => target}}}} <-
          declared_nodes(nodes),
        is_binary(target),
        do: {node, target}
  end

  # The four-eyes gateway: the edges from a four-eyes step that asks about one of `approvals`
  # into an EXCLUSIVE_GATEWAY.
  defp gateway_edges(%Graph{nodes: nodes, edges: edges} = graph, approvals) do
    gateways =
      for %Graph.Node{node_type: :EXCLUSIVE_GATEWAY, id: id} <- nodes, into: MapSet.new(), do: id

    steps =
      for {node, target} <- four_eyes_steps(graph),
          MapSet.member?(approvals, target),
          into: MapSet.new(),
          do: node.id

    for %{source: source, target: target} <- edges,
        MapSet.member?(steps, source),
        MapSet.member?(gateways, target),
        into: MapSet.new(),
        do: {source, target}
  end

  # The node ids reachable from the START without passing an approval: no walk goes on past an
  # approval task, and none crosses a four-eyes gateway edge.
  defp unapproved_reach(starts, outgoing, approvals, gateway_edges),
    do: walk(starts, MapSet.new(starts), outgoing, approvals, gateway_edges)

  defp walk([], seen, _outgoing, _approvals, _gateway_edges), do: seen

  defp walk([id | queue], seen, outgoing, approvals, gateway_edges) do
    next =
      if MapSet.member?(approvals, id) do
        []
      else
        for target <- Map.get(outgoing, id, []),
            not MapSet.member?(gateway_edges, {id, target}),
            not MapSet.member?(seen, target),
            uniq: true,
            do: target
      end

    walk(next ++ queue, Enum.into(next, seen), outgoing, approvals, gateway_edges)
  end

  @doc """
  The ids of the `module_call` steps among `declared` (`declared_nodes/1`) whose entry posts a
  ledger: the entry's side-effect class carries the consent REQ-688 asks of a service posting
  (design 3.2), and the activator signs it (`ledger_consent_nodes` of `activated_by`).
  """
  @spec ledger_consent_nodes([{Graph.Node.t(), term()}]) :: [String.t()]
  def ledger_consent_nodes(declared) do
    ids =
      for {%Graph.Node{node_type: :SERVICE_TASK, id: id}, call} <- declared,
          {:ok, entry} <- [entry(call)],
          Enum.any?(entry.side_effects, &(&1.class == :ledger_post)),
          do: id

    ids |> Enum.uniq() |> Enum.sort()
  end

  @doc """
  The source rules of one `module_call` step alone (who may write what the call reads): the run
  time checks them again on the PINNED graph, as activation did on the row.
  """
  @spec source_violations(Graph.Node.t(), [Graph.Node.t()]) :: [violation()]
  def source_violations(%Graph.Node{attributes: %{} = attributes}, nodes) do
    call = Map.get(attributes, @attribute)

    case entry(call) do
      {:ok, entry} -> source_violations(entry, call, nodes)
      {:error, :not_found} -> [v(:module_call_function_unknown)]
    end
  end

  def source_violations(_node, _nodes), do: [v(:module_call_malformed)]

  @doc """
  The violations of one node's `module_call`, in the order they are checked. `nodes` is the whole
  graph's node list; `prefix` the tenant schema the definition lives in; `activator` the signed
  authority of the person switching the version on (nil when there is none).
  """
  @spec violations(Graph.Node.t(), [Graph.Node.t()], String.t(), term()) :: [violation()]
  def violations(
        %Graph.Node{node_type: node_type, attributes: attributes},
        nodes,
        prefix,
        activator
      )
      when is_binary(prefix) and is_list(nodes) do
    call = if is_map(attributes), do: Map.get(attributes, @attribute), else: nil

    cond do
      is_nil(call) ->
        []

      conflict?(attributes) ->
        [v(:conflicting_module_call_routes)]

      node_type not in @node_types ->
        [v(:module_call_node_type_not_supported)]

      not is_map(call) or is_struct(call) ->
        [v(:module_call_malformed)]

      true ->
        case shape_violations(call) do
          [] -> entry_violations(call, nodes, prefix, activator)
          shape -> shape
        end
    end
  end

  def violations(_node, _nodes, _prefix, _activator), do: []

  defp v(code), do: %{index: 0, code: code}

  defp conflict?(attributes),
    do: Enum.any?(@conflicting_attributes, &(Map.get(attributes, &1) != nil))

  defp shape_violations(call) do
    cond do
      Enum.any?(Map.keys(call), &(&1 not in @call_keys)) -> [v(:module_call_unknown_key)]
      is_nil(function_name(call)) -> [v(:module_call_malformed)]
      not is_map(Map.get(call, "args", %{})) -> [v(:module_call_malformed)]
      true -> []
    end
  end

  defp entry_violations(call, nodes, prefix, activator) do
    case entry(call) do
      {:error, :not_found} ->
        [v(:module_call_function_unknown)]

      {:ok, entry} ->
        case authority_violations(entry, activator) do
          [] -> detail_violations(entry, call, nodes, prefix)
          refused -> refused
        end
    end
  end

  # The activator's authority: the entry's permission, as the signed document will record it.
  # `catalogue_permissions` is what `Letflow.Definitions.Activator` resolved from the activator's
  # effective roles in THIS tenant, so a role dropped outside the platform tenant is not counted.
  defp authority_violations(_entry, nil), do: [v(:module_call_activator_required)]

  # T-3555: the system activator on a row that is not the shipped one signs no call, core too.
  defp authority_violations(_entry, %{module_calls_refused: true}),
    do: [v(:module_call_permission_required)]

  # A core entry has no permission of its own; the activator still signs the version.
  defp authority_violations(%Entry{permission: nil}, activator) when is_map(activator), do: []

  defp authority_violations(entry, activator) when is_map(activator) do
    held = Map.get(activator, :catalogue_permissions, [])

    if is_list(held) and Atom.to_string(entry.permission) in held,
      do: [],
      else: [v(:module_call_permission_required)]
  end

  defp authority_violations(_entry, _other), do: [v(:module_call_activator_required)]

  defp detail_violations(entry, call, nodes, prefix) do
    case tenant_violations(entry, prefix) do
      [] ->
        source_violations(entry, call, nodes) ++
          argument_violations(entry, call) ++ write_violations(entry, call, nodes)

      refused ->
        refused
    end
  end

  # A core call's values come from the engine: it declares exactly the entry's outputs, and
  # (T-3451) none under a name a human task of the graph may write.
  defp write_violations(%Entry{family: :core, outputs: [_ | _] = outputs}, call, nodes) do
    declared = Map.new(outputs, &{&1.name, Atom.to_string(&1.type)})
    completer_writable = completer_writable(nodes)

    if Map.get(call, "writes") == declared and
         not Enum.any?(outputs, &MapSet.member?(completer_writable, &1.name)),
       do: [],
       else: [v(:module_call_writes_unsupported)]
  end

  # T-3451: a module call may declare it writes outputs of its entry, and nothing else: each
  # declared name is an output of the entry with the type the mapping calls it, is not reserved,
  # and is a name no human task of the graph may write (an output is engine-owned, never a
  # person's value). A posting entry declares none: its call is built inside the apply, after
  # the ledger pre-lock, so no value exists before the token moves on.
  defp write_violations(entry, call, nodes) do
    case Map.get(call, "writes") do
      none when none in [nil, [], %{}] ->
        []

      declared when is_map(declared) and not is_struct(declared) ->
        completer_writable = completer_writable(nodes)

        allowed? =
          not posting?(entry) and
            Enum.all?(declared, fn {name, type} ->
              is_binary(type) and ModuleOutputs.declared_type(entry, name) == type and
                not VariableMerge.reserved_key?(name) and
                not MapSet.member?(completer_writable, name)
            end)

        if allowed?, do: [], else: [v(:module_call_writes_unsupported)]

      _not_a_mapping ->
        [v(:module_call_writes_unsupported)]
    end
  end

  @doc """
  The `writes` rules of one `module_call` step alone (T-3451): the run time checks them again on
  the PINNED graph, as `source_violations/2` does for what the call reads.
  """
  @spec output_violations(Graph.Node.t(), [Graph.Node.t()]) :: [violation()]
  def output_violations(%Graph.Node{attributes: %{} = attributes}, nodes) do
    call = Map.get(attributes, @attribute)

    case entry(call) do
      {:ok, entry} -> write_violations(entry, call, nodes)
      {:error, :not_found} -> [v(:module_call_function_unknown)]
    end
  end

  def output_violations(_node, _nodes), do: [v(:module_call_malformed)]

  @doc """
  The variable names the declared steps WRITE (T-3451). The engine refuses these keys in a task
  completion body: an output is engine-owned.
  """
  @spec output_keys([Graph.Node.t()]) :: [String.t()]
  def output_keys(nodes) when is_list(nodes) do
    nodes
    |> declared_nodes()
    |> Enum.flat_map(fn {_node, call} -> PlatformCalls.declared_write_names(call) end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp completer_writable(nodes) do
    nodes
    |> Enum.filter(&(&1.node_type == :HUMAN_TASK))
    |> Enum.flat_map(&WriteTargets.completer_inputs/1)
    |> MapSet.new()
  end

  # A core entry has no module to install.
  defp tenant_violations(%Entry{family: :core}, _prefix), do: []

  defp tenant_violations(entry, prefix) do
    case ModuleTenantRule.check(entry, prefix) do
      :ok -> []
      {:error, :module_write_module_not_installed} -> [v(:module_call_module_not_installed)]
      {:error, :module_write_hash_mismatch} -> [v(:module_call_module_hash_mismatch)]
      {:error, :module_write_upgrade_required} -> [v(:module_call_module_upgrade_required)]
      {:error, _other} -> [v(:module_call_function_unknown)]
    end
  end

  # The T-2430 rule by source class, carried over (as `PlatformCalls.source_violations/3`): a
  # write-like entry reads no variable a human task of the graph may write, and the graph holds no
  # foreign source (an inline HTTP, script or sub-process node) that could overwrite a value the
  # entry reads. A pure `module_call` step, a well-formed notification step and a SUB_PROCESS
  # whose interface declares no outputs (T-3449) are not foreign.
  #
  # The taint (T-3353) is the second half of the same rule: a write-like entry reads no variable
  # a READ-ONLY step of the graph carries a person's value into. The taint is a property of the
  # GRAPH, so it is asked of the whole node list -- and the module fence exempts nobody: a start
  # form is no source here either (its own list above says so).
  defp source_violations(entry, call, nodes) do
    if Entry.write_like?(entry) do
      completer_writable = completer_writable(nodes)
      tainted = PlatformCalls.person_tainted_vars(nodes, nil)

      cond do
        PlatformCalls.foreign_source_beside?(nodes, &trusted_beside_module_call?/1) ->
          [v(:module_call_foreign_source_refused)]

        Enum.any?(trusted_vars(call), &MapSet.member?(completer_writable, &1)) ->
          [v(:module_call_input_source_refused)]

        Enum.any?(trusted_vars(call), &MapSet.member?(tainted, &1)) ->
          [v(:module_call_input_source_refused)]

        true ->
          []
      end
    else
      []
    end
  end

  defp trusted_beside_module_call?(node),
    do: pure_module_call?(node) or child_without_outputs?(node)

  defp pure_module_call?(%Graph.Node{node_type: :SERVICE_TASK, attributes: attributes})
       when is_map(attributes),
       do: Map.get(attributes, @attribute) != nil and not conflict?(attributes)

  defp pure_module_call?(_node), do: false

  # Fail safe: only a well-formed interface that SAYS `"outputs" => []` counts. The parse
  # defaults an absent key to `[]` and drops a malformed entry, so the raw value is matched too
  # and any violation refuses.
  defp child_without_outputs?(%Graph.Node{
         id: id,
         node_type: :SUB_PROCESS,
         attributes: %{"interface" => %{"outputs" => []} = interface}
       }),
       do: match?({%{outputs: []}, []}, SubProcessInterface.parse_interface(id, interface))

  defp child_without_outputs?(_node), do: false

  defp argument_violations(entry, call) do
    args = Map.get(call, "args", %{})
    declared = Map.new(entry.inputs, &{&1.name, &1})

    unknown =
      for name <- Map.keys(args),
          not (is_binary(name) and Map.has_key?(declared, name)),
          do: v(:module_call_arg_unknown)

    missing =
      for {name, input} <- declared,
          input.required,
          not Map.has_key?(args, name),
          do: v(:module_call_arg_missing)

    source =
      for {_name, src} <- Map.to_list(args),
          code <- source_codes(src) ++ core_source_codes(entry, src),
          uniq: true,
          do: v(code)

    unknown ++ missing ++ source
  end

  # T-3048: a core call's argument is a const of the definition, never a variable.
  defp core_source_codes(%Entry{family: :core}, %{"const" => value})
       when is_binary(value) and value != "",
       do: []

  defp core_source_codes(%Entry{family: :core}, _src), do: [:module_call_arg_source_invalid]
  defp core_source_codes(_entry, _src), do: []

  # The ONE parse of an argument source is the platform call's; its codes are renamed.
  defp source_codes(src), do: Enum.map(PlatformCalls.arg_source_codes(src), &rename/1)

  defp rename(:platform_call_arg_sys_reference), do: :module_call_arg_sys_reference
  defp rename(_other), do: :module_call_arg_source_invalid

  defp function_name(%{"function" => name}) when is_binary(name) do
    if String.trim(name) == "", do: nil, else: name
  end

  defp function_name(_call), do: nil

  # The `var` arguments of the inputs that may not come from a person.
  defp trusted_vars(call) when is_map(call) do
    args = Map.get(call, "args", %{})

    case entry(call) do
      {:ok, entry} when is_map(args) ->
        entry
        |> Entry.trusted_inputs()
        |> Enum.flat_map(fn input ->
          case Map.get(args, input.name) do
            %{"var" => var} when is_binary(var) -> [var]
            _other -> []
          end
        end)

      _no_entry ->
        []
    end
  end

  defp trusted_vars(_call), do: []
end
