defmodule Letflow.Engine.SubProcessRouteAttributeInertTest do
  @moduledoc """
  T-3463: the SUB_PROCESS ROUTE fence is at ACTIVATION, not at dispatch -- a definition
  that is ALREADY ACTIVE keeps running.

  A `:SUB_PROCESS` node that carries an `endpoint` (or a `service_id`, or a `script_key`)
  routes NOTHING: the engine reaches the child by its `definition_name` and reads only its
  `interface` (`Letflow.Engine.SubProcess`). The fence of T-3463 refuses such a graph at
  the four switch-on doors, so a version stored before the rule existed is refused when it
  is switched on again -- but a version that is ALREADY ACTIVE keeps running, because the
  fence is not a dispatch-time rule.

  This file proves that: the parent version is written straight into the table as an ACTIVE
  row (a version switched on before the rule existed), its child is started and completed,
  the parent advances past the child -- and NO service-task dispatch is armed for the child
  node, so the `endpoint` it carries reached nothing.

  Real Postgres, `async: false`. No HTTP: the dispatcher is not run.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Definitions
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Engine
  alias Letflow.Engine.ServiceTaskDispatcher.ServiceTaskDispatch
  alias Letflow.Engine.Task, as: EngineTask
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Repo
  alias Letflow.TenantFixture
  alias Letflow.Test.SandboxAutoMode

  setup do
    SandboxAutoMode.enter_auto_mode!(Repo)
    on_exit(fn -> SandboxAutoMode.exit_auto_mode!(Repo) end)

    :ok
  end

  # ── helpers ───────────────────────────────────────────────────────────────────────────────

  defp unique(prefix),
    do: prefix <> "-" <> to_string(System.unique_integer([:positive, :monotonic]))

  defp provision!, do: TenantFixture.provisioned_tenant!(slug_prefix: "t3463").schema_name

  defp child_graph do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "child-task",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{"role" => "role-x"}
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "c0", "source" => "start", "target" => "child-task"},
        %{"id" => "c1", "source" => "child-task", "target" => "end"}
      ]
    }
  end

  # START -> SUB_PROCESS(child_name, with the given route attribute) -> HUMAN_TASK -> END
  defp parent_graph(child_name, route) do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "sub",
          "node_type" => "SUB_PROCESS",
          "attributes" =>
            Map.merge(
              %{
                "definition_name" => child_name,
                "interface" => %{"inputs" => [], "outputs" => []}
              },
              route
            )
        },
        %{
          "id" => "after",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{"role" => "role-y"}
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "p0", "source" => "start", "target" => "sub"},
        %{"id" => "p1", "source" => "sub", "target" => "after"},
        %{"id" => "p2", "source" => "after", "target" => "end"}
      ]
    }
  end

  # An ACTIVE version written straight into the table: a version switched on before the
  # rule existed is active all the same, and it keeps running.
  defp active_row!(schema, graph_map, name, version) do
    {:ok, row} =
      %ProcessDefinition{}
      |> ProcessDefinition.create_changeset(%{
        name: name,
        version: version,
        graph: graph_map,
        created_by: Ecto.UUID.generate()
      })
      |> Repo.insert(prefix: schema)

    {1, _} =
      Repo.update_all(
        from(d in ProcessDefinition, where: d.id == ^row.id),
        [set: [status: :active]],
        prefix: schema
      )

    Repo.get!(ProcessDefinition, row.id, prefix: schema)
  end

  defp start!(schema, definition) do
    assert {:ok, result} =
             Engine.create(
               %{
                 definition_id: definition.id,
                 initial_variables: %{},
                 actor_id: Ecto.UUID.generate(),
                 idempotency_key: unique("t3463-start")
               },
               prefix: schema
             )

    result.instance_id
  end

  defp child_task!(schema, parent_instance_id) do
    child_ids =
      InstanceProjection
      |> where([p], p.parent_instance_id == ^parent_instance_id)
      |> select([p], p.instance_id)
      |> Repo.all(prefix: schema)

    assert [child_id] = child_ids

    tasks =
      EngineTask
      |> where([t], t.instance_id == ^child_id and t.node_id == "child-task")
      |> Repo.all(prefix: schema)

    assert [task] = tasks
    task
  end

  defp pending_task!(schema, instance_id, node_id) do
    tasks =
      EngineTask
      |> where([t], t.instance_id == ^instance_id and t.node_id == ^node_id)
      |> Repo.all(prefix: schema)

    assert [task] = tasks
    task
  end

  defp complete!(schema, task) do
    assert {:ok, _} =
             Engine.complete_task(
               task.id,
               %{
                 output_variables: %{},
                 actor_id: Ecto.UUID.generate(),
                 idempotency_key: unique("t3463-complete")
               },
               prefix: schema
             )
  end

  defp projection(schema, instance_id),
    do: Repo.get!(InstanceProjection, instance_id, prefix: schema)

  defp dispatches(schema, instance_id) do
    ServiceTaskDispatch
    |> where([d], d.instance_id == ^instance_id)
    |> Repo.all(prefix: schema)
  end

  # ── the proof ─────────────────────────────────────────────────────────────────────────────

  test "SPR-E1 an ACTIVE version whose child carries a route attribute keeps running" do
    schema = provision!()

    child_name = unique("t3463-child")

    {:ok, child} =
      Definitions.create(
        %{
          name: child_name,
          version: "1.0",
          graph: child_graph(),
          created_by: Ecto.UUID.generate()
        },
        prefix: schema
      )

    assert {:ok, _} = Definitions.activate(child.id, prefix: schema)

    parent =
      active_row!(
        schema,
        parent_graph(child_name, %{"endpoint" => "https://example.test/child"}),
        unique("t3463-parent"),
        "1.0"
      )

    parent_id = start!(schema, parent)

    # The child was started: the endpoint of the child node routed nothing, but the child
    # itself ran.
    child_task = child_task!(schema, parent_id)
    assert child_task.status == :pending

    complete!(schema, child_task)

    # The parent advanced past the child onto its own task.
    assert projection(schema, parent_id).status == :active
    assert projection(schema, parent_id).current_nodes == ["after"]

    # NO dispatch was armed for the child node: the `endpoint` it carries is inert.
    assert dispatches(schema, parent_id) == []

    after_task = pending_task!(schema, parent_id, "after")
    assert after_task.status == :pending

    complete!(schema, after_task)

    assert projection(schema, parent_id).status == :completed
  end
end
