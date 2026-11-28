defmodule Letflow.Tasks.StarterAssigneeTest do
  @moduledoc """
  T-3296 (process start and forms, 6.5 P1): `assignee_type: "STARTER"`. The instance stores who
  started it, the task goes to that person (and stays visible to the node's role), and every
  other caller gets the answer of a missing task (INV-5). Requests use real API tokens through
  the full `Letflow.Router`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Plug.Conn, only: [put_req_header: 3]
  import Plug.Test, only: [conn: 3]

  alias Letflow.Definitions.Graph
  alias Letflow.Engine
  alias Letflow.Engine.Task, as: EngineTask
  alias Letflow.EventStore
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Identity
  alias Letflow.Instances
  alias Letflow.Repo
  alias Letflow.SodSupport, as: S
  alias Letflow.Tasks

  @role "form-reviewers"
  @node "tenant-data"

  defp starter_node,
    do: S.human(@node, @role, %{"assignee_type" => "STARTER"})

  defp graph(node) do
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

  defp world! do
    tenant = S.tenant!()
    definition = S.activate!(tenant.schema_name, graph(starter_node()), %{})
    starter = S.insert_user!(tenant.schema_name, "starter")
    member = S.insert_user!(tenant.schema_name, "member")
    other = S.insert_user!(tenant.schema_name, "other")
    :ok = S.grant_role!(tenant.schema_name, @role, [member.id])

    Map.merge(tenant, %{definition: definition, starter: starter, member: member, other: other})
  end

  defp start!(ctx, actor_id) do
    {:ok, %{instance_id: id}} =
      Engine.create(
        %{
          definition_id: ctx.definition.id,
          initial_variables: %{},
          actor_id: actor_id,
          idempotency_key: S.unique("t3296-start")
        },
        prefix: ctx.schema_name
      )

    ctx
    |> Map.put(:instance_id, id)
    |> then(&Map.put(&1, :task, S.pending_task!(&1, @node)))
  end

  defp request(ctx, user, roles, method, path, body) do
    {:ok, %{plaintext: plaintext}} =
      Identity.create_token(user.id, %{roles: roles, expires_at: nil}, prefix: ctx.schema_name)

    conn(method, "/api/v1" <> path, body && Jason.encode!(body))
    |> put_req_header("content-type", "application/json")
    |> put_req_header("authorization", "Bearer " <> plaintext)
    |> put_req_header("x-tenant-slug", ctx.slug)
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp worker(ctx, user, method, path, body \\ nil),
    do: request(ctx, user, ["TASK_WORKER"], method, path, body)

  defp inbox_items(ctx, user) do
    conn = worker(ctx, user, :get, "/tasks/inbox")
    assert conn.status == 200, conn.resp_body
    Jason.decode!(conn.resp_body)["items"]
  end

  defp wire(conn),
    do: {conn.status, conn.resp_body |> Jason.decode!() |> Map.delete("trace_id")}

  test "the graph validator accepts STARTER on a HUMAN_TASK, and the role stays required" do
    assert {:ok, parsed} = Graph.from_map(graph(starter_node()))
    assert Graph.validate_node_attributes(parsed) == %{valid: true, violations: []}

    {:ok, no_role} =
      Graph.from_map(
        graph(%{
          "id" => @node,
          "node_type" => "HUMAN_TASK",
          "attributes" => %{"assignee_type" => "STARTER"}
        })
      )

    assert %{valid: false, violations: violations} = Graph.validate_node_attributes(no_role)
    assert Enum.any?(violations, &(&1.code == :missing_role))
  end

  test "POST /instances stores the caller as the starter and the task is theirs" do
    ctx = world!()

    started =
      request(ctx, ctx.starter, ["PROCESS_OPERATOR"], :post, "/instances", %{
        "definition_id" => ctx.definition.id,
        "initial_variables" => %{}
      })

    assert started.status == 201, started.resp_body
    instance_id = Jason.decode!(started.resp_body)["instance_id"]

    projection = Repo.get!(InstanceProjection, instance_id, prefix: ctx.schema_name)
    assert projection.started_by == ctx.starter.id

    task = S.pending_task!(Map.put(ctx, :instance_id, instance_id), @node)
    assert task.assignee_type == "STARTER"
    assert task.assignee_ref == @role
    assert task.starter_id == ctx.starter.id
  end

  test "the starter sees the task in the inbox and on the detail, and completes it" do
    world = world!()
    ctx = start!(world, world.starter.id)

    assert [item] = inbox_items(ctx, ctx.starter)
    assert item["id"] == ctx.task.id
    assert item["assignee_type"] == "STARTER"
    assert item["is_starter"] == true
    refute Map.has_key?(item, "starter_id")

    detail = worker(ctx, ctx.starter, :get, "/tasks/#{ctx.task.id}")
    assert detail.status == 200, detail.resp_body
    assert Jason.decode!(detail.resp_body)["is_starter"] == true
    refute detail.resp_body =~ ctx.starter.id

    completed = worker(ctx, ctx.starter, :post, "/tasks/#{ctx.task.id}/complete", %{})
    assert completed.status == 200, completed.resp_body

    done = S.reload_task!(ctx, ctx.task)
    assert done.status == :completed
    assert done.completed_by == ctx.starter.id
  end

  test "the starter may claim their own task" do
    world = world!()
    ctx = start!(world, world.starter.id)

    claimed = worker(ctx, ctx.starter, :post, "/tasks/#{ctx.task.id}/claim", %{})
    assert claimed.status == 200, claimed.resp_body

    task = S.reload_task!(ctx, ctx.task)
    assert {task.assignee_type, task.assignee_ref} == {"USER", ctx.starter.id}
  end

  test "another user gets a missing task's answer on every door and sees nothing (INV-5)" do
    world = world!()
    ctx = start!(world, world.starter.id)
    missing = Ecto.UUID.generate()

    assert inbox_items(ctx, ctx.other) == []

    for {method, suffix, body} <- [
          {:get, "", nil},
          {:post, "/claim", %{}},
          {:post, "/complete", %{}}
        ] do
      foreign = worker(ctx, ctx.other, method, "/tasks/#{ctx.task.id}#{suffix}", body)
      unknown = worker(ctx, ctx.other, method, "/tasks/#{missing}#{suffix}", body)

      assert foreign.status == 404, "#{method} #{suffix}: #{foreign.resp_body}"
      assert wire(foreign) == wire(unknown), "#{method} #{suffix}"
    end

    task = S.reload_task!(ctx, ctx.task)
    assert {task.status, task.assignee_type} == {:pending, "STARTER"}

    scope = Tasks.resolve_principal_scope(ctx.other.id, prefix: ctx.schema_name)
    refute Instances.participant?(ctx.instance_id, scope, prefix: ctx.schema_name)
  end

  test "a holder of the node's role still sees the task and can claim and complete it" do
    world = world!()
    ctx = start!(world, world.starter.id)

    assert [item] = inbox_items(ctx, ctx.member)
    assert item["id"] == ctx.task.id
    assert item["is_starter"] == false

    assert worker(ctx, ctx.member, :get, "/tasks/#{ctx.task.id}").status == 200

    claimed = worker(ctx, ctx.member, :post, "/tasks/#{ctx.task.id}/claim", %{})
    assert claimed.status == 200, claimed.resp_body

    # A claimed task is a plain USER task: the starter no longer holds it.
    assert inbox_items(ctx, ctx.starter) == []

    completed = worker(ctx, ctx.member, :post, "/tasks/#{ctx.task.id}/complete", %{})
    assert completed.status == 200, completed.resp_body
  end

  test "a role holder may complete without claiming" do
    world = world!()
    ctx = start!(world, world.starter.id)

    completed = worker(ctx, ctx.member, :post, "/tasks/#{ctx.task.id}/complete", %{})
    assert completed.status == 200, completed.resp_body
  end

  test "reassign: a caller who is neither starter nor role holder cannot take the task" do
    world = world!()
    ctx = start!(world, world.starter.id)
    body = %{"user_id" => ctx.other.id}
    path = "/tasks/#{ctx.task.id}/reassign"

    refused = request(ctx, ctx.other, ["PROCESS_OPERATOR"], :post, path, body)
    assert refused.status == 404, refused.resp_body
    assert S.reload_task!(ctx, ctx.task).assignee_type == "STARTER"

    allowed = request(ctx, ctx.starter, ["PROCESS_OPERATOR"], :post, path, body)
    assert allowed.status == 200, allowed.resp_body

    task = S.reload_task!(ctx, ctx.task)
    assert {task.assignee_type, task.assignee_ref} == {"USER", ctx.other.id}
  end

  test "a start with no person leaves the task to the role only" do
    world = world!()
    ctx = start!(world, EventStore.platform_actor_id())

    assert Repo.get!(InstanceProjection, ctx.instance_id, prefix: ctx.schema_name).started_by ==
             nil

    assert ctx.task.starter_id == nil
    assert inbox_items(ctx, ctx.starter) == []
    assert [%{"is_starter" => false}] = inbox_items(ctx, ctx.member)

    assert worker(ctx, ctx.starter, :post, "/tasks/#{ctx.task.id}/complete", %{}).status == 404
  end

  test "a sub-process child inherits the root starter, not the actor who spawned it" do
    world = world!()
    child = S.activate!(world.schema_name, graph(starter_node()), %{})

    parent_graph = %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        S.human("before", @role, %{}),
        %{
          "id" => "sub",
          "node_type" => "SUB_PROCESS",
          "attributes" => %{"definition_name" => child.name}
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "p1", "source" => "start", "target" => "before"},
        %{"id" => "p2", "source" => "before", "target" => "sub"},
        %{"id" => "p3", "source" => "sub", "target" => "end"}
      ]
    }

    parent = S.activate!(world.schema_name, parent_graph, %{})
    ctx = %{world | definition: parent}

    {:ok, %{instance_id: parent_id}} =
      Engine.create(
        %{
          definition_id: parent.id,
          initial_variables: %{},
          actor_id: ctx.starter.id,
          idempotency_key: S.unique("t3296-parent")
        },
        prefix: ctx.schema_name
      )

    # Another person completes the step that spawns the child.
    before = S.pending_task!(Map.put(ctx, :instance_id, parent_id), "before")
    {:ok, _result} = S.complete(ctx, before, ctx.member.id, %{})

    child_row =
      Repo.one!(
        from(p in InstanceProjection, where: p.parent_instance_id == ^parent_id),
        prefix: ctx.schema_name
      )

    assert child_row.started_by == ctx.starter.id

    task =
      Repo.one!(
        from(t in EngineTask, where: t.instance_id == ^child_row.instance_id),
        prefix: ctx.schema_name
      )

    assert task.starter_id == ctx.starter.id

    scope = Tasks.resolve_principal_scope(ctx.starter.id, prefix: ctx.schema_name)
    assert Instances.participant?(child_row.instance_id, scope, prefix: ctx.schema_name)
  end

  test "a task of any other assignee type carries no starter and no is_starter key" do
    world = world!()
    definition = S.activate!(world.schema_name, graph(S.human(@node, @role, %{})), %{})
    ctx = start!(%{world | definition: definition}, world.starter.id)

    assert ctx.task.starter_id == nil
    assert [item] = inbox_items(ctx, ctx.member)
    refute Map.has_key?(item, "is_starter")
    assert inbox_items(ctx, ctx.starter) == []
  end
end
