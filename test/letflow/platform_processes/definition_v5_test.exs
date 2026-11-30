defmodule Letflow.PlatformProcesses.DefinitionV5Test do
  @moduledoc """
  T-3448: version "5" of `platform.register_tenant` is v4 with a description for the process and
  for every node, and the start inputs declared at the START node. No behaviour changes. The
  behaviour of the graph in the platform tenant is tested over v5 in `definition_v4_test.exs`.
  """

  use ExUnit.Case, async: true

  alias Letflow.Definitions.Graph
  alias Letflow.PlatformProcesses.{DefinitionV4, DefinitionV5}

  @bp_map "docs/bp/platform.json"
  @added ~w(description start_inputs)
  @step_outputs ~w(schema_name tenant_id)

  defp nodes, do: DefinitionV5.graph()["nodes"]
  defp text?(value), do: is_binary(value) and String.trim(value) != ""

  defp without_added(graph) do
    Map.update!(graph, "nodes", fn list ->
      Enum.map(list, fn node ->
        case Map.drop(Map.get(node, "attributes", %{}), @added) do
          empty when empty == %{} -> Map.delete(node, "attributes")
          rest -> Map.put(node, "attributes", rest)
        end
      end)
    end)
  end

  test "the process and every node have a description" do
    assert text?(DefinitionV5.description())
    assert DefinitionV5.attrs().description == DefinitionV5.description()

    for node <- nodes() do
      assert text?(node["attributes"]["description"]), "node #{node["id"]} has no description"
    end
  end

  test "nothing but the descriptions and the start inputs differs from v4" do
    assert without_added(DefinitionV5.graph()) == DefinitionV4.graph()

    assert Enum.map(DefinitionV5.variable_schemas(), &Map.delete(&1, :description)) ==
             DefinitionV4.variable_schemas()

    assert DefinitionV5.version() == "5"

    assert Map.drop(DefinitionV5.attrs(), [:version, :description, :graph]) ==
             Map.drop(DefinitionV4.attrs(), [:version, :description, :graph])

    {:ok, graph} = Graph.from_map(DefinitionV5.graph())
    assert Graph.validate_graph(graph).valid
    assert Graph.validate_node_attributes(graph).valid
    assert Graph.validate_edge_conditions(graph).valid
    assert Graph.validate_flow(graph).valid
  end

  test "each gateway description names the condition it tests" do
    graph = DefinitionV5.graph()
    gateways = Enum.filter(graph["nodes"], &(&1["node_type"] == "EXCLUSIVE_GATEWAY"))

    assert length(gateways) == 3

    for gateway <- gateways,
        %{"source" => source, "condition" => condition} <- graph["edges"],
        source == gateway["id"] do
      assert gateway["attributes"]["description"] =~ condition
    end
  end

  test "the START node lists the declared start inputs: name, type, required, source" do
    [start] = Enum.filter(nodes(), &(&1["node_type"] == "START"))
    inputs = start["attributes"]["start_inputs"]

    types =
      Map.new(DefinitionV5.variable_schemas(), &{&1.variable_key, &1.json_schema["type"]})

    # every declared variable is a start input, except the two a step writes
    assert Enum.sort(Enum.map(inputs, & &1["name"])) ==
             Enum.sort(Map.keys(types) -- @step_outputs)

    for input <- inputs do
      assert input["type"] == types[input["name"]]
      assert is_boolean(input["required"])
      assert text?(input["source"])
    end

    # required = what the start form requires
    form = Enum.find(nodes(), &(&1["id"] == "tenant_data"))["attributes"]

    assert for(%{"required" => true, "name" => name} <- inputs, do: name) ==
             form["form_schema"]["required"]

    for name <- ~w(notify_admin provision_realm) do
      assert Enum.find(inputs, &(&1["name"] == name))["source"] =~ "derived"
    end

    # what the node says about where the values come from
    description = start["attributes"]["description"]
    assert description =~ "API doors"
    assert description =~ "menu click sends none"
    assert description =~ "reads as null"
  end

  test "the BP map shows the same texts as the definition (#{@bp_map})" do
    entry =
      @bp_map |> File.read!() |> Jason.decode!() |> Enum.find(&(&1["id"] == "BP-PLATFORM-01"))

    shown = entry["definition"]

    assert shown["key"] == DefinitionV5.name()
    assert shown["version"] == DefinitionV5.version()
    assert shown["description"] == DefinitionV5.description()

    assert shown["nodes"] ==
             Enum.map(nodes(), fn node ->
               %{
                 "id" => node["id"],
                 "type" => node["node_type"],
                 "description" => node["attributes"]["description"]
               }
             end)

    assert shown["start_inputs"] == DefinitionV5.start_inputs()
  end
end
