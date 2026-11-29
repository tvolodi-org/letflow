defmodule Letflow.Scripts.BpPlatform01StepLogTest do
  use ExUnit.Case, async: true

  # T-2840, T-3155, T-3294: the graph check (A2) and the step-log checks (C2, G5) of the scenario follow
  # the SEEDED definition (`Letflow.PlatformProcesses.DefinitionV4`, what `Seed` writes), and name every
  # node by its id: T-3154 added a gateway and every read by position broke on the next smoke. A change
  # of the shipped graph fails here, before a smoke does. C2 is the run that makes the realm (B1 sends
  # none); G5 is a direct start with `provision_realm` false, so the gateway takes the default edge.
  alias Letflow.PlatformProcesses.DefinitionV4

  @scenario "test/uat/processes/BP-PLATFORM-01-register-tenant.json"

  defp expected(step_id) do
    steps = @scenario |> File.read!() |> Jason.decode!() |> Map.fetch!("steps")
    steps |> Enum.find(&(&1["id"] == step_id)) |> get_in(["expect", "json"])
  end

  defp step_nodes(step_id) do
    for {key, _} <- expected(step_id),
        [_, id] <- [Regex.run(~r/\A\$\.steps\[\?node_id=(\w+)\]\.(?:node_id|result)\z/, key)],
        into: MapSet.new(),
        do: id
  end

  test "A2 names every node of the seeded graph by id, with its type or function" do
    json = expected("A2")

    for %{"id" => id} = node <- DefinitionV4.graph()["nodes"] do
      {path, value} =
        case get_in(node, ["attributes", "platform_call", "function"]) do
          nil -> {"node_type", node["node_type"]}
          function -> {"attributes.platform_call.function", function}
        end

      assert json["$.graph.nodes[?id=#{id}].#{path}"] == value, "node #{id}"
    end

    ids = MapSet.new(DefinitionV4.graph()["nodes"], & &1["id"])

    for {"$.graph.nodes[?id=" <> rest, _} <- json do
      [id, _] = String.split(rest, "]", parts: 2)
      assert id in ids, "A2 names a node the graph does not hold: #{id}"
    end
  end

  test "A2 names every edge of the seeded graph by its two ends" do
    json = expected("A2")

    asserted =
      for {key, _} <- json,
          [_, s, t] <- [Regex.run(~r/\A\$\.graph\.edges\[\?source=(\w+)&target=(\w+)\]/, key)],
          into: MapSet.new(),
          do: {s, t}

    assert asserted ==
             MapSet.new(DefinitionV4.graph()["edges"], &{&1["source"], &1["target"]})

    for %{"source" => s, "target" => t} = edge <- DefinitionV4.graph()["edges"],
        field <- ["condition", "is_default"],
        Map.has_key?(edge, field) do
      assert json["$.graph.edges[?source=#{s}&target=#{t}].#{field}"] == edge[field]
    end
  end

  test "C2 names every node of the v4 walk that makes the realm; G5 the walk without that step" do
    # the timeline lists the start row too; the scenario asserts the nodes after it
    walk = DefinitionV4.graph()["nodes"] |> tl() |> MapSet.new(& &1["id"])

    # C2 is the MENU route: the form gate and the form task are part of that walk
    assert step_nodes("C2") == walk

    # G5 is a direct start with the values given: the form task is skipped there
    assert step_nodes("G5") ==
             walk |> MapSet.delete("provision_realm") |> MapSet.delete("tenant_data")

    assert expected("G5")["$.steps[?node_id=provision_realm]"] == %{"absent" => true}
    assert expected("G5")["$.steps[?node_id=tenant_data]"] == %{"absent" => true}
  end
end
