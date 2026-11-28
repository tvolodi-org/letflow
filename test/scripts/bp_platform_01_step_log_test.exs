defmodule Letflow.Scripts.BpPlatform01StepLogTest do
  use ExUnit.Case, async: true

  # T-2840, T-3155: the step-log expectations of C2 and G5 follow the SEEDED v3 definition
  # (`Letflow.PlatformProcesses.DefinitionV3`). C2 is the run that makes the realm (B1 sends none); G5 is a
  # direct start with `provision_realm` false, so the gateway takes the default edge and provision_realm
  # has no row.
  @scenario "test/uat/processes/BP-PLATFORM-01-register-tenant.json"

  defp expected_nodes(step_id) do
    steps = @scenario |> File.read!() |> Jason.decode!() |> Map.fetch!("steps")
    json = steps |> Enum.find(&(&1["id"] == step_id)) |> get_in(["expect", "json"])

    json
    |> Enum.flat_map(fn
      {"$.steps[" <> rest, id} when is_binary(id) ->
        case Integer.parse(rest) do
          {i, "].node_id"} -> [{i, id}]
          _ -> []
        end

      _ ->
        []
    end)
    |> Enum.sort()
    |> Enum.map(&elem(&1, 1))
  end

  # the timeline lists the start row at [0]; the scenario asserts from [1]
  defp walk do
    tl(Letflow.PlatformProcesses.DefinitionV3.graph()["nodes"] |> Enum.map(& &1["id"]))
  end

  test "C2 names every node of the v3 walk that makes the realm; G5 the walk without that step" do
    assert walk() == expected_nodes("C2")
    assert walk() -- ["provision_realm"] == expected_nodes("G5")
    assert "provision_realm" in expected_nodes("C2")
  end
end
