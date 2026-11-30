defmodule Letflow.Definitions.Graph do
  @moduledoc """
  PROVENANCE (historical, not current decision authority):
  Graph structural validator — the pure, no-I/O validation core of a process
  definition's `graph` (`{"nodes": [...], "edges": [...]}` shape). Ported from
  `src/definition/graph.zig`'s `validateGraph()` (R-Co,
  `C:\\Users\\tvolo\\dev\\ai-dala\\R-Co\\src\\definition\\graph.zig`, lines ~191-384)
  per `src/design/definition.md`'s "Named validation checks (PD-02)" table and
  `lib/letflow/design/req028-graph-structural-validator.md` (the gate-approved
  design this module implements).

  PROVENANCE (historical, not current decision authority):
  `Letflow.Definitions.Graph` *is* the graph struct being validated
  (`%Letflow.Definitions.Graph{nodes: [...], edges: [...]}`, mirroring
  `graph.zig`'s `DefinitionGraph`) and also hosts `validate_graph/1` plus the 8
  named checks — see the design doc §1 for why the struct and the validator
  share one module name. `Node`, `Edge`, and `Violation` are nested modules in
  this same file (design doc §1): they have no meaning or reuse outside graph
  validation.

  ## Purity (AC5)

  The structural `validate_graph/1` and everything in its call graph depend on
  Elixir/Erlang stdlib only (`Enum`, `Map`, `MapSet`, `Kernel`). The separate
  node/edge validators also perform no I/O; decision 0093's permission lookup
  reads the pure `Authorization`/module-manifest tables. No validator uses
  `Letflow.Repo`, `Ecto.Changeset`, `Logger.*`, a clock, HTTP/files or a process
  mailbox. `validate_graph/1` cannot fail in the usual
  `:ok | {:error, _}` sense: a structurally-invalid input graph is a
  legitimate output value (`%{valid: false, violations: [...]}`), not a
  function failure — see design doc §4 for why this diverges from
  `backend_developer_guide.md` §3.5's usual convention.

  ## The 8 named checks (CHK-01..CHK-08, 9 violation codes)

  All 8 checks run unconditionally against the same, unmodified input graph
  and their results are concatenated in a fixed order — no check
  short-circuits on, or depends on, another's outcome (Key invariant 5). See
  design doc §5 for the exact trigger/message table, §6 for the DFS-based
  cycle check (CHK-06), and §7 for the never-short-circuit / check-independence
  proof.

  ## Node-attribute and edge-condition checks (CHK-09..CHK-17, CHK-19, REQ-029, ISS-0056)

  `validate_node_attributes/1` (PD-05) and `validate_edge_conditions/1`
  (PD-06) are separate public functions, not folded into `validate_graph/1`
  — see `lib/letflow/design/req029-node-attribute-edge-condition-validators.md`
  §1 for the full rationale. **Ordering contract, enforced entirely by the
  caller, not by this module:** both functions assume — but do not verify —
  that `validate_graph/1` has already been called and returned
  `valid: true` on the same graph value. Neither function calls
  `validate_graph/1` internally or checks structural validity as a
  precondition; calling either out of order, or against a structurally
  invalid graph, will not crash but may produce misleading or redundant
  violations. Enforcing the actual "run PD-05/PD-06 only after
  `validate_graph/1` succeeds" ordering is the caller's job (intended to be
  `Letflow.Definitions.create/1`, REQ-030, once it exists).

  ## Flow checks (CHK-22..CHK-24, REQ-455)

  `validate_flow/1` is a fourth top-level validator beside `validate_graph/1`,
  `validate_node_attributes/1` and `validate_edge_conditions/1`. It adds
  reachability (CHK-22 `:unreachable_node`: every node reachable from a START
  node; CHK-23 `:no_path_to_end`: from every node some END node is reachable)
  and the default-route rule (CHK-24 `:no_default_route`: an EXCLUSIVE_GATEWAY
  with outgoing edges needs an `is_default` edge; any other non-HUMAN_TASK kind
  must not have every outgoing edge really conditioned; HUMAN_TASK stays with
  CHK-19). Same ordering contract as its siblings: the caller runs
  `validate_graph/1` first; `validate_flow/1` neither calls it nor requires it,
  and is total on dangling edges, duplicate ids and missing START/END.
  `:variable_never_collected` is reported by
  `Letflow.Definitions.SemanticValidation`, not by this module.

  ## Start-form marker (CHK-31, T-3299, START-4)

  A HUMAN_TASK may carry `start_form: true`: its form is the start form of the
  process, the first screen of a started instance. `check_start_form/1` runs in
  `validate_flow/1`, because the rule is about position as well as shape, and
  because that function is the one every save AND `activate/2` run. The
  attribute is optional (absent, `null` and `false` mean "not marked"). When
  present: a boolean (`:invalid_start_form`), only on a HUMAN_TASK
  (`:start_form_on_non_human_task`), on at most one node
  (`:multiple_start_form_nodes`), and that node is the first step: every edge
  leaving a START node leads to it, or to ONE `EXCLUSIVE_GATEWAY` that has an
  edge to it (T-3301, a start that may skip the form); anything else is
  `:start_form_not_after_start`. `start_form_node_id/1` is the stricter
  question decision 0094 (b) asks before it trusts the form's values.

  ## SUB_PROCESS interface check (CHK-18, REQ-032)

  CHK-18 (`check_sub_process_interface/1`, REQ-032) delegates to
  `Letflow.Definitions.SubProcessInterface` for the SUB_PROCESS node type's
  optional `interface` attribute — see that module's moduledoc for the full
  SPC-02 contract and the explicit SPC-01-out-of-scope statement.

  ## SUB_PROCESS route check (CHK-18s, T-3463)

  CHK-18s (`check_sub_process_routes/1`, T-3463) delegates to
  `Letflow.Definitions.SubProcessRoutes`: a SUB_PROCESS node carries no ROUTE
  attribute (`endpoint`, `service_id`, `script_key`), because a child is reached
  by its `definition_name` and routes nothing. Defence in depth beside the
  notify / platform_call / module_call node-type fences — see that module's
  moduledoc. The same rule is asked again at the four switch-on doors
  (`Letflow.Definitions.check_sub_process_routes/2`).

  ## HUMAN_TASK form_schema x-ui logic check (CHK-20, REQ-291)

  CHK-20 (`check_form_schema_expressions/1`, REQ-291) delegates to
  `Letflow.Definitions.FormSchemaExpressions` for a HUMAN_TASK node's
  optional `form_schema` attribute's `x-ui.visible_when`/`x-ui.computed`/
  `x-ui.cross_field_validation` keys — mirroring CHK-18's own shape exactly
  (filter nodes by type, `flat_map` into the delegate). See that module's
  moduledoc for the full contract; see
  `lib/letflow/design/req291-x-ui-logic-keys.md` for the gate-approved
  design.

  ## Reserved-namespace references (CHK-29, CHK-30, GH #2587 PR A1b)

  CHK-29 (`check_reserved_node_references/1`, in `validate_node_attributes/1`)
  and CHK-30 (`check_reserved_edge_references/1`, in
  `validate_edge_conditions/1`) refuse, with
  `:expression_references_reserved_variable`, any expression, template
  placeholder or sub-process interface entry naming the reserved engine
  namespace. Both delegate to `Letflow.Definitions.ReservedReferences`; see its
  moduledoc and `lib/letflow/design/gh2587-req499-pr-a-prerequisites.md` 2A.

  ## CHK-17 grammar tightening (REQ-288)

  `check_cel_syntax/1` routes each edge's non-blank `condition` through
  `Letflow.Engine.Expr.translate_cel_to_expr/1` -> `parse_strict/1` as of
  REQ-288, **not** `valid_cel_syntax?/1`. `valid_cel_syntax?/1` remains
  public (it still carries its own REQ-029 AC4 test obligations, and no
  requirement asks for its removal) but is no longer wired into CHK-17's
  outcome — see `lib/letflow/design/req288-expr-definition-validator.md` §2.

  This is a strictly *tighter* check: `translate_cel_to_expr/1`'s
  `{:error, :unsupported_cel_feature}` / `{:error, :translate_error}` and
  `parse_strict/1`'s `{:error, parse_failure}` all produce an
  `:invalid_cel_syntax` violation (same code as before — no new
  `Violation.code()` variant), with `parse_failure`'s `line`/`column`/
  `token_text`/`message` folded into the existing `Violation.message`
  string rather than added as new struct fields, so `violation_map/1` and
  the HTTP response shape are unchanged by construction.

  **Call-site disposition (REQ-288 §3 — the central decision, stated
  individually per requirement AC6; all three reach this function
  exclusively via `validate_edge_conditions/1`, so a single change here
  applies uniformly and automatically to all three):**

  - `Letflow.Definitions.create/2` (`lib/letflow/definitions.ex:547`) —
    **strict grammar check applies.** A new definition with a
    grammar-invalid (but old-check-valid) condition is rejected at
    creation with `{:error, {:graph_validation_failed, violations}}`.
    Only ever sees new content, so no stored-data reclassification here.
  - `validate_update_graph/1` under `update/2`
    (`lib/letflow/definitions.ex:1631`) — **strict grammar check applies,
    unconditionally, whenever `attrs` carries `:graph`.** This
    RE-CLASSIFIES STORED definitions: a definition whose condition passed
    the old structural check when created but fails the grammar becomes
    un-updatable via any request that includes `:graph`, even one that
    only edits an unrelated node — there is no diff-against-stored-graph
    carve-out and no partial-apply. This is a deliberate consequence,
    not an incidental one (REQ-288 §3, point 4): authoring includes
    editing, and decision record 0020 step 8's goal is that a bad
    expression fails at authoring time, not only at evaluation time.
  - `validate_definition_graph/2` (`lib/letflow/definitions.ex:1238`, the
    read-only `POST /api/v1/definitions/:id/validate` endpoint) —
    **strict grammar check applies.** This also RE-CLASSIFIES STORED
    definitions, immediately on the next validate call. This endpoint's
    own contract requires it to agree with what `create/2`/`update/2`
    would decide on the same graph, which holds automatically here since
    all three share this one function.

  A split disposition (strict at `create/2`/the validate endpoint, lenient
  at `update/2`) was considered and rejected — see design doc §3 point 2
  for why. The diff-based "only re-check edges whose condition text
  changed" alternative was also considered and deliberately deferred as
  out of scope (design doc §3 point 3, §6 OQ-1).

  ## Semantic decision-rule validation codes (REQ-372) — NOT wired into any check here

  `:undeclared_variable_reference` and `:incompatible_comparison_operand_types`
  are added to `Violation.code()`'s closed union for
  `Letflow.Definitions.SemanticValidation.validate/2` — a `@type` edit only,
  zero logic change to this module. `SemanticValidation` is a fourth,
  independent top-level check function (alongside `validate_graph/1`,
  `validate_node_attributes/1`, `validate_edge_conditions/1`), composed
  directly by `Letflow.Definitions`, not folded into
  `validate_node_attributes/1`/`validate_edge_conditions/1` and not called
  from anywhere in this module. See
  `lib/letflow/design/req372-semantic-decision-rule-validation.md` and
  `Letflow.Definitions.SemanticValidation`'s own moduledoc for the full
  field-existence/type-compatibility contract.
  """

  alias Letflow.Api.Authorization
  alias Letflow.Definitions.NotifyCalls
  alias Letflow.Definitions.SubProcessRoutes
  alias Letflow.Engine.Expr

  @type node_type ::
          :START
          | :END
          | :HUMAN_TASK
          | :SERVICE_TASK
          | :EXCLUSIVE_GATEWAY
          | :PARALLEL_GATEWAY
          | :TIMER
          | :SUB_PROCESS

  defmodule Node do
    @moduledoc """
    PROVENANCE (historical, not current decision authority):
    A single node in a `Letflow.Definitions.Graph` (ports `graph.zig`'s
    `GraphNode`). Plain struct, not an `Ecto.Schema` — see design doc §2.1.
    """

    @enforce_keys [:id, :node_type]
    defstruct [:id, :node_type, label: nil, attributes: nil]

    @type t :: %__MODULE__{
            id: String.t(),
            node_type: Letflow.Definitions.Graph.node_type(),
            label: String.t() | nil,
            attributes: map() | nil
          }
  end

  defmodule Edge do
    @moduledoc """
    PROVENANCE (historical, not current decision authority):
    A single directed edge in a `Letflow.Definitions.Graph` (ports
    `graph.zig`'s `GraphEdge`). Plain struct, not an `Ecto.Schema` — see design
    doc §2.2. `condition`/`is_default` are carried on the struct but not read
    by any of REQ-028's 8 checks — consumed starting at REQ-029.
    """

    @enforce_keys [:id, :source, :target]
    defstruct [:id, :source, :target, condition: nil, is_default: false]

    @type t :: %__MODULE__{
            id: String.t(),
            source: String.t(),
            target: String.t(),
            condition: String.t() | nil,
            is_default: boolean()
          }
  end

  defmodule Violation do
    @moduledoc """
    PROVENANCE (historical, not current decision authority):
    One structural-validation failure returned by `validate_graph/1` (ports
    `graph.zig`'s `Violation`). `code` is a lowercase `snake_case` atom rather
    than `graph.zig`'s SCREAMING_SNAKE_CASE string — see design doc §2.3 for
    the rationale.
    """

    @enforce_keys [:code, :message]
    defstruct [:code, :message]

    @type code ::
            :missing_start_node
            | :multiple_start_nodes
            | :missing_end_node
            | :dangling_edge
            | :isolated_node
            | :duplicate_node_id
            | :cycle_without_gateway
            | :node_limit_exceeded
            | :edge_limit_exceeded
            | :missing_role
            | :missing_endpoint
            | :invalid_script_reference
            | :conflicting_service_task_routes
            | :invalid_timeout
            | :invalid_duration
            | :missing_edge_condition
            | :unexpected_edge_condition
            | :default_with_condition
            | :multiple_default_edges
            | :invalid_cel_syntax
            | :sub_process_interface_not_object
            | :sub_process_interface_inputs_not_array
            | :sub_process_interface_outputs_not_array
            | :sub_process_interface_entry_invalid
            | :sub_process_interface_schema_invalid
            | :sub_process_interface_duplicate_name
            | :human_task_no_fallback_edge
            | :form_schema_x_ui_logic_malformed
            | :form_schema_expression_invalid
            | :form_schema_expression_out_of_scope
            | :form_schema_computed_field_cycle
            | :undeclared_variable_reference
            | :incompatible_comparison_operand_types
            | :invalid_escalation_timer
            | :missing_escalation_role
            | :missing_escalation_timer_duration
            | :unreachable_node
            | :no_path_to_end
            | :definition_entry_invalid
            | :no_default_route
            | :variable_never_collected
            # T-3299 (CHK-31): the `start_form` marker of the first HUMAN_TASK.
            | :invalid_start_form
            | :start_form_on_non_human_task
            | :multiple_start_form_nodes
            | :start_form_not_after_start
            | :invalid_required_outputs
            | :required_outputs_on_non_human_task
            | :required_output_without_variable_schema
            | :invalid_required_permission
            | :required_permission_on_non_human_task
            | :invalid_distinct_from
            | :distinct_from_on_non_human_task
            | :distinct_from_self_reference
            | :distinct_from_unknown_node
            | :distinct_from_not_human_task
            | :distinct_from_downstream_only
            | :expression_references_reserved_variable
            | :extension_site_unknown_node
            # T-2588 (pilot gap G2): a company tenant may not carry a `platform_call`,
            # and a platform-call node has no HTTP, catalogue-service or script route.
            | :platform_call_not_allowed
            | :conflicting_platform_call_routes
            # T-3045 (D-204 P2a): a `module_call` node carries no other route.
            | :conflicting_module_call_routes
            # T-2594 (pilot gap G13): the TYPED STEP MAPPING of a step that maps
            # variables -- the declared reads and writes against the definition's
            # own `variable_schemas`, the reserved engine namespace, and the
            # variables a person may write.
            | :step_mapping_declaration_missing
            | :step_mapping_declaration_malformed
            | :step_mapping_reserved_refused
            | :step_mapping_variable_undeclared
            | :step_mapping_type_mismatch
            | :step_mapping_entry_type_mismatch
            | :step_mapping_write_refused
            | :step_mapping_write_not_declared
            | :step_mapping_read_undeclared

    @type t :: %__MODULE__{
            code: code(),
            message: String.t()
          }
  end

  # The two NodeType variants CHK-06's gateway exemption tests membership
  # against (design doc §3).
  @gateway_types MapSet.new([:EXCLUSIVE_GATEWAY, :PARALLEL_GATEWAY])

  @max_nodes 500
  @max_edges 2000

  defstruct nodes: [], edges: []

  @type t :: %__MODULE__{
          nodes: [Node.t()],
          edges: [Edge.t()]
        }

  @type result :: %{valid: boolean(), violations: [Violation.t()]}

  @doc """
  Converts a plain map (`%{"nodes" => [...], "edges" => [...]}` — a process
  definition's stored `graph` column, or an instance snapshot's captured
  `graph`) into a `%Graph{}` struct. Moved here, as a public function, from
  `Letflow.Definitions`'s own private `graph_struct_from_map/1`
  (`lib/letflow/design/req045-instance-start-engine-shell.md` §8) so
  `Letflow.Engine.create/2` (REQ-045) can perform the identical conversion
  without reaching across a module boundary into a private function — one
  authoritative implementation, not a second private duplicate.
  `Letflow.Definitions.create/2` and `activate/2` are refactored to call this
  function instead of their own former private copy; behavior is unchanged.

  An unrecognized `"node_type"` string maps to `:unknown_node_type` rather
  than failing outright — this function's own structural validator
  (`validate_graph/1`) is what actually rejects a node of that type, not
  this conversion step. A missing/malformed `"nodes"`/`"edges"` list, or a
  node/edge missing a required string field (`"id"`, and `"node_type"` for a
  node or `"source"`/`"target"` for an edge), is `:error`.
  """
  @spec from_map(graph_map :: map()) :: {:ok, t()} | :error
  def from_map(graph_map) when is_map(graph_map) and not is_struct(graph_map) do
    with {:ok, nodes_raw} <- fetch_graph_list(graph_map, "nodes"),
         {:ok, edges_raw} <- fetch_graph_list(graph_map, "edges"),
         {:ok, nodes} <- build_graph_nodes(nodes_raw),
         {:ok, edges} <- build_graph_edges(edges_raw) do
      {:ok, %__MODULE__{nodes: nodes, edges: edges}}
    else
      _ -> :error
    end
  end

  def from_map(_not_a_map), do: :error

  @node_type_map %{
    "START" => :START,
    "END" => :END,
    "HUMAN_TASK" => :HUMAN_TASK,
    "SERVICE_TASK" => :SERVICE_TASK,
    "EXCLUSIVE_GATEWAY" => :EXCLUSIVE_GATEWAY,
    "PARALLEL_GATEWAY" => :PARALLEL_GATEWAY,
    "TIMER" => :TIMER,
    "SUB_PROCESS" => :SUB_PROCESS
  }

  defp fetch_graph_list(map, key) do
    case Map.get(map, key) do
      list when is_list(list) -> {:ok, list}
      _ -> :error
    end
  end

  defp build_graph_nodes(nodes_raw) do
    nodes_raw
    |> Enum.reduce_while({:ok, []}, fn node, {:ok, acc} ->
      case build_graph_node(node) do
        {:ok, built} -> {:cont, {:ok, [built | acc]}}
        :error -> {:halt, :error}
      end
    end)
    |> finish_graph_build()
  end

  defp build_graph_node(%{} = node) when not is_struct(node) do
    with id when is_binary(id) <- Map.get(node, "id"),
         node_type_str when is_binary(node_type_str) <- Map.get(node, "node_type") do
      {:ok,
       %Node{
         id: id,
         node_type: Map.get(@node_type_map, node_type_str, :unknown_node_type),
         label: Map.get(node, "label"),
         attributes: Map.get(node, "attributes")
       }}
    else
      _ -> :error
    end
  end

  defp build_graph_node(_not_a_map), do: :error

  defp build_graph_edges(edges_raw) do
    edges_raw
    |> Enum.reduce_while({:ok, []}, fn edge, {:ok, acc} ->
      case build_graph_edge(edge) do
        {:ok, built} -> {:cont, {:ok, [built | acc]}}
        :error -> {:halt, :error}
      end
    end)
    |> finish_graph_build()
  end

  defp build_graph_edge(%{} = edge) when not is_struct(edge) do
    with id when is_binary(id) <- Map.get(edge, "id"),
         source when is_binary(source) <- Map.get(edge, "source"),
         target when is_binary(target) <- Map.get(edge, "target") do
      {:ok,
       %Edge{
         id: id,
         source: source,
         target: target,
         condition: Map.get(edge, "condition"),
         is_default: Map.get(edge, "is_default", false)
       }}
    else
      _ -> :error
    end
  end

  defp build_graph_edge(_not_a_map), do: :error

  defp finish_graph_build({:ok, reversed_acc}), do: {:ok, Enum.reverse(reversed_acc)}
  defp finish_graph_build(:error), do: :error

  @doc """
  Runs all 8 named structural checks (CHK-01..CHK-08) against `graph` and
  returns every violation found — never short-circuits on the first failure
  (Key invariant 5; design doc §7.1). `result.valid == (result.violations == [])`
  holds by construction.
  """
  @spec validate_graph(t()) :: result()
  def validate_graph(%__MODULE__{} = graph) do
    violations =
      [
        &check_node_limit/1,
        &check_edge_limit/1,
        &check_duplicate_node_ids/1,
        &check_start_node/1,
        &check_end_node/1,
        &check_dangling_edges/1,
        &check_isolated_nodes/1,
        &check_cycles/1
      ]
      |> Enum.flat_map(& &1.(graph))

    %{valid: violations == [], violations: violations}
  end

  @doc """
  Runs the 4 per-node-type attribute checks (CHK-09..CHK-12, PD-05) plus
  CHK-18 (`check_sub_process_interface/1`, REQ-032 — SUB_PROCESS's optional
  `interface` attribute, delegated to `Letflow.Definitions.SubProcessInterface`)
  plus CHK-18s (`check_sub_process_routes/1`, T-3463 — a SUB_PROCESS node carries
  no route attribute, delegated to `Letflow.Definitions.SubProcessRoutes`)
  plus CHK-20 (`check_form_schema_expressions/1`, REQ-291 — HUMAN_TASK's
  optional `form_schema` attribute's `x-ui` logic keys, delegated to
  `Letflow.Definitions.FormSchemaExpressions`)
  plus CHK-21 (`check_human_task_escalation/1`, REQ-396 — HUMAN_TASK's
  optional co-required `escalation_timer_duration`/`escalation_role` pair)
  plus CHK-28 (`check_human_task_reminder/1`, REQ-494 — HUMAN_TASK's optional
  co-required `reminder_timer_duration`/`reminder_role` pair and its optional
  `reminder_repeat_interval`/`reminder_repeat_count` recurrence)
  plus CHK-25 (`check_required_outputs/1`, REQ-461 — the optional
  `required_outputs` attribute is a duplicate-free list of non-empty strings,
  and only on a HUMAN_TASK)
  plus decision 0093 F1 (`check_required_permission/1` — the optional
  `required_permission` attribute is a known tenant-scope permission name,
  and only on a HUMAN_TASK)
  plus CHK-26 (`check_distinct_from/1`, REQ-464 checks 1 and 2 -- the optional
  `distinct_from` attribute's shape and the existence/type of every listed
  node) and CHK-27 (`check_distinct_from_position/1`, REQ-464 check 3 -- a
  listed node must not be reachable only after the node that lists it)
  plus CHK-29 (`check_reserved_node_references/1`, GH #2587 PR A1b -- no form
  x-ui expression, service-task template placeholder or sub-process interface
  entry may name the reserved engine namespace, delegated to
  `Letflow.Definitions.ReservedReferences`)
  against every node in `graph`
  and returns every violation found — never short-circuits, same
  unconditional-concatenation construction as `validate_graph/1`. Does not
  call `validate_graph/1` and does not verify structural validity as a
  precondition — see the moduledoc's "Ordering contract" note.
  """
  @spec validate_node_attributes(t()) :: result()
  def validate_node_attributes(%__MODULE__{} = graph) do
    violations =
      [
        &check_human_task_role/1,
        &check_service_task_endpoint/1,
        &check_service_task_script_reference/1,
        &check_service_task_platform_call_route/1,
        &check_service_task_module_call_route/1,
        &check_notify/1,
        &check_human_task_validation_reference/1,
        &check_service_task_timeout/1,
        &check_timer_duration/1,
        &check_sub_process_interface/1,
        &check_sub_process_routes/1,
        &check_form_schema_expressions/1,
        &check_human_task_escalation/1,
        &check_human_task_reminder/1,
        &check_required_outputs/1,
        &check_required_permission/1,
        &check_distinct_from/1,
        &check_distinct_from_position/1,
        &check_reserved_node_references/1
      ]
      |> Enum.flat_map(& &1.(graph))

    %{valid: violations == [], violations: violations}
  end

  @doc """
  Runs the 7 edge-condition/CEL checks (CHK-13..17, CHK-19 and CHK-30, PD-06;
  CHK-30 `check_reserved_edge_references/1`, GH #2587 PR A1b: no condition may
  name the reserved engine namespace, delegated to
  `Letflow.Definitions.ReservedReferences`) against
  every edge in `graph` and returns every violation found — never
  short-circuits, same unconditional-concatenation construction as
  `validate_graph/1`. Does not call `validate_graph/1` and does not verify
  structural validity as a precondition — see the moduledoc's "Ordering
  contract" note. Total and defensive: an edge whose `source` doesn't resolve
  to any node (a dangling edge) is treated as not sourced from an
  `EXCLUSIVE_GATEWAY` or a `HUMAN_TASK` rather than raising (design doc
  §5.2, `iss-0056-human-task-fallback-edge-validation.md` §3.1).
  """
  @spec validate_edge_conditions(t()) :: result()
  def validate_edge_conditions(%__MODULE__{} = graph) do
    violations =
      [
        &check_gateway_condition_presence/1,
        &check_unpermitted_edge_condition/1,
        &check_default_condition_conflict/1,
        &check_single_default_edge/1,
        &check_cel_syntax/1,
        &check_human_task_fallback_edge/1,
        &check_reserved_edge_references/1
      ]
      |> Enum.flat_map(& &1.(graph))

    %{valid: violations == [], violations: violations}
  end

  @doc """
  Extension site check (REQ-574, decision 0071 D9 slice X1). `{definition_name, points}` is the
  name of the definition `graph` belongs to and the owner module's declared extension points.
  Returns one `:extension_site_unknown_node` violation per point aimed at this definition
  (`site["definition"] == definition_name`) whose `site["node_id"]` is not a node of `graph`, in
  list order. Points aimed at another definition, and malformed entries (rule 13 of
  `Letflow.Modules.Catalog.validate/2` already refuses those for registered manifests), are
  skipped. Pure and total. Not part of `validate_graph/1` or `validate_flow/1`; called from
  `Letflow.Definitions` at activation only.
  """
  @spec check_extension_sites(t(), {String.t(), [map()]}) :: [Violation.t()]
  def check_extension_sites(%__MODULE__{nodes: nodes}, {definition_name, points})
      when is_list(points) do
    node_ids = MapSet.new(nodes, & &1.id)

    Enum.flat_map(points, fn
      %{"site" => %{"definition" => ^definition_name, "node_id" => node_id}} = point ->
        if MapSet.member?(node_ids, node_id) do
          []
        else
          [
            %Violation{
              code: :extension_site_unknown_node,
              message:
                "Extension point '#{point["name"]}' names node '#{node_id}' which is not in the definition graph"
            }
          ]
        end

      _other ->
        []
    end)
  end

  def check_extension_sites(%__MODULE__{}, _other), do: []

  @doc """
  Runs the 3 flow checks (CHK-22..CHK-24, REQ-455) and CHK-31 (T-3299, the
  `start_form` marker) against `graph` and returns
  every violation found -- never short-circuits, same unconditional
  concatenation as `validate_graph/1`. Pure and total: never raises on a
  dangling edge, a duplicate node id, or a graph with no START/END (those are
  CHK-01..05's to report). See the moduledoc's "Flow checks" section.
  """
  @spec validate_flow(t()) :: result()
  def validate_flow(%__MODULE__{} = graph) do
    violations =
      [
        &check_reachable_from_start/1,
        &check_reaches_end/1,
        &check_default_route/1,
        &check_start_form/1
      ]
      |> Enum.flat_map(& &1.(graph))

    %{valid: violations == [], violations: violations}
  end

  @doc """
  Minimal *structural* CEL syntax check (design doc §6) — balanced brackets,
  balanced/terminated string literals, and no bare leading/trailing
  operator. Performs no evaluation: it never resolves variable names or
  determines what the expression would evaluate to, only whether it is
  lexically well-formed.
  """
  @spec valid_cel_syntax?(String.t()) :: boolean()
  def valid_cel_syntax?(condition) when is_binary(condition) do
    trimmed = String.trim(condition)

    cond do
      trimmed == "" -> false
      not cel_brackets_and_strings_balanced?(trimmed) -> false
      cel_starts_or_ends_with_bare_operator?(trimmed) -> false
      true -> true
    end
  end

  # CHK-07: node count must not exceed @max_nodes.
  @spec check_node_limit(t()) :: [Violation.t()]
  defp check_node_limit(%__MODULE__{nodes: nodes}) do
    count = length(nodes)

    if count > @max_nodes do
      [
        %Violation{
          code: :node_limit_exceeded,
          message: "Node count #{count} exceeds the maximum of #{@max_nodes}"
        }
      ]
    else
      []
    end
  end

  # CHK-08: edge count must not exceed @max_edges.
  @spec check_edge_limit(t()) :: [Violation.t()]
  defp check_edge_limit(%__MODULE__{edges: edges}) do
    count = length(edges)

    if count > @max_edges do
      [
        %Violation{
          code: :edge_limit_exceeded,
          message: "Edge count #{count} exceeds the maximum of #{@max_edges}"
        }
      ]
    else
      []
    end
  end

  # CHK-05: a node id equal to an earlier (lower-index) node's id is a
  # duplicate. Reported once per repeated occurrence, not once per distinct
  # id (design doc §5's CHK-05 detail).
  @spec check_duplicate_node_ids(t()) :: [Violation.t()]
  defp check_duplicate_node_ids(%__MODULE__{nodes: nodes}) do
    nodes
    |> Enum.with_index()
    |> Enum.flat_map(fn {node, index} ->
      earlier = Enum.take(nodes, index)

      if Enum.any?(earlier, &(&1.id == node.id)) do
        [%Violation{code: :duplicate_node_id, message: "Duplicate node ID '#{node.id}'"}]
      else
        []
      end
    end)
  end

  # CHK-01: exactly one START node is required.
  @spec check_start_node(t()) :: [Violation.t()]
  defp check_start_node(%__MODULE__{nodes: nodes}) do
    count = Enum.count(nodes, &(&1.node_type == :START))

    cond do
      count == 0 ->
        [
          %Violation{
            code: :missing_start_node,
            message: "No START node found in the definition graph"
          }
        ]

      count > 1 ->
        [
          %Violation{
            code: :multiple_start_nodes,
            message: "Found #{count} START nodes; exactly one is required"
          }
        ]

      true ->
        []
    end
  end

  # CHK-02: at least one END node is required.
  @spec check_end_node(t()) :: [Violation.t()]
  defp check_end_node(%__MODULE__{nodes: nodes}) do
    if Enum.any?(nodes, &(&1.node_type == :END)) do
      []
    else
      [%Violation{code: :missing_end_node, message: "No END node found in the definition graph"}]
    end
  end

  # CHK-03: an edge whose source or target references a nonexistent node id.
  # Both endpoints of one edge are checked independently — a doubly-dangling
  # edge produces two violations, not one (design doc §5's CHK-03 detail).
  @spec check_dangling_edges(t()) :: [Violation.t()]
  defp check_dangling_edges(%__MODULE__{nodes: nodes, edges: edges}) do
    node_ids = MapSet.new(nodes, & &1.id)

    Enum.flat_map(edges, fn edge ->
      source_violation =
        if MapSet.member?(node_ids, edge.source) do
          []
        else
          [
            %Violation{
              code: :dangling_edge,
              message:
                "Edge '#{edge.id}' has dangling source reference: node '#{edge.source}' does not exist"
            }
          ]
        end

      target_violation =
        if MapSet.member?(node_ids, edge.target) do
          []
        else
          [
            %Violation{
              code: :dangling_edge,
              message:
                "Edge '#{edge.id}' has dangling target reference: node '#{edge.target}' does not exist"
            }
          ]
        end

      source_violation ++ target_violation
    end)
  end

  # CHK-04: a node with insufficient incoming/outgoing edges for its type.
  # START only needs an outgoing edge, END only needs an incoming edge, every
  # other type needs both (design doc §5's CHK-04 detail). Connectivity is
  # computed only from edges whose source AND target both resolve to a real
  # node id via `build_node_index/1`'s first-occurrence-wins lookup — a
  # dangling edge (CHK-03's concern) contributes no connectivity to either
  # side.
  @spec check_isolated_nodes(t()) :: [Violation.t()]
  defp check_isolated_nodes(%__MODULE__{nodes: nodes, edges: edges}) do
    node_index = build_node_index(nodes)

    {outgoing, incoming} =
      Enum.reduce(edges, {MapSet.new(), MapSet.new()}, fn edge, {outgoing, incoming} ->
        with {:ok, source_idx} <- Map.fetch(node_index, edge.source),
             {:ok, target_idx} <- Map.fetch(node_index, edge.target) do
          {MapSet.put(outgoing, source_idx), MapSet.put(incoming, target_idx)}
        else
          :error -> {outgoing, incoming}
        end
      end)

    nodes
    |> Enum.with_index()
    |> Enum.flat_map(fn {node, index} ->
      has_outgoing = MapSet.member?(outgoing, index)
      has_incoming = MapSet.member?(incoming, index)

      isolated? =
        case node.node_type do
          :START -> not has_outgoing
          :END -> not has_incoming
          _other -> not has_outgoing or not has_incoming
        end

      if isolated? do
        [
          %Violation{
            code: :isolated_node,
            message:
              "Node '#{node.id}' is isolated (insufficient incoming or outgoing edges for its type)"
          }
        ]
      else
        []
      end
    end)
  end

  # CHK-22: every node must be reachable from a START node (forward walk over
  # resolved edges). One violation per unreached node id, node-list order,
  # duplicate ids collapsed to the first occurrence. Zero START nodes: [] (CHK-01
  # owns that report).
  @spec check_reachable_from_start(t()) :: [Violation.t()]
  defp check_reachable_from_start(%__MODULE__{nodes: nodes, edges: edges}) do
    sources = for node <- nodes, node.node_type == :START, do: node.id

    if sources == [] do
      []
    else
      reached = walk(sources, flow_adjacency(nodes, edges, :forward))

      nodes
      |> unique_nodes()
      |> Enum.reject(&MapSet.member?(reached, &1.id))
      |> Enum.map(fn node ->
        %Violation{
          code: :unreachable_node,
          message: "Node '#{node.id}' (#{node.node_type}) is not reachable from any START node"
        }
      end)
    end
  end

  # CHK-23: from every node some END node must be reachable (reverse walk over
  # resolved edges). Zero END nodes: [] (CHK-02 owns that report).
  @spec check_reaches_end(t()) :: [Violation.t()]
  defp check_reaches_end(%__MODULE__{nodes: nodes, edges: edges}) do
    sources = for node <- nodes, node.node_type == :END, do: node.id

    if sources == [] do
      []
    else
      reaching = walk(sources, flow_adjacency(nodes, edges, :reverse))

      nodes
      |> unique_nodes()
      |> Enum.reject(&MapSet.member?(reaching, &1.id))
      |> Enum.map(fn node ->
        %Violation{
          code: :no_path_to_end,
          message: "Node '#{node.id}' (#{node.node_type}) has no path to any END node"
        }
      end)
    end
  end

  # CHK-24: default-route rule, one violation per offending node. An
  # EXCLUSIVE_GATEWAY with outgoing edges needs an `is_default == true` edge
  # (mirrors the engine's dispatch partition). HUMAN_TASK is CHK-19's. Any other
  # kind is flagged iff every outgoing edge is really conditioned (compared
  # without trim, as the engine and CHK-19 do).
  @spec check_default_route(t()) :: [Violation.t()]
  defp check_default_route(%__MODULE__{nodes: nodes, edges: edges}) do
    nodes
    |> unique_nodes()
    |> Enum.filter(fn node ->
      outgoing = Enum.filter(edges, &(&1.source == node.id))

      cond do
        outgoing == [] -> false
        node.node_type == :HUMAN_TASK -> false
        node.node_type == :EXCLUSIVE_GATEWAY -> not Enum.any?(outgoing, &(&1.is_default == true))
        true -> Enum.all?(outgoing, &human_task_edge_really_conditioned?/1)
      end
    end)
    |> Enum.map(fn node ->
      %Violation{
        code: :no_default_route,
        message:
          "Node '#{node.id}' (#{node.node_type}) has no default outgoing edge (is_default: true); " <>
            "an instance whose conditions all evaluate false would stop with no matching route"
      }
    end)
  end

  # First occurrence of each node id, node-list order.
  @spec unique_nodes([Node.t()]) :: [Node.t()]
  defp unique_nodes(nodes), do: Enum.uniq_by(nodes, & &1.id)

  # id -> [neighbour ids] over edges whose both endpoints resolve to a node id.
  # :forward follows source -> target, :reverse follows target -> source.
  @spec flow_adjacency([Node.t()], [Edge.t()], :forward | :reverse) :: %{
          String.t() => [String.t()]
        }
  defp flow_adjacency(nodes, edges, direction) do
    ids = MapSet.new(nodes, & &1.id)

    edges
    |> Enum.filter(&(MapSet.member?(ids, &1.source) and MapSet.member?(ids, &1.target)))
    |> Enum.reduce(%{}, fn edge, acc ->
      {from, to} =
        if direction == :forward,
          do: {edge.source, edge.target},
          else: {edge.target, edge.source}

      Map.update(acc, from, [to], &[to | &1])
    end)
  end

  # Closure of `sources` (included) over `adjacency`.
  @spec walk([String.t()], %{String.t() => [String.t()]}) :: MapSet.t(String.t())
  defp walk(sources, adjacency), do: do_walk(sources, adjacency, MapSet.new())

  defp do_walk([], _adjacency, seen), do: seen

  defp do_walk([id | rest], adjacency, seen) do
    if MapSet.member?(seen, id) do
      do_walk(rest, adjacency, seen)
    else
      do_walk(Map.get(adjacency, id, []) ++ rest, adjacency, MapSet.put(seen, id))
    end
  end

  # CHK-31 (T-3299): the optional "start_form" marker. A `null` or `false` value on a HUMAN_TASK
  # is "not marked"; on any other node type every non-null value is a violation (as CHK-25). Zero
  # START nodes: no position report (CHK-01 owns that).
  @spec check_start_form(t()) :: [Violation.t()]
  defp check_start_form(%__MODULE__{nodes: nodes, edges: edges}) do
    carriers =
      Enum.flat_map(nodes, fn
        %Node{attributes: %{"start_form" => value}} = node when not is_nil(value) ->
          [{node, value}]

        _unmarked ->
          []
      end)

    {on_tasks, misplaced} =
      Enum.split_with(carriers, fn {node, _value} -> node.node_type == :HUMAN_TASK end)

    wrong_type =
      Enum.map(misplaced, fn {node, _value} ->
        %Violation{
          code: :start_form_on_non_human_task,
          message:
            "Node '#{node.id}' (#{node.node_type}) has a 'start_form' attribute; it is only allowed on a HUMAN_TASK"
        }
      end)

    malformed =
      for {node, value} <- on_tasks, not is_boolean(value) do
        %Violation{
          code: :invalid_start_form,
          message:
            "Node '#{node.id}' (HUMAN_TASK) has an invalid 'start_form' attribute; it must be true or false"
        }
      end

    marked = for {node, true} <- on_tasks, do: node

    wrong_type ++
      malformed ++ multiple_start_forms(marked) ++ start_form_position(marked, nodes, edges)
  end

  defp multiple_start_forms([first | others]) do
    Enum.map(others, fn node ->
      %Violation{
        code: :multiple_start_form_nodes,
        message:
          "Node '#{node.id}' (HUMAN_TASK) has 'start_form', but node '#{first.id}' already does; a process has one start form"
      }
    end)
  end

  defp multiple_start_forms([]), do: []

  defp start_form_position(marked, nodes, edges) do
    start_ids = for %Node{node_type: :START, id: id} <- nodes, do: id

    # The one node every way out of START leads to; nil when START has none or several.
    first_id =
      case Enum.uniq(for %Edge{source: s, target: t} <- edges, s in start_ids, do: t) do
        [only] -> only
        _none_or_several -> nil
      end

    gated = gated_ids(first_id, nodes, edges)

    for node <- marked, start_ids != [], node.id != first_id, node.id not in gated do
      %Violation{
        code: :start_form_not_after_start,
        message:
          "Node '#{node.id}' (HUMAN_TASK) has 'start_form', but it is not the step right after START (the only step START leads to)"
      }
    end
  end

  # The steps behind `id` when `id` is an exclusive gateway (and nothing else); else none.
  defp gated_ids(id, nodes, edges) do
    case Enum.filter(nodes, &(&1.id == id)) do
      [%Node{node_type: :EXCLUSIVE_GATEWAY}] -> for %Edge{source: ^id, target: t} <- edges, do: t
      _other -> []
    end
  end

  @doc """
  The id of the ONE start-form task whose values count as start values (T-3301, the 2026-11-29
  amendment of decision 0094 (b)), or `nil`. Pure and total; every doubt is `nil`.

  Stricter than CHK-31: the marked HUMAN_TASK satisfies CHK-31, its id names one node, and it is
  entered ONCE, at the start -- every edge into it comes from the one START, or from the one
  exclusive gateway behind START that nothing but START enters, and no edge leads into START. A
  task the process can come back to is not a start form: its values could change a later step.
  """
  @spec start_form_node_id(t()) :: String.t() | nil
  def start_form_node_id(%__MODULE__{nodes: nodes, edges: edges} = graph) do
    marked =
      for %Node{node_type: :HUMAN_TASK, attributes: %{"start_form" => true}, id: id} <- nodes,
          do: id

    with [] <- check_start_form(graph),
         [id] <- marked,
         [_one] <- Enum.filter(nodes, &(&1.id == id)),
         [start_id] <- for(%Node{node_type: :START, id: s} <- nodes, do: s),
         [] <- sources_into(edges, start_id),
         true <- entered_from_start_only?(id, start_id, edges) do
      id
    else
      _doubt -> nil
    end
  end

  defp sources_into(edges, id), do: Enum.uniq(for %Edge{source: s, target: ^id} <- edges, do: s)

  # CHK-31 already holds, so a single source other than START is the gateway behind START.
  defp entered_from_start_only?(id, start_id, edges) do
    case sources_into(edges, id) do
      [^start_id] -> true
      [gate] -> sources_into(edges, gate) == [start_id]
      _none_or_several -> false
    end
  end

  # CHK-06: DFS-based cycle detection. A cycle is permitted iff at least one
  # endpoint of the closing back-edge is a gateway node; otherwise it's a
  # violation. Every node index is visited (not just those reachable from
  # START), so a cycle in a disconnected island is still caught (design doc
  # §6.2).
  @spec check_cycles(t()) :: [Violation.t()]
  defp check_cycles(%__MODULE__{nodes: nodes, edges: edges}) do
    node_index = build_node_index(nodes)
    adjacency = build_adjacency(edges, node_index)
    gateway_set = build_gateway_set(nodes)

    last_index = length(nodes) - 1

    {_visited, violations} =
      Enum.reduce(0..last_index//1, {MapSet.new(), []}, fn i, {visited, violations} ->
        if MapSet.member?(visited, i) do
          {visited, violations}
        else
          {new_visited, new_violations} =
            dfs_visit(i, adjacency, gateway_set, nodes, visited, MapSet.new())

          {new_visited, violations ++ new_violations}
        end
      end)

    violations
  end

  # PROVENANCE (historical, not current decision authority):
  # id -> first-occurrence 0-based index. On a repeated id, the first
  # occurrence wins and later occurrences are silently ignored here (matching
  # `graph.zig`'s `nodeIndex`'s linear-scan-returns-first-match behavior;
  # design doc §6.1 point 1). CHK-05 independently and unconditionally flags
  # the duplicate id itself, so this is never the only signal a caller sees.
  @spec build_node_index([Node.t()]) :: %{String.t() => non_neg_integer()}
  defp build_node_index(nodes) do
    nodes
    |> Enum.with_index()
    |> Enum.reduce(%{}, fn {node, index}, acc -> Map.put_new(acc, node.id, index) end)
  end

  # node index -> list of successor node indices, in edge-declaration order.
  # An edge where either endpoint fails to resolve via `node_index` (a
  # dangling edge) is excluded — it contributes no adjacency (design doc
  # §6.1 point 2). A self-loop (`source == target`) resolves to `u -> u` and
  # is included, not special-cased.
  @spec build_adjacency([Edge.t()], %{String.t() => non_neg_integer()}) ::
          %{non_neg_integer() => [non_neg_integer()]}
  defp build_adjacency(edges, node_index) do
    edges
    |> Enum.reduce(%{}, fn edge, acc ->
      with {:ok, source_idx} <- Map.fetch(node_index, edge.source),
           {:ok, target_idx} <- Map.fetch(node_index, edge.target) do
        Map.update(acc, source_idx, [target_idx], &[target_idx | &1])
      else
        :error -> acc
      end
    end)
    |> Map.new(fn {idx, targets} -> {idx, Enum.reverse(targets)} end)
  end

  # Every node's own list-position index whose node_type is a gateway type
  # (design doc §6.1 point 3) -- built from raw list position, not
  # `node_index`, since CHK-06's outer driver visits every position
  # 0..(length(nodes) - 1) directly (§6.2).
  @spec build_gateway_set([Node.t()]) :: MapSet.t(non_neg_integer())
  defp build_gateway_set(nodes) do
    nodes
    |> Enum.with_index()
    |> Enum.filter(fn {node, _index} -> node.node_type in @gateway_types end)
    |> Enum.map(fn {_node, index} -> index end)
    |> MapSet.new()
  end

  # One DFS call rooted at `u`. Returns `{visited, violations}` — `on_stack`
  # never propagates back to the caller: by the time this call returns, every
  # one of `u`'s outgoing edges has been processed and `u`'s presence on the
  # current root-to-leaf path is logically over (design doc §6.3 point 3).
  @spec dfs_visit(
          non_neg_integer(),
          %{non_neg_integer() => [non_neg_integer()]},
          MapSet.t(non_neg_integer()),
          [Node.t()],
          MapSet.t(non_neg_integer()),
          MapSet.t(non_neg_integer())
        ) :: {MapSet.t(non_neg_integer()), [Violation.t()]}
  defp dfs_visit(u, adjacency, gateway_set, nodes, visited, on_stack) do
    visited = MapSet.put(visited, u)
    on_stack = MapSet.put(on_stack, u)
    successors = Map.get(adjacency, u, [])

    Enum.reduce(successors, {visited, []}, fn v, {visited, violations} ->
      cond do
        MapSet.member?(on_stack, v) ->
          # Back-edge: v is an ancestor of u on the current path (or v == u,
          # the self-loop case). Permitted iff either endpoint is a gateway
          # node (design doc §6.3 step 2, §6.4).
          if MapSet.member?(gateway_set, u) or MapSet.member?(gateway_set, v) do
            {visited, violations}
          else
            u_id = Enum.at(nodes, u).id
            v_id = Enum.at(nodes, v).id

            violation = %Violation{
              code: :cycle_without_gateway,
              message:
                "Cycle detected: edge from node '#{u_id}' to node '#{v_id}' creates a cycle not passing through a gateway node"
            }

            {visited, violations ++ [violation]}
          end

        MapSet.member?(visited, v) ->
          # Cross/forward edge -- v already fully explored via another path,
          # not an ancestor relationship. Not a cycle.
          {visited, violations}

        true ->
          {new_visited, new_violations} =
            dfs_visit(v, adjacency, gateway_set, nodes, visited, on_stack)

          {new_visited, violations ++ new_violations}
      end
    end)
  end

  # --- CHK-09..CHK-12: per-node-type attribute checks (PD-05, REQ-029) ------

  # CHK-09: a HUMAN_TASK node must carry a non-empty (after trim) "role"
  # string attribute (design doc §4, §4.1).
  @spec check_human_task_role(t()) :: [Violation.t()]
  defp check_human_task_role(%__MODULE__{nodes: nodes}) do
    nodes
    |> Enum.filter(&(&1.node_type == :HUMAN_TASK))
    |> Enum.filter(&blank_or_missing_string?(&1.attributes, "role"))
    |> Enum.map(fn node ->
      %Violation{
        code: :missing_role,
        message: "Node '#{node.id}' (HUMAN_TASK) is missing a non-empty 'role' attribute"
      }
    end)
  end

  # CHK-10: a SERVICE_TASK node must carry a non-empty (after trim)
  # "endpoint" string attribute, UNLESS a non-empty (after trim) "service_id"
  # attribute is present instead -- mirrors
  # Letflow.Engine.ServiceTask.parse_config_from_node_attributes/1's own
  # {nil, nil} -> :missing_url_and_service_id condition (design doc §4, §4.1;
  # ISS-0104/GH#334).
  @spec check_service_task_endpoint(t()) :: [Violation.t()]
  defp check_service_task_endpoint(%__MODULE__{nodes: nodes}) do
    nodes
    |> Enum.filter(&(&1.node_type == :SERVICE_TASK))
    |> Enum.filter(&blank_or_missing_string?(&1.attributes, "endpoint"))
    |> Enum.filter(&blank_or_missing_string?(&1.attributes, "service_id"))
    # GH 2534 PR 7c-1 (design gh2534-7c-script-handler.md 4.2): a script binding is the third
    # alternative route; its own shape is CHK-10s below.
    |> Enum.filter(&(attribute_value(&1.attributes, "script_key") == nil))
    # T-2588 (pilot gap G2): a SERVICE_TASK bound to a platform function is a fourth
    # route, next to the HTTP endpoint, the catalogue service and the Lua script: it
    # carries no endpoint of its own.
    |> Enum.filter(&(attribute_value(&1.attributes, "platform_call") == nil))
    # T-3045 (D-204 P2a): a SERVICE_TASK bound to a MODULE function is a sixth route and
    # carries no endpoint of its own.
    |> Enum.filter(&(attribute_value(&1.attributes, "module_call") == nil))
    # T-2592 (pilot gap G4): a SERVICE_TASK bound to a NOTIFICATION is a fifth
    # route, next to the HTTP endpoint, the catalogue service, the Lua script and
    # the platform call: it carries no endpoint of its own.
    |> Enum.filter(&(attribute_value(&1.attributes, "notify") == nil))
    |> Enum.map(fn node ->
      %Violation{
        code: :missing_endpoint,
        message:
          "Node '#{node.id}' (SERVICE_TASK) is missing a non-empty 'endpoint' attribute " <>
            "(and no non-empty 'service_id' attribute is present as an alternative)"
      }
    end)
  end

  # CHK-10s (GH 2534 PR 7c-1, design gh2534-7c-script-handler.md 4.2): a SERVICE_TASK node
  # carrying "script_key" binds a tenant script: the key must match ^[a-z][a-z0-9_]{0,63}$, the
  # "script_version" must be an integer >= 1, and the node must not also carry a non-empty
  # "endpoint" or "service_id". Messages name the node id only (never the attribute values).
  # The ONE script-key rule is Letflow.Scripts.Validation.key?/1 (a leaf module: no back-edge
  # to Definitions, so no cycle; REVIEWER R5).

  @spec check_service_task_script_reference(t()) :: [Violation.t()]
  defp check_service_task_script_reference(%__MODULE__{nodes: nodes}) do
    nodes
    |> Enum.filter(&(&1.node_type == :SERVICE_TASK))
    |> Enum.reject(&(attribute_value(&1.attributes, "script_key") == nil))
    |> Enum.flat_map(fn node ->
      key = attribute_value(node.attributes, "script_key")
      version = attribute_value(node.attributes, "script_version")

      reference =
        if Letflow.Scripts.Validation.key?(key) and is_integer(version) and
             version >= 1 do
          []
        else
          [
            %Violation{
              code: :invalid_script_reference,
              message:
                "Node '#{node.id}' (SERVICE_TASK) has an invalid 'script_key'/'script_version' " <>
                  "pair (key ^[a-z][a-z0-9_]{0,63}$, version an integer >= 1)"
            }
          ]
        end

      conflict =
        if blank_or_missing_string?(node.attributes, "endpoint") and
             blank_or_missing_string?(node.attributes, "service_id") do
          []
        else
          [
            %Violation{
              code: :conflicting_service_task_routes,
              message:
                "Node '#{node.id}' (SERVICE_TASK) binds a script and also carries an " <>
                  "'endpoint' or 'service_id'"
            }
          ]
        end

      reference ++ conflict
    end)
  end

  # T-2588 (pilot gap G2): a platform-call node is a CLOSED catalogue call. It
  # must not also carry an outbound HTTP endpoint, a catalogue service id or a
  # script binding. Otherwise the runtime would parse the node as that other
  # route (ServiceTask.parse_config_from_node_attributes/1 ignores platform_call),
  # while the platform-call source rules would exempt it as a trusted step.
  # Messages name the node id only, never a URL or another attribute value.
  @spec check_service_task_platform_call_route(t()) :: [Violation.t()]
  defp check_service_task_platform_call_route(%__MODULE__{nodes: nodes}) do
    nodes
    |> Enum.filter(&(&1.node_type == :SERVICE_TASK))
    |> Enum.filter(&(attribute_value(&1.attributes, "platform_call") != nil))
    |> Enum.filter(fn node ->
      Enum.any?(
        ["endpoint", "service_id", "script_key"],
        &(attribute_value(node.attributes, &1) != nil)
      )
    end)
    |> Enum.map(fn node ->
      %Violation{
        code: :conflicting_platform_call_routes,
        message:
          "Node '#{node.id}' (SERVICE_TASK) binds a platform call and also carries an " <>
            "'endpoint', 'service_id' or 'script_key'"
      }
    end)
  end

  # T-3045 (D-204 P2a): a module-call node is a CLOSED catalogue call, like a platform-call
  # one: it carries no other route, so the runtime cannot dispatch the other route while the
  # source rules exempt the node as a trusted module step. One route per node, whichever route
  # attribute the second one is. Messages name the node id only, never an attribute value.
  @spec check_service_task_module_call_route(t()) :: [Violation.t()]
  defp check_service_task_module_call_route(%__MODULE__{nodes: nodes}) do
    nodes
    |> Enum.filter(&(&1.node_type == :SERVICE_TASK))
    |> Enum.filter(&(attribute_value(&1.attributes, "module_call") != nil))
    |> Enum.filter(fn node ->
      Enum.any?(
        [
          "endpoint",
          "service_id",
          "script_key",
          "platform_call",
          "notify",
          "entity_writes",
          "module_writes"
        ],
        &(attribute_value(node.attributes, &1) != nil)
      )
    end)
    |> Enum.map(fn node ->
      %Violation{
        code: :conflicting_module_call_routes,
        message:
          "Node '#{node.id}' (SERVICE_TASK) binds a module call and also carries another route " <>
            "attribute ('endpoint', 'service_id', 'script_key', 'platform_call', 'notify', " <>
            "'entity_writes' or 'module_writes')"
      }
    end)
  end

  # T-2592 (pilot gap G4): a SERVICE_TASK bound to a NOTIFICATION is a fifth route
  # (next to the HTTP endpoint, the catalogue service, the Lua script and the
  # platform call). The rules of the declaration live in
  # `Letflow.Definitions.NotifyCalls` -- ONE parse, shared with the dispatcher,
  # so a step that passed this check cannot be read differently at dispatch time.
  # Messages name the node id only, never a template key, an address or a value.
  #
  # The check runs over EVERY node that carries the attribute, not only over the
  # SERVICE_TASK ones: the node type is one of the rules the declaration states
  # (a notification step is a SERVICE_TASK), so a HUMAN_TASK carrying a `notify`
  # attribute is refused in the DRAFT, not only when the version is switched on.
  @spec check_notify(t()) :: [Violation.t()]
  defp check_notify(%__MODULE__{nodes: nodes}) do
    for node <- nodes,
        attribute_value(node.attributes, "notify") != nil,
        violation <- NotifyCalls.violations(node, nodes) do
      %Violation{
        code: violation.code,
        message: "Node '#{node.id}' carries an invalid 'notify' attribute (#{violation.code})"
      }
    end
  end

  # REQ-569 / GH #3246 (decision 0067 D9, slice F-1): a HUMAN_TASK node may name a form-validation
  # script with "validation_script_key" + "validation_script_version". Both or neither: the key must
  # match Letflow.Scripts.Validation.key?/1 and the version be an integer >= 1. The message names the
  # node id only (never the attribute values). Pure: it does not read the hook flag; activation does.
  @spec check_human_task_validation_reference(t()) :: [Violation.t()]
  defp check_human_task_validation_reference(%__MODULE__{nodes: nodes}) do
    nodes
    |> Enum.filter(&(&1.node_type == :HUMAN_TASK))
    |> Enum.filter(fn node ->
      attribute_value(node.attributes, "validation_script_key") != nil or
        attribute_value(node.attributes, "validation_script_version") != nil
    end)
    |> Enum.flat_map(fn node ->
      key = attribute_value(node.attributes, "validation_script_key")
      version = attribute_value(node.attributes, "validation_script_version")

      if Letflow.Scripts.Validation.key?(key) and is_integer(version) and version >= 1 do
        []
      else
        [
          %Violation{
            code: :invalid_script_reference,
            message:
              "Node '#{node.id}' (HUMAN_TASK) has an invalid 'validation_script_key'/" <>
                "'validation_script_version' pair (key ^[a-z][a-z0-9_]{0,63}$, version an " <>
                "integer >= 1, both present)"
          }
        ]
      end
    end)
  end

  # CHK-11: a SERVICE_TASK node's "timeout_ms" attribute must be an integer
  # (no numeric-string/float coercion, design doc §2's pinned value-type
  # table) in the inclusive range 1..300_000 (design doc §4.2).
  @spec check_service_task_timeout(t()) :: [Violation.t()]
  defp check_service_task_timeout(%__MODULE__{nodes: nodes}) do
    nodes
    |> Enum.filter(&(&1.node_type == :SERVICE_TASK))
    # GH 2534 PR 7c-1: a script-bound node ignores timeout_ms (the manifest's limits govern,
    # design 4.1), so CHK-11 does not apply to it.
    # T-2588 (pilot gap G2): a platform-call-bound node ignores it too: the call runs in
    # the step library's own durable dispatcher, not in the request.
    # T-2592 (pilot gap G4): a notification-bound node ignores it as well: the send runs
    # in the notification step's own runner, under the adapter's timeout.
    |> Enum.filter(
      &(attribute_value(&1.attributes, "script_key") == nil and
          attribute_value(&1.attributes, "platform_call") == nil and
          attribute_value(&1.attributes, "module_call") == nil and
          attribute_value(&1.attributes, "notify") == nil)
    )
    |> Enum.filter(&invalid_timeout?(&1.attributes))
    |> Enum.map(fn node ->
      value = attribute_value(node.attributes, "timeout_ms")

      %Violation{
        code: :invalid_timeout,
        message:
          "Node '#{node.id}' (SERVICE_TASK) has an invalid 'timeout_ms' attribute " <>
            "(#{inspect(value)}); must be an integer in 1..300000"
      }
    end)
  end

  # CHK-12: a TIMER node's "duration_iso8601" attribute must be a string
  # accepted by the ISO-8601 duration scan-forward parser (design doc §4.3).
  @spec check_timer_duration(t()) :: [Violation.t()]
  defp check_timer_duration(%__MODULE__{nodes: nodes}) do
    nodes
    |> Enum.filter(&(&1.node_type == :TIMER))
    |> Enum.filter(&invalid_duration?(&1.attributes))
    |> Enum.map(fn node ->
      value = attribute_value(node.attributes, "duration_iso8601")

      %Violation{
        code: :invalid_duration,
        message:
          "Node '#{node.id}' (TIMER) has an invalid 'duration_iso8601' attribute (#{inspect(value)})"
      }
    end)
  end

  # CHK-18: a SUB_PROCESS node's optional "interface" attribute, if present,
  # must be a well-formed interface contract (inputs/outputs entry lists,
  # each entry a well-formed {name, json_schema, required} tuple with a
  # well-formed json_schema) -- delegated entirely to
  # `Letflow.Definitions.SubProcessInterface.validate_node_interface/2`
  # (REQ-032 design doc §4). One check function producing up to 6 distinct
  # codes, not 6 separate one-code-per-check functions -- a deliberate
  # divergence from CHK-09..17's "one check, one code" convention, since the
  # 6 codes form a dependency chain within a single parse (design doc §4).
  # No-op on a node of any other type.
  @spec check_sub_process_interface(t()) :: [Violation.t()]
  defp check_sub_process_interface(%__MODULE__{nodes: nodes}) do
    nodes
    |> Enum.filter(&(&1.node_type == :SUB_PROCESS))
    |> Enum.flat_map(fn node ->
      Letflow.Definitions.SubProcessInterface.validate_node_interface(node.id, node.attributes)
    end)
  end

  # CHK-18s (T-3463): a SUB_PROCESS node carries NO route attribute. A child is reached by
  # its `definition_name` and has no dispatch of its own, so `endpoint`, `service_id` and
  # `script_key` -- the routes of a SERVICE_TASK -- would route nothing on it. The rule is
  # DEFENCE IN DEPTH beside the notify / platform_call / module_call node-type fences
  # (`Letflow.Definitions.SubProcessRoutes` owns it, and the four switch-on doors ask the
  # same rule). Messages name the node id only, never an attribute value.
  @spec check_sub_process_routes(t()) :: [Violation.t()]
  defp check_sub_process_routes(%__MODULE__{nodes: nodes}) do
    nodes
    |> Enum.filter(&(&1.node_type == :SUB_PROCESS))
    |> Enum.flat_map(fn node ->
      for violation <- SubProcessRoutes.violations(node) do
        %Violation{
          code: violation.code,
          message:
            "Node '#{node.id}' (SUB_PROCESS) carries an 'endpoint', 'service_id' or " <>
              "'script_key' attribute (#{violation.code})"
        }
      end
    end)
  end

  # CHK-20: a HUMAN_TASK node's optional "form_schema" attribute's
  # x-ui.visible_when/x-ui.computed/x-ui.cross_field_validation keys, if
  # present, must be well-formed, in-scope Letflow.Engine.Expr expressions
  # with no computed-field reference cycle -- delegated entirely to
  # Letflow.Definitions.FormSchemaExpressions (REQ-291). Filtered to
  # HUMAN_TASK nodes only, the only node type
  # Letflow.Engine.TaskActivation ever resolves a form_schema for. No-op on
  # a node of any other type, an absent form_schema, or a form_schema that
  # fails JsonSchemaShape.check/1 (that failure is reported at activation
  # time instead, per REQ-273).
  @spec check_form_schema_expressions(t()) :: [Violation.t()]
  defp check_form_schema_expressions(%__MODULE__{nodes: nodes}) do
    nodes
    |> Enum.filter(&(&1.node_type == :HUMAN_TASK))
    |> Enum.flat_map(fn node ->
      Letflow.Definitions.FormSchemaExpressions.validate_node_form_schema(
        node.id,
        node.attributes
      )
    end)
  end

  # CHK-29 (GH #2587 PR A1b, design gh2587-req499-pr-a-prerequisites.md 2A.3): no HUMAN_TASK
  # form x-ui expression, SERVICE_TASK endpoint/body_template placeholder or SUB_PROCESS
  # interface entry may name the reserved engine namespace (code
  # :expression_references_reserved_variable) -- delegated entirely to
  # Letflow.Definitions.ReservedReferences, the CHK-18/CHK-20 delegation shape. The same
  # module is re-run at every activation path (Letflow.Definitions.check_reserved_references/1).
  @spec check_reserved_node_references(t()) :: [Violation.t()]
  defp check_reserved_node_references(%__MODULE__{} = graph) do
    graph
    |> Letflow.Definitions.ReservedReferences.node_references()
    |> Letflow.Definitions.ReservedReferences.violations()
  end

  # CHK-21: a HUMAN_TASK node's optional escalation attributes are
  # co-required — both escalation_timer_duration and escalation_role must
  # be present or both absent. When present, escalation_timer_duration must
  # be a valid ISO-8601 duration string (same parser as CHK-12). "P0D" is
  # accepted, consistent with CHK-12's own treatment of that edge case
  # (OQ-1 in req396 design doc).
  @spec check_human_task_escalation(t()) :: [Violation.t()]
  defp check_human_task_escalation(%__MODULE__{nodes: nodes}) do
    nodes
    |> Enum.filter(&(&1.node_type == :HUMAN_TASK))
    |> Enum.flat_map(&human_task_escalation_violations(&1, &1.attributes || %{}))
  end

  # `attributes` is documented as `map() | nil` with string keys, but a node
  # built from the wire-contract shape (`attributes: string | null`, e.g. a
  # JSON-encoded string) can reach here un-decoded -- the `is_map/1` guard is
  # a defensive belt-and-suspenders check so this helper stays total (never
  # raises) even when handed something other than a map. A non-map value is
  # treated as "escalation attributes absent," the same disposition as the
  # `cond`'s own `true -> []` branch below for a map with neither field set.
  @spec human_task_escalation_violations(Node.t(), map() | nil | term()) :: [Violation.t()]
  defp human_task_escalation_violations(node, attrs) when is_map(attrs) do
    raw_duration = Map.get(attrs, "escalation_timer_duration")
    raw_role = Map.get(attrs, "escalation_role")
    has_duration = not is_nil(raw_duration)
    has_role = not is_nil(raw_role) and is_binary(raw_role) and String.trim(raw_role) != ""

    cond do
      has_duration and is_binary(raw_duration) and not valid_iso8601_duration?(raw_duration) ->
        [
          %Violation{
            code: :invalid_escalation_timer,
            message:
              "Node '#{node.id}' (HUMAN_TASK) has an invalid 'escalation_timer_duration' attribute (#{inspect(raw_duration)}); must be a valid ISO-8601 duration string"
          }
        ]

      has_duration and not has_role ->
        [
          %Violation{
            code: :missing_escalation_role,
            message:
              "Node '#{node.id}' (HUMAN_TASK) has 'escalation_timer_duration' but is missing a non-empty 'escalation_role' attribute"
          }
        ]

      not has_duration and not is_nil(raw_role) ->
        [
          %Violation{
            code: :missing_escalation_timer_duration,
            message:
              "Node '#{node.id}' (HUMAN_TASK) has 'escalation_role' but is missing 'escalation_timer_duration'"
          }
        ]

      true ->
        []
    end
  end

  defp human_task_escalation_violations(_node, _attrs), do: []

  # CHK-28 (REQ-494 design §6.1): a HUMAN_TASK node's optional reminder
  # attributes. Two independent parts, each yielding at most one violation
  # (first matching rule wins): the co-required
  # reminder_timer_duration/reminder_role pair (stricter than CHK-21 -- a
  # non-binary duration is invalid), and the optional
  # reminder_repeat_interval/reminder_repeat_count recurrence, which needs the
  # pair, a fixed-length positive interval (parse_reminder_repeat_interval/1)
  # and an integer count in 1..50. `nil` is treated as absent. Reminder keys on
  # other node types are ignored (the emitter is HUMAN_TASK-only).
  @spec check_human_task_reminder(t()) :: [Violation.t()]
  defp check_human_task_reminder(%__MODULE__{nodes: nodes}) do
    nodes
    |> Enum.filter(&(&1.node_type == :HUMAN_TASK))
    |> Enum.flat_map(&human_task_reminder_violations(&1, &1.attributes || %{}))
  end

  # Non-map attributes -> [] for the same totality reason as
  # human_task_escalation_violations/2 above.
  @spec human_task_reminder_violations(Node.t(), map() | nil | term()) :: [Violation.t()]
  defp human_task_reminder_violations(node, attrs) when is_map(attrs) do
    reminder_pair_violations(node, attrs) ++ reminder_repeat_violations(node, attrs)
  end

  defp human_task_reminder_violations(_node, _attrs), do: []

  @spec reminder_pair_violations(Node.t(), map()) :: [Violation.t()]
  defp reminder_pair_violations(node, attrs) do
    raw_duration = Map.get(attrs, "reminder_timer_duration")
    raw_role = Map.get(attrs, "reminder_role")
    has_role = is_binary(raw_role) and String.trim(raw_role) != ""

    cond do
      not is_nil(raw_duration) and
          not (is_binary(raw_duration) and valid_iso8601_duration?(raw_duration)) ->
        [
          %Violation{
            code: :invalid_reminder_timer,
            message:
              "Node '#{node.id}' (HUMAN_TASK) has an invalid 'reminder_timer_duration' attribute (#{inspect(raw_duration)}); must be a valid ISO-8601 duration string"
          }
        ]

      not is_nil(raw_duration) and not has_role ->
        [
          %Violation{
            code: :missing_reminder_role,
            message:
              "Node '#{node.id}' (HUMAN_TASK) has 'reminder_timer_duration' but is missing a non-empty 'reminder_role' attribute"
          }
        ]

      is_nil(raw_duration) and not is_nil(raw_role) ->
        [
          %Violation{
            code: :missing_reminder_timer_duration,
            message:
              "Node '#{node.id}' (HUMAN_TASK) has 'reminder_role' but is missing 'reminder_timer_duration'"
          }
        ]

      true ->
        []
    end
  end

  @spec reminder_repeat_violations(Node.t(), map()) :: [Violation.t()]
  defp reminder_repeat_violations(node, attrs) do
    interval = Map.get(attrs, "reminder_repeat_interval")
    count = Map.get(attrs, "reminder_repeat_count")

    reason =
      cond do
        is_nil(interval) and is_nil(count) ->
          nil

        is_nil(Map.get(attrs, "reminder_timer_duration")) or
            is_nil(Map.get(attrs, "reminder_role")) ->
          "'reminder_repeat_interval'/'reminder_repeat_count' require both 'reminder_timer_duration' and 'reminder_role'"

        not is_nil(count) and is_nil(interval) ->
          "has 'reminder_repeat_count' but is missing 'reminder_repeat_interval'"

        not is_nil(interval) and parse_reminder_repeat_interval(interval) == :error ->
          "has an invalid 'reminder_repeat_interval' (#{inspect(interval)}); only fixed-length units (W, D, H, M after T, S) greater than zero are allowed"

        not is_nil(count) and not (is_integer(count) and count in 1..50) ->
          "has an invalid 'reminder_repeat_count' (#{inspect(count)}); must be an integer from 1 to 50"

        true ->
          nil
      end

    case reason do
      nil ->
        []

      reason ->
        [
          %Violation{
            code: :invalid_reminder_repeat,
            message: "Node '#{node.id}' (HUMAN_TASK) #{reason}"
          }
        ]
    end
  end

  # CHK-25 (REQ-461 check 1, REQ-459 design section 1.2): the optional
  # "required_outputs" attribute is a list of non-empty strings without
  # duplicates, and is only legal on a HUMAN_TASK. One violation per defect;
  # a `null` value is treated as absent (same as CHK-21). Shape only -- that
  # each key has a variable_schema is SemanticValidation's check 2.
  @spec check_required_outputs(t()) :: [Violation.t()]
  defp check_required_outputs(%__MODULE__{nodes: nodes}) do
    Enum.flat_map(nodes, fn node ->
      raw = if is_map(node.attributes), do: Map.get(node.attributes, "required_outputs")
      required_outputs_violations(node, raw)
    end)
  end

  @spec required_outputs_violations(Node.t(), term()) :: [Violation.t()]
  defp required_outputs_violations(_node, nil), do: []

  defp required_outputs_violations(%Node{node_type: :HUMAN_TASK} = node, raw)
       when is_list(raw) do
    entry_violations =
      raw
      |> Enum.reject(&(is_binary(&1) and String.trim(&1) != ""))
      |> Enum.map(fn entry ->
        %Violation{
          code: :invalid_required_outputs,
          message:
            "Node '#{node.id}' (HUMAN_TASK) has an invalid 'required_outputs' entry (#{inspect(entry)}); every entry must be a non-empty string"
        }
      end)

    duplicate_violations =
      raw
      |> Enum.filter(&is_binary/1)
      |> Enum.frequencies()
      |> Enum.filter(fn {_key, count} -> count > 1 end)
      |> Enum.map(&elem(&1, 0))
      |> Enum.sort()
      |> Enum.map(fn key ->
        %Violation{
          code: :invalid_required_outputs,
          message:
            "Node '#{node.id}' (HUMAN_TASK) lists duplicate 'required_outputs' key '#{key}'"
        }
      end)

    entry_violations ++ duplicate_violations
  end

  defp required_outputs_violations(%Node{node_type: :HUMAN_TASK} = node, raw) do
    [
      %Violation{
        code: :invalid_required_outputs,
        message:
          "Node '#{node.id}' (HUMAN_TASK) has an invalid 'required_outputs' attribute (#{inspect(raw)}); must be a list of non-empty strings"
      }
    ]
  end

  defp required_outputs_violations(%Node{} = node, _raw) do
    [
      %Violation{
        code: :required_outputs_on_non_human_task,
        message:
          "Node '#{node.id}' (#{node.node_type}) has a 'required_outputs' attribute; it is only allowed on a HUMAN_TASK"
      }
    ]
  end

  # Decision 0093 F1: `required_permission` names one known tenant-scope
  # permission and is legal only on a HUMAN_TASK. The permission name is data;
  # look it up in Authorization's closed set instead of creating an atom from it.
  @spec check_required_permission(t()) :: [Violation.t()]
  defp check_required_permission(%__MODULE__{nodes: nodes}) do
    Enum.flat_map(nodes, fn node ->
      case node.attributes do
        attrs when is_map(attrs) ->
          case Map.fetch(attrs, "required_permission") do
            {:ok, raw} -> required_permission_violations(node, raw)
            :error -> []
          end

        _no_attributes ->
          []
      end
    end)
  end

  @spec required_permission_violations(Node.t(), term()) :: [Violation.t()]
  defp required_permission_violations(%Node{node_type: :HUMAN_TASK} = node, raw) do
    permission =
      if is_binary(raw),
        do: Enum.find(Authorization.permissions(), &(Atom.to_string(&1) == raw)),
        else: nil

    if is_atom(permission) and Authorization.permission_scope(permission) == :tenant do
      []
    else
      [
        %Violation{
          code: :invalid_required_permission,
          message:
            "Node '#{node.id}' (HUMAN_TASK) has an invalid 'required_permission' attribute (#{inspect(raw)}); must name a known tenant-scope permission"
        }
      ]
    end
  end

  defp required_permission_violations(%Node{} = node, _raw) do
    [
      %Violation{
        code: :required_permission_on_non_human_task,
        message:
          "Node '#{node.id}' (#{node.node_type}) has a 'required_permission' attribute; it is only allowed on a HUMAN_TASK"
      }
    ]
  end

  # CHK-26 (REQ-464 checks 1 and 2, REQ-459 design section 1.2): the optional
  # "distinct_from" attribute. A `null` value is treated as absent (same as
  # CHK-25). On a non-HUMAN_TASK node the key is a violation; on a HUMAN_TASK
  # it must be a list of non-empty strings, no duplicates, never the node's own
  # id, and every entry must name a HUMAN_TASK node of this definition. One
  # violation per defect; an entry flagged for shape/self is not also checked
  # for existence.
  @spec check_distinct_from(t()) :: [Violation.t()]
  defp check_distinct_from(%__MODULE__{nodes: nodes}) do
    by_id = nodes |> unique_nodes() |> Map.new(&{&1.id, &1})

    Enum.flat_map(nodes, fn node ->
      raw = if is_map(node.attributes), do: Map.get(node.attributes, "distinct_from")
      distinct_from_violations(node, raw, by_id)
    end)
  end

  @spec distinct_from_violations(Node.t(), term(), %{String.t() => Node.t()}) :: [Violation.t()]
  defp distinct_from_violations(_node, nil, _by_id), do: []

  defp distinct_from_violations(%Node{node_type: :HUMAN_TASK} = node, raw, by_id)
       when is_list(raw) do
    entry_violations =
      raw
      |> Enum.reject(&(is_binary(&1) and String.trim(&1) != ""))
      |> Enum.map(fn entry ->
        %Violation{
          code: :invalid_distinct_from,
          message:
            "Node '#{node.id}' (HUMAN_TASK) has an invalid 'distinct_from' entry (#{inspect(entry)}); every entry must be a non-empty string"
        }
      end)

    duplicate_violations =
      raw
      |> Enum.filter(&is_binary/1)
      |> Enum.frequencies()
      |> Enum.filter(fn {_id, count} -> count > 1 end)
      |> Enum.map(&elem(&1, 0))
      |> Enum.sort()
      |> Enum.map(fn id ->
        %Violation{
          code: :invalid_distinct_from,
          message: "Node '#{node.id}' (HUMAN_TASK) lists duplicate 'distinct_from' id '#{id}'"
        }
      end)

    listed_violations =
      raw
      |> Enum.filter(&(is_binary(&1) and String.trim(&1) != ""))
      |> Enum.uniq()
      |> Enum.flat_map(&distinct_from_target_violations(node, &1, by_id))

    entry_violations ++ duplicate_violations ++ listed_violations
  end

  defp distinct_from_violations(%Node{node_type: :HUMAN_TASK} = node, raw, _by_id) do
    [
      %Violation{
        code: :invalid_distinct_from,
        message:
          "Node '#{node.id}' (HUMAN_TASK) has an invalid 'distinct_from' attribute (#{inspect(raw)}); must be a list of node ids"
      }
    ]
  end

  defp distinct_from_violations(%Node{} = node, _raw, _by_id) do
    [
      %Violation{
        code: :distinct_from_on_non_human_task,
        message:
          "Node '#{node.id}' (#{node.node_type}) has a 'distinct_from' attribute; it is only allowed on a HUMAN_TASK"
      }
    ]
  end

  @spec distinct_from_target_violations(Node.t(), String.t(), %{String.t() => Node.t()}) ::
          [Violation.t()]
  defp distinct_from_target_violations(%Node{id: id}, id, _by_id) do
    [
      %Violation{
        code: :distinct_from_self_reference,
        message: "Node '#{id}' (HUMAN_TASK) lists itself in distinct_from"
      }
    ]
  end

  defp distinct_from_target_violations(node, other, by_id) do
    case Map.fetch(by_id, other) do
      :error ->
        [
          %Violation{
            code: :distinct_from_unknown_node,
            message:
              "Node '#{node.id}' (HUMAN_TASK) lists '#{other}' in distinct_from, but no node '#{other}' exists in this definition"
          }
        ]

      {:ok, %Node{node_type: :HUMAN_TASK}} ->
        []

      {:ok, %Node{node_type: type}} ->
        [
          %Violation{
            code: :distinct_from_not_human_task,
            message:
              "Node '#{node.id}' (HUMAN_TASK) lists '#{other}' in distinct_from, but '#{other}' is a #{type}, not a HUMAN_TASK"
          }
        ]
    end
  end

  # CHK-27 (REQ-464 check 3, REQ-459 design section 1.5 relation table): a
  # listed node L must not be reachable only AFTER the listing node N (path
  # N -> L and no path L -> N). L before N, a rework loop (both ways) and
  # parallel / mutually exclusive branches (neither way) pass. Only well-formed
  # entries that name an existing HUMAN_TASK other than N are examined (the
  # rest are CHK-26's); a node unreachable from START has no path either way
  # and passes (CHK-22 reports it). Reachability is the forward closure over
  # resolved edges (`flow_adjacency/3` + `walk/2`, as CHK-22), computed once per
  # listing node and per distinct listed node.
  @spec check_distinct_from_position(t()) :: [Violation.t()]
  defp check_distinct_from_position(%__MODULE__{nodes: nodes, edges: edges}) do
    by_id = nodes |> unique_nodes() |> Map.new(&{&1.id, &1})

    listings =
      for node <- unique_nodes(nodes),
          node.node_type == :HUMAN_TASK,
          is_map(node.attributes),
          is_list(raw = Map.get(node.attributes, "distinct_from")),
          other <- raw |> Enum.filter(&is_binary/1) |> Enum.uniq(),
          other != node.id,
          match?(%Node{node_type: :HUMAN_TASK}, Map.get(by_id, other)),
          do: {node.id, other}

    if listings == [] do
      []
    else
      adjacency = flow_adjacency(nodes, edges, :forward)

      reach =
        listings
        |> Enum.flat_map(&Tuple.to_list/1)
        |> Enum.uniq()
        |> Map.new(&{&1, walk([&1], adjacency)})

      for {id, other} <- listings,
          MapSet.member?(reach[id], other),
          not MapSet.member?(reach[other], id) do
        %Violation{
          code: :distinct_from_downstream_only,
          message:
            "Node '#{id}' (HUMAN_TASK) lists '#{other}' in distinct_from, but '#{other}' is reachable only after '#{id}'"
        }
      end
    end
  end

  # `attributes` is documented as `map() | nil` with string keys (design doc
  # §2) -- the `is_map/1` guard is a defensive belt-and-suspenders check so
  # these helpers stay total (never raise) even if a caller ever hands in
  # something else, rather than relying solely on the documented contract.
  @spec blank_or_missing_string?(map() | nil, String.t()) :: boolean()
  defp blank_or_missing_string?(attributes, key) when is_map(attributes) do
    case Map.get(attributes, key) do
      value when is_binary(value) -> String.trim(value) == ""
      _other -> true
    end
  end

  defp blank_or_missing_string?(_attributes, _key), do: true

  @spec invalid_timeout?(map() | nil) :: boolean()
  defp invalid_timeout?(attributes) when is_map(attributes) do
    case Map.get(attributes, "timeout_ms") do
      value when is_integer(value) -> value < 1 or value > 300_000
      _other -> true
    end
  end

  defp invalid_timeout?(_attributes), do: true

  @spec invalid_duration?(map() | nil) :: boolean()
  defp invalid_duration?(attributes) when is_map(attributes) do
    case Map.get(attributes, "duration_iso8601") do
      value when is_binary(value) -> not valid_iso8601_duration?(value)
      _other -> true
    end
  end

  defp invalid_duration?(_attributes), do: true

  @spec attribute_value(map() | nil, String.t()) :: term()
  defp attribute_value(attributes, key) when is_map(attributes), do: Map.get(attributes, key)
  defp attribute_value(_attributes, _key), do: nil

  # --- ISO-8601 duration scan-forward parser (design doc §4.3) --------------

  @duration_date_units ["Y", "M", "W", "D"]
  @duration_time_units ["H", "M", "S"]

  # A duration string is valid iff: it contains no fractional ('.'/',')
  # character anywhere; it starts with literal 'P'; the remainder splits on
  # the first 'T' (if any) into a date_part and, only if 'T' was present, a
  # non-empty time_part; date_part scans as zero-or-more ordered
  # <digits><unit> tokens from Y,M,W,D with no leftover characters;
  # time_part (if 'T' was present) scans the same way against H,M,S and must
  # contain at least one token; if no 'T' was present, date_part itself must
  # contain at least one token. `P0D` is explicitly valid (design doc §4.3).
  @spec valid_iso8601_duration?(String.t()) :: boolean()
  defp valid_iso8601_duration?(str) do
    cond do
      String.contains?(str, ".") or String.contains?(str, ",") ->
        false

      not String.starts_with?(str, "P") ->
        false

      true ->
        str
        |> String.slice(1, String.length(str) - 1)
        |> valid_duration_remainder?()
    end
  end

  @spec valid_duration_remainder?(String.t()) :: boolean()
  defp valid_duration_remainder?(remainder) do
    case String.split(remainder, "T", parts: 2) do
      [date_part] ->
        case scan_duration_tokens(date_part, @duration_date_units) do
          :error -> false
          count -> count > 0
        end

      [date_part, time_part] ->
        time_part != "" and valid_duration_date_and_time?(date_part, time_part)
    end
  end

  @spec valid_duration_date_and_time?(String.t(), String.t()) :: boolean()
  defp valid_duration_date_and_time?(date_part, time_part) do
    date_ok? =
      case scan_duration_tokens(date_part, @duration_date_units) do
        :error -> false
        _count -> true
      end

    time_ok? =
      case scan_duration_tokens(time_part, @duration_time_units) do
        :error -> false
        count -> count > 0
      end

    date_ok? and time_ok?
  end

  # --- REQ-187 design doc §2 -- parse_iso8601_duration/1 --------------------

  # Fixed-length calendar approximation (flagged assumption, REQ-187 design
  # doc §2): no real calendar-month/leap-year arithmetic -- Y=365d,
  # M(date part)=30d, W=7d, D=1d, H=3600s, M(time part)=60s, S=1s. Blast
  # radius of getting this wrong is contained entirely to this one function
  # (its @spec and every call site stay identical either way).
  @duration_date_unit_seconds %{
    "Y" => 365 * 86_400,
    "M" => 30 * 86_400,
    "W" => 7 * 86_400,
    "D" => 86_400
  }
  @duration_time_unit_seconds %{"H" => 3600, "M" => 60, "S" => 1}

  @doc """
  Converts a valid ISO-8601 duration string (as already validated by
  `valid_iso8601_duration?/1`'s own grammar, CHK-12) into a total number of
  seconds, using the fixed-length calendar convention documented above.
  Pure -- no clock, no I/O. Returns `:error` for any string
  `valid_iso8601_duration?/1` itself would reject (defensive-only: CHK-12
  already rejects an invalid `duration_iso8601` at definition-approval time,
  so a `:TIMER` node reaching this function with one should be
  unreachable). Only ever called by `Letflow.Engine` (the impure caller),
  never by `Letflow.Engine.Transition` (design doc §2).
  """
  @spec parse_iso8601_duration(String.t()) :: {:ok, seconds :: non_neg_integer()} | :error
  def parse_iso8601_duration(str) when is_binary(str) do
    if valid_iso8601_duration?(str) do
      remainder = String.slice(str, 1, String.length(str) - 1)

      case String.split(remainder, "T", parts: 2) do
        [date_part] ->
          date_part
          |> scan_duration_seconds(@duration_date_units, @duration_date_unit_seconds)
          |> wrap_seconds()

        [date_part, time_part] ->
          with {:ok, date_seconds} <-
                 date_part
                 |> scan_duration_seconds(@duration_date_units, @duration_date_unit_seconds)
                 |> wrap_seconds(),
               {:ok, time_seconds} <-
                 time_part
                 |> scan_duration_seconds(@duration_time_units, @duration_time_unit_seconds)
                 |> wrap_seconds() do
            {:ok, date_seconds + time_seconds}
          end
      end
    else
      :error
    end
  end

  def parse_iso8601_duration(_str), do: :error

  @doc """
  REQ-494 design §6.2 -- parses a HUMAN_TASK's `reminder_repeat_interval`
  into a positive number of seconds. Returns `{:ok, seconds}` iff the value
  is a binary that `valid_iso8601_duration?/1` accepts, whose date part (the
  text between `P` and the first `T`, or after `P` when there is no `T`)
  contains neither `"Y"` nor `"M"`, and whose total is greater than zero;
  `:error` otherwise. The explicit Y/M rejection is load-bearing:
  `parse_iso8601_duration/1` silently maps `Y` to 365 days and date-part `M`
  to 30 days, which a recurrence interval must not do. `"PT1M"` (minutes)
  is accepted. The single shared source for CHK-28 and
  `Letflow.Engine`'s reminder arm, so the two cannot drift. Pure.
  """
  @spec parse_reminder_repeat_interval(term()) :: {:ok, pos_integer()} | :error
  def parse_reminder_repeat_interval(value) when is_binary(value) do
    date_part =
      value
      |> String.slice(1, String.length(value))
      |> String.split("T", parts: 2)
      |> hd()

    with true <- valid_iso8601_duration?(value),
         false <- String.contains?(date_part, ["Y", "M"]),
         {:ok, seconds} when seconds > 0 <- parse_iso8601_duration(value) do
      {:ok, seconds}
    else
      _ -> :error
    end
  end

  def parse_reminder_repeat_interval(_value), do: :error

  @spec wrap_seconds(non_neg_integer() | :error) :: {:ok, non_neg_integer()} | :error
  defp wrap_seconds(:error), do: :error
  defp wrap_seconds(seconds) when is_integer(seconds), do: {:ok, seconds}

  # Same scan-forward shape as scan_duration_tokens/3 below, accumulating
  # seconds (via unit_seconds) instead of a bare token count -- kept as a
  # parallel pass over the same already-validated grammar rather than
  # threading a second accumulator through scan_duration_tokens/3 itself,
  # so that function's own @spec (a bare token count for validation) stays
  # unchanged for its one existing caller, valid_duration_remainder?/1.
  @spec scan_duration_seconds(String.t(), [String.t()], %{String.t() => non_neg_integer()}) ::
          non_neg_integer() | :error
  defp scan_duration_seconds(str, remaining_units, unit_seconds),
    do: scan_duration_seconds(str, remaining_units, unit_seconds, 0)

  @spec scan_duration_seconds(
          String.t(),
          [String.t()],
          %{String.t() => non_neg_integer()},
          non_neg_integer()
        ) :: non_neg_integer() | :error
  defp scan_duration_seconds("", _remaining_units, _unit_seconds, acc), do: acc

  defp scan_duration_seconds(str, remaining_units, unit_seconds, acc) do
    case Regex.run(~r/^([0-9]+)([A-Za-z])/, str) do
      [match, digits, unit] ->
        case Enum.split_while(remaining_units, &(&1 != unit)) do
          {_before, [^unit | rest_units]} ->
            rest_str =
              String.slice(str, String.length(match), String.length(str) - String.length(match))

            seconds = String.to_integer(digits) * Map.fetch!(unit_seconds, unit)
            scan_duration_seconds(rest_str, rest_units, unit_seconds, acc + seconds)

          {_before, []} ->
            :error
        end

      nil ->
        :error
    end
  end

  # Scans `str` left to right for zero or more <digits><unit> tokens against
  # `remaining_units` (an ordered list of single-character unit strings, e.g.
  # `["Y", "M", "W", "D"]`), where units present must appear in that relative
  # order with no repeats and any not present are simply skipped (they're
  # optional). Returns the number of tokens matched once `str` is fully
  # consumed, or `:error` if `str` contains any leftover/unrecognized
  # characters, an out-of-order unit, or a repeated unit.
  @spec scan_duration_tokens(String.t(), [String.t()]) :: non_neg_integer() | :error
  defp scan_duration_tokens(str, remaining_units),
    do: scan_duration_tokens(str, remaining_units, 0)

  @spec scan_duration_tokens(String.t(), [String.t()], non_neg_integer()) ::
          non_neg_integer() | :error
  defp scan_duration_tokens("", _remaining_units, count), do: count

  defp scan_duration_tokens(str, remaining_units, count) do
    case Regex.run(~r/^([0-9]+)([A-Za-z])/, str) do
      [match, _digits, unit] ->
        case Enum.split_while(remaining_units, &(&1 != unit)) do
          {_before, [^unit | rest_units]} ->
            rest_str =
              String.slice(str, String.length(match), String.length(str) - String.length(match))

            scan_duration_tokens(rest_str, rest_units, count + 1)

          {_before, []} ->
            :error
        end

      nil ->
        :error
    end
  end

  # --- CHK-13..CHK-17: edge-condition/CEL checks (PD-06, REQ-029) -----------

  # CHK-13: a non-default outgoing edge from an EXCLUSIVE_GATEWAY must have a
  # non-empty (after trim) condition (design doc §5.1).
  @spec check_gateway_condition_presence(t()) :: [Violation.t()]
  defp check_gateway_condition_presence(%__MODULE__{nodes: nodes, edges: edges}) do
    node_index = build_node_index(nodes)

    edges
    |> Enum.filter(fn edge ->
      exclusive_gateway_source?(nodes, node_index, edge) and edge.is_default != true and
        blank_condition?(edge.condition)
    end)
    |> Enum.map(fn edge ->
      %Violation{
        code: :missing_edge_condition,
        message:
          "Edge '#{edge.id}' is a non-default outgoing edge from an EXCLUSIVE_GATEWAY and requires a non-empty condition"
      }
    end)
  end

  # CHK-14: every edge whose source is neither a non-default EXCLUSIVE_GATEWAY
  # outgoing edge nor a HUMAN_TASK outgoing edge must have a null condition
  # (design doc §5.1, `iss-0056-human-task-fallback-edge-validation.md` §3.2).
  # Renamed from `check_non_gateway_condition_absence/1` -- that name became
  # misleading once a HUMAN_TASK (non-gateway) source is also permitted to
  # carry a condition.
  @spec check_unpermitted_edge_condition(t()) :: [Violation.t()]
  defp check_unpermitted_edge_condition(%__MODULE__{nodes: nodes, edges: edges}) do
    node_index = build_node_index(nodes)

    edges
    |> Enum.filter(fn edge ->
      not ((exclusive_gateway_source?(nodes, node_index, edge) and edge.is_default != true) or
             human_task_source?(nodes, node_index, edge)) and edge.condition != nil
    end)
    |> Enum.map(fn edge ->
      %Violation{
        code: :unexpected_edge_condition,
        message:
          "Edge '#{edge.id}' is not a non-default EXCLUSIVE_GATEWAY outgoing edge or a " <>
            "HUMAN_TASK outgoing edge and must not have a condition"
      }
    end)
  end

  # CHK-15: is_default and a non-null condition must never coexist, on any
  # edge regardless of source node type -- deliberately unscoped, checked
  # independently of (and able to co-fire with) CHK-14 (design doc §5.1).
  @spec check_default_condition_conflict(t()) :: [Violation.t()]
  defp check_default_condition_conflict(%__MODULE__{edges: edges}) do
    edges
    |> Enum.filter(&(&1.is_default == true and &1.condition != nil))
    |> Enum.map(fn edge ->
      %Violation{
        code: :default_with_condition,
        message: "Edge '#{edge.id}' is marked is_default but also has a non-null condition"
      }
    end)
  end

  # CHK-16: at most one default outgoing edge per EXCLUSIVE_GATEWAY source
  # node -- the first default edge in declaration order is legal, every
  # subsequent one from the same gateway is a violation (mirrors CHK-05's "N
  # occurrences -> N-1 violations" convention, design doc §5.3).
  @spec check_single_default_edge(t()) :: [Violation.t()]
  defp check_single_default_edge(%__MODULE__{nodes: nodes, edges: edges}) do
    node_index = build_node_index(nodes)

    edges
    |> Enum.filter(&exclusive_gateway_source?(nodes, node_index, &1))
    |> Enum.group_by(&Map.fetch!(node_index, &1.source))
    |> Enum.flat_map(fn {gateway_idx, gateway_edges} ->
      gateway_edges
      |> Enum.filter(&(&1.is_default == true))
      |> Enum.drop(1)
      |> Enum.map(fn edge ->
        gateway_id = Enum.at(nodes, gateway_idx).id

        %Violation{
          code: :multiple_default_edges,
          message:
            "Edge '#{edge.id}' is an additional default edge from EXCLUSIVE_GATEWAY node " <>
              "'#{gateway_id}'; only one default edge is permitted per gateway"
        }
      end)
    end)
  end

  # CHK-17: every edge with a present (non-nil, non-blank) condition must be
  # syntactically valid CEL, checked unconditionally regardless of whether
  # the edge was "allowed" to have a condition at all (design doc §5.1).
  #
  # REQ-288: routes through Letflow.Engine.Expr.translate_cel_to_expr/1 ->
  # parse_strict/1 (the real grammar) instead of valid_cel_syntax?/1 (a
  # structural-only check) -- see the moduledoc's "CHK-17 grammar
  # tightening" section for the full disposition and rationale.
  # valid_cel_syntax?/1 is intentionally not called from this path anymore.
  @spec check_cel_syntax(t()) :: [Violation.t()]
  defp check_cel_syntax(%__MODULE__{edges: edges}) do
    edges
    |> Enum.reject(fn edge -> blank_condition?(edge.condition) end)
    |> Enum.flat_map(fn edge ->
      case cel_grammar_error(edge.condition) do
        nil ->
          []

        message ->
          [%Violation{code: :invalid_cel_syntax, message: "Edge '#{edge.id}' #{message}"}]
      end
    end)
  end

  # CHK-30 (GH #2587 PR A1b, design 2A.3): no edge condition may name the reserved engine
  # namespace (code :expression_references_reserved_variable) -- delegated to
  # Letflow.Definitions.ReservedReferences, which parses the condition with the evaluator's own
  # pipeline. An unparseable condition yields nothing here (CHK-17 reports it).
  @spec check_reserved_edge_references(t()) :: [Violation.t()]
  defp check_reserved_edge_references(%__MODULE__{} = graph) do
    graph
    |> Letflow.Definitions.ReservedReferences.edge_references()
    |> Letflow.Definitions.ReservedReferences.violations()
  end

  # Runs one edge condition through the real grammar (REQ-288 §2) and
  # returns nil on success, or the tail of the violation message
  # (everything after "Edge '<id>' ") describing why it failed.
  @spec cel_grammar_error(String.t()) :: String.t() | nil
  defp cel_grammar_error(condition) do
    case Expr.translate_cel_to_expr(condition) do
      {:error, :unsupported_cel_feature} ->
        "condition uses a CEL construct this grammar does not support " <>
          "(unsupported call, `in`, or `?`)"

      {:error, :translate_error} ->
        "condition could not be translated to a well-formed expression"

      {:ok, expr_source} ->
        case Expr.parse_strict(expr_source) do
          {:ok, _ast} ->
            nil

          {:error, %{line: line, column: column, token_text: token_text, message: message}} ->
            "condition failed validation at line #{line}, column #{column} " <>
              "(near '#{token_text}'): #{message}"
        end
    end
  end

  # CHK-19: a HUMAN_TASK node with at least one "really conditioned" outgoing
  # edge must also have at least one fallback-candidate outgoing edge to
  # resolve to if every condition evaluates false -- one violation per
  # offending node, not per edge (`iss-0056-human-task-fallback-edge-validation.md`
  # §4.2). Iterates `graph.nodes` filtered to HUMAN_TASK, matching CHK-09's
  # own node-filtering idiom -- not grouped by resolved source index the way
  # CHK-16 groups gateway edges, since this check's unit of concern is one
  # violation per node, not per edge.
  @spec check_human_task_fallback_edge(t()) :: [Violation.t()]
  defp check_human_task_fallback_edge(%__MODULE__{nodes: nodes, edges: edges}) do
    nodes
    |> Enum.filter(&(&1.node_type == :HUMAN_TASK))
    |> Enum.filter(fn node ->
      outgoing = Enum.filter(edges, &(&1.source == node.id))

      Enum.any?(outgoing, &human_task_edge_really_conditioned?/1) and
        not Enum.any?(outgoing, &human_task_edge_fallback_candidate?/1)
    end)
    |> Enum.map(fn node ->
      %Violation{
        code: :human_task_no_fallback_edge,
        message:
          "HUMAN_TASK node '#{node.id}' has at least one really-conditioned outgoing edge " <>
            "but no fallback edge (is_default: true, or a blank/nil condition) to resolve " <>
            "to if every condition evaluates false"
      }
    end)
  end

  # Mirrors `Letflow.Engine.Transition`'s `really_conditioned?/1` predicate
  # literally (copied by value, not imported/aliased/called cross-module --
  # design doc §4.1) so `graph.ex` and `transition.ex` share the same
  # "really conditioned" definition without a cross-module dependency. Does
  # NOT trim whitespace -- deliberately different from `blank_condition?/1`,
  # a disclosed, unreconciled inconsistency (design doc §4.1's open question).
  @spec human_task_edge_really_conditioned?(Edge.t()) :: boolean()
  defp human_task_edge_really_conditioned?(edge) do
    edge.is_default != true and is_binary(edge.condition) and edge.condition != ""
  end

  # The logical complement of `human_task_edge_really_conditioned?/1`, stated
  # separately (not as `not human_task_edge_really_conditioned?/1`) for
  # readability at the CHK-19 call site (design doc §4.1).
  @spec human_task_edge_fallback_candidate?(Edge.t()) :: boolean()
  defp human_task_edge_fallback_candidate?(edge) do
    edge.is_default == true or is_nil(edge.condition) or edge.condition == ""
  end

  @spec blank_condition?(String.t() | nil) :: boolean()
  defp blank_condition?(nil), do: true
  defp blank_condition?(condition) when is_binary(condition), do: String.trim(condition) == ""
  defp blank_condition?(_condition), do: true

  # Resolves `edge.source` via `node_index` (§5.2) and reports whether the
  # resolved node is an EXCLUSIVE_GATEWAY. An unresolvable (dangling) source
  # is defensively treated as "not a gateway" rather than raising -- CHK-03
  # (validate_graph/1) is the function responsible for reporting the dangling
  # reference itself.
  @spec exclusive_gateway_source?(
          [Node.t()],
          %{String.t() => non_neg_integer()},
          Edge.t()
        ) :: boolean()
  defp exclusive_gateway_source?(nodes, node_index, edge) do
    case Map.fetch(node_index, edge.source) do
      {:ok, idx} -> Enum.at(nodes, idx).node_type == :EXCLUSIVE_GATEWAY
      :error -> false
    end
  end

  # Resolves `edge.source` via `node_index` (§5.2) and reports whether the
  # resolved node is a HUMAN_TASK. An unresolvable (dangling) source is
  # defensively treated as "not a HUMAN_TASK" rather than raising -- same
  # convention as `exclusive_gateway_source?/3`; kept as a separate helper
  # rather than a generalization of it so CHK-13/16's existing call sites are
  # untouched by this change (`iss-0056-human-task-fallback-edge-validation.md`
  # §3.1).
  @spec human_task_source?(
          [Node.t()],
          %{String.t() => non_neg_integer()},
          Edge.t()
        ) :: boolean()
  defp human_task_source?(nodes, node_index, edge) do
    case Map.fetch(node_index, edge.source) do
      {:ok, idx} -> Enum.at(nodes, idx).node_type == :HUMAN_TASK
      :error -> false
    end
  end

  # --- valid_cel_syntax?/1 helpers (design doc §6) ---------------------------

  @cel_matching_open %{")" => "(", "]" => "[", "}" => "{"}
  @cel_open_brackets MapSet.new(["(", "[", "{"])
  @cel_close_brackets MapSet.new([")", "]", "}"])
  @cel_quote_chars MapSet.new(["'", "\""])
  @cel_bare_operators MapSet.new([
                        "&&",
                        "||",
                        "==",
                        "!=",
                        "<=",
                        ">=",
                        "<",
                        ">",
                        "+",
                        "-",
                        "*",
                        "/",
                        "."
                      ])

  # Scans `str` (already trimmed) left to right tracking a bracket stack and
  # whether the scan is currently inside a string literal (honoring a `\`
  # escape so `\"` inside a `"`-delimited literal does not close it, design
  # doc §6 step 2). Returns `true` iff every bracket is matched/closed and no
  # string literal is left unterminated at the end of the scan.
  @spec cel_brackets_and_strings_balanced?(String.t()) :: boolean()
  defp cel_brackets_and_strings_balanced?(str) do
    str
    |> String.graphemes()
    |> Enum.reduce_while({[], nil, false}, &cel_scan_char/2)
    |> case do
      {[], nil, false} -> true
      _other -> false
    end
  end

  # Inside a string literal, the char immediately after an unescaped `\` is
  # consumed literally and never closes the literal or is itself treated as
  # a new escape.
  defp cel_scan_char(_ch, {stack, quote, true}) when not is_nil(quote) do
    {:cont, {stack, quote, false}}
  end

  # Inside a string literal (not currently escaped): `\` starts an escape,
  # the matching quote char closes the literal, anything else is literal
  # text -- bracket characters are not pushed/popped/matched while inside a
  # string literal.
  defp cel_scan_char(ch, {stack, quote, false}) when not is_nil(quote) do
    cond do
      ch == "\\" -> {:cont, {stack, quote, true}}
      ch == quote -> {:cont, {stack, nil, false}}
      true -> {:cont, {stack, quote, false}}
    end
  end

  # Outside a string literal: a quote char opens one; an open bracket
  # pushes; a close bracket must match the top of the stack (halting with
  # `:error` on a mismatch or an empty stack); anything else is ordinary
  # text.
  defp cel_scan_char(ch, {stack, nil, false}) do
    cond do
      MapSet.member?(@cel_quote_chars, ch) ->
        {:cont, {stack, ch, false}}

      MapSet.member?(@cel_open_brackets, ch) ->
        {:cont, {[ch | stack], nil, false}}

      MapSet.member?(@cel_close_brackets, ch) ->
        case stack do
          [top | tail] ->
            if @cel_matching_open[ch] == top do
              {:cont, {tail, nil, false}}
            else
              {:halt, :error}
            end

          [] ->
            {:halt, :error}
        end

      true ->
        {:cont, {stack, nil, false}}
    end
  end

  # `str`'s first or last whitespace-/bracket-delimited token is one of the
  # fixed bare operator spellings that requires an operand on the (missing)
  # other side (design doc §6 step 4).
  @spec cel_starts_or_ends_with_bare_operator?(String.t()) :: boolean()
  defp cel_starts_or_ends_with_bare_operator?(str) do
    case cel_tokens(str) do
      [] ->
        false

      tokens ->
        MapSet.member?(@cel_bare_operators, List.first(tokens)) or
          MapSet.member?(@cel_bare_operators, List.last(tokens))
    end
  end

  @spec cel_tokens(String.t()) :: [String.t()]
  defp cel_tokens(str) do
    Regex.split(~r/[\s\(\)\[\]\{\}]+/, str, trim: true)
  end
end
