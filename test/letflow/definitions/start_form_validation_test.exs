defmodule Letflow.Definitions.StartFormValidationTest do
  @moduledoc """
  T-3299 (START-4, design `docs/design-process-start-and-forms-2026-11-28.md` 6.5 P4): the
  HUMAN_TASK marker `start_form: true` ("this task's form is the start form of the process"),
  CHK-31 in `Letflow.Definitions.Graph.validate_flow/1`: a boolean, only on a HUMAN_TASK, at
  most one node, and that node is the one right after START. Optional: a graph without it is
  unchanged. Pure, `async: true`; the save and activation paths are in
  `start_form_wiring_test.exs`.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.Graph.{Edge, Node}

  defp node(id, type, attributes \\ nil),
    do: %Node{id: id, node_type: type, attributes: attributes}

  defp human(id, extra \\ %{}),
    do: node(id, :HUMAN_TASK, Map.merge(%{"role" => "clerk"}, extra))

  defp marked(id), do: human(id, %{"start_form" => true})

  defp edge(source, target),
    do: %Edge{id: "#{source}-#{target}", source: source, target: target}

  # START -> each node of `middle` in order -> END.
  defp chain(middle) do
    nodes = [node("start", :START)] ++ middle ++ [node("end", :END)]

    edges =
      nodes |> Enum.chunk_every(2, 1, :discard) |> Enum.map(fn [a, b] -> edge(a.id, b.id) end)

    %Graph{nodes: nodes, edges: edges}
  end

  defp violations(graph), do: Graph.validate_flow(graph).violations
  defp codes(graph), do: Enum.map(violations(graph), & &1.code)

  describe "CHK-31 accepted shapes" do
    test "the marked HUMAN_TASK right after START passes every graph validator" do
      graph = chain([marked("data"), human("review")])

      assert Graph.validate_graph(graph).valid
      assert Graph.validate_node_attributes(graph).valid
      assert Graph.validate_edge_conditions(graph).valid
      assert Graph.validate_flow(graph) == %{valid: true, violations: []}
    end

    test "a graph without the marker is unchanged, and so are false and null" do
      for extra <- [%{}, %{"start_form" => false}, %{"start_form" => nil}] do
        assert codes(chain([human("a"), human("b", extra)])) == []
      end
    end
  end

  describe "the gateway before the start form (T-3301) and start_form_node_id/1" do
    test "START -> one exclusive gateway -> the marked task passes and is trusted" do
      graph = chain([node("gate", :EXCLUSIVE_GATEWAY), marked("data")]) |> default_out("gate")

      assert codes(graph) == []
      assert Graph.start_form_node_id(graph) == "data"
      assert Graph.start_form_node_id(chain([marked("data")])) == "data"
    end

    test "no marker, two markers or a second way into the task or the gate: no trusted node" do
      gated = chain([node("gate", :EXCLUSIVE_GATEWAY), marked("data"), human("later")])

      for graph <- [
            chain([human("a")]),
            chain([marked("one"), marked("two")]),
            %{gated | edges: [edge("later", "data") | gated.edges]},
            %{gated | edges: [edge("later", "gate") | gated.edges]},
            %{gated | edges: [edge("later", "start") | gated.edges]},
            %{gated | nodes: [human("data") | gated.nodes]}
          ] do
        assert Graph.start_form_node_id(graph) == nil
      end
    end
  end

  describe "CHK-31 refusals" do
    test "a value that is not true or false is :invalid_start_form, and only that" do
      for raw <- ["true", 1, [], %{}] do
        graph = chain([human("a"), human("b", %{"start_form" => raw})])

        assert [%{code: :invalid_start_form, message: message}] = violations(graph)
        assert message =~ "Node 'b'"
      end
    end

    test "the marker on a step that is not a HUMAN_TASK is refused" do
      for type <- [:SERVICE_TASK, :TIMER, :SUB_PROCESS, :EXCLUSIVE_GATEWAY] do
        graph = chain([node("x", type, %{"start_form" => true})])
        graph = default_out(graph, "x")

        assert [%{code: :start_form_on_non_human_task, message: message}] = violations(graph),
               "#{type}"

        assert message =~ "Node 'x'"
      end
    end

    test "the marker on START itself is refused" do
      graph = chain([human("a")])
      [start | rest] = graph.nodes
      graph = %{graph | nodes: [%{start | attributes: %{"start_form" => true}} | rest]}

      assert codes(graph) == [:start_form_on_non_human_task]
    end

    test "a second task of the chain is not right after START" do
      graph = chain([human("first"), marked("second")])

      assert [%{code: :start_form_not_after_start, message: message}] = violations(graph)
      assert message =~ "Node 'second'"
    end

    test "a task behind a second gateway, or a parallel gateway, is not the first step" do
      two = [node("g1", :EXCLUSIVE_GATEWAY), node("g2", :EXCLUSIVE_GATEWAY), marked("data")]
      graph = chain(two) |> default_out("g1") |> default_out("g2")

      assert codes(graph) == [:start_form_not_after_start]
      assert Graph.start_form_node_id(graph) == nil

      parallel = chain([node("gate", :PARALLEL_GATEWAY), marked("data")])
      assert :start_form_not_after_start in codes(parallel)
      assert Graph.start_form_node_id(parallel) == nil
    end

    test "a START with a second way out does not lead to one first task" do
      graph = chain([marked("data")])
      graph = %{graph | edges: [edge("start", "end") | graph.edges]}

      assert codes(graph) == [:start_form_not_after_start]
    end

    test "exactly one: a second marker is :multiple_start_form_nodes naming both nodes" do
      graph = chain([marked("one"), marked("two")])

      assert codes(graph) == [:multiple_start_form_nodes, :start_form_not_after_start]
      [multiple, _] = violations(graph)
      assert multiple.message =~ "Node 'two'"
      assert multiple.message =~ "'one'"
    end

    test "total: no START, no edges and a dangling edge never raise" do
      assert codes(%Graph{nodes: [marked("a")], edges: []}) -- [:no_path_to_end] == []

      graph = %Graph{nodes: [node("start", :START), marked("a")], edges: [edge("start", "ghost")]}
      assert :start_form_not_after_start in codes(graph)
    end
  end

  # Marks the single way out of `id` as the default route, so CHK-24 stays silent.
  defp default_out(%Graph{edges: edges} = graph, id) do
    %{
      graph
      | edges: Enum.map(edges, &if(&1.source == id, do: %{&1 | is_default: true}, else: &1))
    }
  end
end
