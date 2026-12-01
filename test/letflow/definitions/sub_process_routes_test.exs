defmodule Letflow.Definitions.SubProcessRoutesTest do
  @moduledoc """
  T-3463: the rule that a `:SUB_PROCESS` node carries NO route attribute.

  A `:SUB_PROCESS` node is reached by its `definition_name` and has NO dispatch of its
  own: `endpoint`, `service_id` and `script_key` are the routes of a `:SERVICE_TASK`
  (an inline HTTP call, a catalogue service, a tenant script). A child that wears one
  routes nothing -- the attribute is inert -- so the rule is DEFENCE IN DEPTH beside the
  notify / platform_call / module_call node-type fences, not the fix of a defect.

  The rule lives in `Letflow.Definitions.SubProcessRoutes` (ONE source, shared by the
  save-time graph check and the four switch-on doors). This file proves the rule itself
  and its save-time twin in `Letflow.Definitions.Graph`; the four doors are proved in
  `test/letflow/definitions/sub_process_route_doors_test.exs`.

  Pure module, no `Letflow.Repo`/sandbox: `async: true` (same reasoning as
  `graph_test.exs` and `sub_process_interface_test.exs`).
  """

  use ExUnit.Case, async: true

  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.SubProcessRoutes

  # The three route attributes, with a value of the kind each one carries.
  @routes [
    {"endpoint", "https://example.test/x"},
    {"service_id", "svc.example"},
    {"script_key", "a_script"}
  ]

  defp sub_process(attributes) do
    %Graph.Node{id: "sub", node_type: :SUB_PROCESS, attributes: attributes}
  end

  defp child(extra \\ %{}) do
    Map.merge(
      %{"definition_name" => "child", "interface" => %{"inputs" => [], "outputs" => []}},
      extra
    )
  end

  # A graph whose only interesting node is the given one.
  defp graph_with(node) do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        node,
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => node["id"]},
        %{"id" => "e2", "source" => node["id"], "target" => "end"}
      ]
    }
  end

  defp node_map(id, node_type, attributes) do
    %{"id" => id, "node_type" => node_type, "attributes" => attributes}
  end

  # ── the rule ────────────────────────────────────────────────────────────────────────────

  test "SPR-1 a SUB_PROCESS carrying a route attribute is refused with ONE stable code" do
    for {attribute, value} <- @routes do
      node = sub_process(Map.put(child(), attribute, value))

      assert [%{index: 0, code: :sub_process_route_not_supported}] =
               SubProcessRoutes.violations(node),
             attribute
    end
  end

  test "SPR-2 a SUB_PROCESS without a route attribute is not refused" do
    assert [] == SubProcessRoutes.violations(sub_process(child()))
    assert [] == SubProcessRoutes.violations(sub_process(%{"definition_name" => "child"}))

    assert [] ==
             SubProcessRoutes.violations(
               sub_process(%{"definition_name" => "child", "endpoint" => nil})
             )
  end

  test "SPR-3 a node of another type is not this rule's business" do
    for {attribute, value} <- @routes do
      node = %Graph.Node{
        id: "call",
        node_type: :SERVICE_TASK,
        attributes: Map.put(%{}, attribute, value)
      }

      assert [] == SubProcessRoutes.violations(node), attribute
    end
  end

  test "SPR-4 a node with no attributes map at all is not refused" do
    assert [] == SubProcessRoutes.violations(%Graph.Node{id: "sub", node_type: :SUB_PROCESS})
  end

  # ── the save-time twin ───────────────────────────────────────────────────────────────────

  test "SPR-5 the graph check refuses the child that carries a route attribute" do
    for {attribute, value} <- @routes do
      node = node_map("sub", "SUB_PROCESS", Map.put(child(), attribute, value))

      assert {:ok, %Graph{} = graph} = Graph.from_map(graph_with(node))

      result = Graph.validate_node_attributes(graph)

      refute result.valid, attribute

      assert Enum.map(result.violations, & &1.code) == [:sub_process_route_not_supported],
             attribute
    end
  end

  test "SPR-6 the graph check leaves a clean child and a routed SERVICE_TASK alone" do
    child_node = node_map("sub", "SUB_PROCESS", child())

    assert {:ok, %Graph{} = graph} = Graph.from_map(graph_with(child_node))
    assert Graph.validate_node_attributes(graph).valid

    for {attribute, value} <- @routes do
      call_node =
        node_map(
          "call",
          "SERVICE_TASK",
          Map.put(%{"method" => "POST", "timeout_ms" => 1000}, attribute, value)
        )

      assert {:ok, %Graph{} = graph} = Graph.from_map(graph_with(call_node))

      codes = Graph.validate_node_attributes(graph).violations |> Enum.map(& &1.code)

      refute :sub_process_route_not_supported in codes, attribute
    end
  end
end
