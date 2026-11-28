defmodule Letflow.Definitions.StartFormWiringTest do
  @moduledoc """
  T-3299: CHK-31 (`start_form: true`, see `start_form_validation_test.exs`) is refused on every
  real path that stores or switches on a graph: `Definitions.create/2`, `update/3`,
  `activate/2` (a DRAFT stored before the check existed) and
  `validate_graph_preview/3` (the designer's live check).
  """

  use Letflow.DataCase, async: false

  alias Letflow.Definitions
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Repo
  alias Letflow.TenantFixture

  defp attrs(graph) do
    %{
      name: "t3299-" <> to_string(System.unique_integer([:positive, :monotonic])),
      version: "1.0.0",
      graph: graph,
      created_by: Ecto.UUID.generate()
    }
  end

  # start -> first -> second -> end, the marker on `marked`.
  defp graph(marked) do
    task = fn id ->
      attributes = %{"role" => "clerk"}

      attributes =
        if id == marked, do: Map.put(attributes, "start_form", true), else: attributes

      %{"id" => id, "node_type" => "HUMAN_TASK", "attributes" => attributes}
    end

    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        task.("first"),
        task.("second"),
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "first"},
        %{"id" => "e2", "source" => "first", "target" => "second"},
        %{"id" => "e3", "source" => "second", "target" => "end"}
      ]
    }
  end

  setup do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: "t3299-start-form")
    {:ok, prefix: tenant.schema_name}
  end

  test "create/2 stores a valid marker and keeps it on the stored graph", %{prefix: prefix} do
    assert {:ok, definition} = Definitions.create(attrs(graph("first")), prefix: prefix)

    assert {:ok, stored} = Definitions.get_by_id(definition.id, prefix: prefix)
    first = Enum.find(stored.graph["nodes"], &(&1["id"] == "first"))
    assert first["attributes"]["start_form"] == true
  end

  test "create/2 refuses a marker on a later step and writes no row", %{prefix: prefix} do
    assert {:error, {:graph_validation_failed, violations}} =
             Definitions.create(attrs(graph("second")), prefix: prefix)

    assert Enum.map(violations, & &1.code) == [:start_form_not_after_start]
    assert Repo.all(ProcessDefinition, prefix: prefix) == []
  end

  test "update/3 refuses it and leaves the stored graph unchanged", %{prefix: prefix} do
    assert {:ok, definition} = Definitions.create(attrs(graph("first")), prefix: prefix)

    assert {:error, {:graph_validation_failed, violations}} =
             Definitions.update(definition.id, %{graph: graph("second")}, prefix: prefix)

    assert Enum.map(violations, & &1.code) == [:start_form_not_after_start]
    assert {:ok, stored} = Definitions.get_by_id(definition.id, prefix: prefix)
    assert stored.graph == definition.graph
  end

  test "activate/2 refuses a stored draft with a misplaced marker; it stays a draft", %{
    prefix: prefix
  } do
    draft =
      %ProcessDefinition{}
      |> ProcessDefinition.create_changeset(attrs(graph("second")))
      |> Repo.insert!(prefix: prefix)

    assert {:error, {:semantic_validation_failed, violations}} =
             Definitions.activate(draft.id, prefix: prefix)

    assert Enum.map(violations, & &1.code) == [:start_form_not_after_start]
    assert {:ok, %{status: :draft}} = Definitions.get_by_id(draft.id, prefix: prefix)
  end

  test "activate/2 switches on a definition with a valid marker", %{prefix: prefix} do
    assert {:ok, definition} = Definitions.create(attrs(graph("first")), prefix: prefix)

    assert {:ok, %{definition: %{status: :active}}} =
             Definitions.activate(definition.id, prefix: prefix)
  end

  test "validate_graph_preview reports the misplaced marker of an unsaved draft", %{
    prefix: prefix
  } do
    assert {:ok, definition} = Definitions.create(attrs(graph("first")), prefix: prefix)

    assert {:ok, %{valid: false, violations: violations}} =
             Definitions.validate_graph_preview(definition.id, graph("second"), prefix: prefix)

    assert :start_form_not_after_start in Enum.map(violations, & &1.code)
  end
end
