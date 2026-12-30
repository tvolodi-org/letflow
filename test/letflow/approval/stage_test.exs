defmodule Letflow.Approval.StageTest do
  @moduledoc """
  T-4304 (BP-PLATFORM-39 part B1): `Letflow.Approval.Stage` through the real `Letflow.Engine.complete_task/3`.
  IDs T-B1-01.. of the design (docs of the task): no route = today's behaviour, entry addressing, N approvers,
  the 409, reject cancels, the starter (D-11), the `:oidc` fence, the claim release, tenant isolation.
  T-B2-01.. (T-5064, part 2B): several stages in order on one task row.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Approval.Decision
  alias Letflow.Approval.Routes
  alias Letflow.Audit.Entry
  alias Letflow.Definitions.Bindings
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Engine
  alias Letflow.Engine.Task, as: EngineTask
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo
  alias Letflow.SodSupport, as: S

  @node "approve-it"

  defp graph(attrs) do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => @node,
          "node_type" => "HUMAN_TASK",
          "attributes" => Map.merge(%{"role" => "approvers"}, attrs)
        },
        S.human("after-node", "after-role", %{}),
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => @node},
        %{"id" => "e2", "source" => @node, "target" => "after-node"},
        %{"id" => "e3", "source" => "after-node", "target" => "end"}
      ]
    }
  end

  defp case!(attrs, route_stages) do
    t = S.tenant!()

    Repo.insert!(
      %TenantModule{
        module_id: "stock",
        version: "1.0.0",
        installed_at: DateTime.utc_now(),
        status: :active
      },
      prefix: t.schema_name
    )

    starter = S.insert_user!(t.schema_name, "starter")
    a = S.insert_user!(t.schema_name, "a")
    b = S.insert_user!(t.schema_name, "b")
    outsider = S.insert_user!(t.schema_name, "out")
    S.grant_role!(t.schema_name, "approvers", [a.id, b.id, starter.id])

    if route_stages do
      {:ok, _} =
        Routes.put_route(
          t.schema_name,
          "stock",
          %{"stages" => route_stages, "reason" => "UAT"},
          %{user_id: Ecto.UUID.generate(), trace_id: nil}
        )
    end

    definition = S.activate!(t.schema_name, graph(attrs), %{})

    {:ok, created} =
      Engine.create(
        %{
          definition_id: definition.id,
          initial_variables: %{},
          actor_id: starter.id,
          idempotency_key: S.unique("t4304-start")
        },
        prefix: t.schema_name
      )

    t
    |> Map.merge(%{definition: definition, instance_id: created.instance_id})
    |> Map.merge(%{starter: starter, a: a, b: b, outsider: outsider})
  end

  defp role_stage(n),
    do: [%{"who" => %{"role" => "approvers"}, "how_many" => n, "one_action" => false}]

  defp decide(ctx, user, decision, credential \\ :oidc) do
    task = S.pending_task!(ctx, @node)
    vars = if decision, do: %{"decision" => decision}, else: %{}

    Engine.complete_task(
      task.id,
      %{output_variables: vars, actor_id: user.id, idempotency_key: S.unique("t4304")},
      prefix: ctx.schema_name,
      credential: credential
    )
  end

  defp decisions(ctx), do: Repo.all(Decision, prefix: ctx.schema_name)

  defp audit(ctx, action),
    do: Repo.all(from(a in Entry, where: a.action == ^action), prefix: ctx.schema_name)

  defp node_tasks(ctx, node),
    do:
      Repo.all(
        from(t in EngineTask, where: t.instance_id == ^ctx.instance_id and t.node_id == ^node),
        prefix: ctx.schema_name
      )

  defp instance_status(ctx),
    do: Repo.get!(InstanceProjection, ctx.instance_id, prefix: ctx.schema_name).status

  @route %{"approval_route" => "stock"}

  test "T-B1-01 no route row: the task completes on one click, no decision row" do
    ctx = case!(@route, nil)
    assert {:ok, _} = decide(ctx, ctx.a, nil)
    assert decisions(ctx) == []
    assert [%{status: :pending}] = node_tasks(ctx, "after-node")
  end

  test "T-B1-02 a node without the attribute completes on one click while a route exists" do
    ctx = case!(%{}, role_stage(2))
    assert {:ok, _} = decide(ctx, ctx.a, nil)
    assert decisions(ctx) == []
  end

  test "T-B1-03 entry: the task is addressed to the route's role or person" do
    ctx =
      case!(@route, [%{"who" => %{"role" => "approvers"}, "how_many" => 1, "one_action" => false}])

    assert %{assignee_type: "ROLE", assignee_ref: "approvers"} = S.pending_task!(ctx, @node)

    ctx2 = case!(%{"role" => "other", "approval_route" => "stock"}, role_stage(1))
    assert %{assignee_type: "ROLE", assignee_ref: "approvers"} = S.pending_task!(ctx2, @node)
  end

  test "T-B1-04/05 two approvers: the first leaves it open, the second completes with approval_outcome" do
    ctx = case!(@route, role_stage(2))

    assert {:ok, %{approval: %{"state" => "open", "approvals" => 1, "needed" => 2}}} =
             decide(ctx, ctx.a, "approve")

    assert length(decisions(ctx)) == 1
    assert length(audit(ctx, "approval.decided")) == 1
    assert node_tasks(ctx, "after-node") == []

    assert {:ok, _} = decide(ctx, ctx.b, "approve")
    assert length(decisions(ctx)) == 2
    assert [%{status: :pending}] = node_tasks(ctx, "after-node")
    proj = Repo.get!(InstanceProjection, ctx.instance_id, prefix: ctx.schema_name)
    assert proj.variables["approval_outcome"] == "approved"
  end

  test "T-B1-06 the same person twice is refused, one row stays" do
    ctx = case!(@route, role_stage(2))
    assert {:ok, %{approval: _}} = decide(ctx, ctx.a, "approve")
    assert {:error, :approval_already_decided} = decide(ctx, ctx.a, nil)
    assert length(decisions(ctx)) == 1
  end

  test "T-B1-07 a reject stops the instance; later steps never run" do
    ctx = case!(@route, role_stage(2))

    assert {:ok, %{approval: %{"state" => "rejected"}, instance_status: :cancelled}} =
             decide(ctx, ctx.a, "reject")

    assert instance_status(ctx) == :cancelled
    assert node_tasks(ctx, "after-node") == []
    assert [%{decision: "reject"}] = decisions(ctx)
  end

  test "T-B1-08/09 the starter cannot approve, whether or not they hold the role (D-11)" do
    ctx = case!(@route, role_stage(1))
    assert {:error, :approval_route_starter} = decide(ctx, ctx.starter, "approve")
    assert {:error, :approval_route_not_approver} = decide(ctx, ctx.outsider, "approve")
    assert decisions(ctx) == []
    assert [%{status: :pending}] = node_tasks(ctx, @node)
  end

  defp one_action_stage(n),
    do: [%{"who" => %{"role" => "approvers"}, "how_many" => n, "one_action" => true}]

  test "T-4359 one_action ON: the starter approves in one action, two facts, the instance moves on" do
    ctx = case!(@route, one_action_stage(1))
    assert {:ok, _} = decide(ctx, ctx.starter, "approve")
    assert [%{user_id: uid, decision: "approve"}] = decisions(ctx)
    assert uid == ctx.starter.id
    assert [%{actor_id: aid}] = audit(ctx, "approval.decided")
    assert aid == ctx.starter.id
    assert [%{after_state: %{"one_action" => "on"}}] = audit(ctx, "task.self_approved")
    assert [%{status: :pending}] = node_tasks(ctx, "after-node")
  end

  test "T-4359 one_action ON: a second person still approves, no self fact; outsider refused" do
    ctx = case!(@route, one_action_stage(1))
    assert {:error, :approval_route_not_approver} = decide(ctx, ctx.outsider, "approve")
    assert {:ok, _} = decide(ctx, ctx.a, "approve")
    assert audit(ctx, "task.self_approved") == []
  end

  test "T-4359 one_action OFF: the starter is still refused" do
    ctx = case!(@route, role_stage(1))
    assert {:error, :approval_route_starter} = decide(ctx, ctx.starter, "approve")
    assert audit(ctx, "task.self_approved") == []
  end

  test "T-B1-10 only an interactive person decides: token, service and no credential are refused" do
    ctx = case!(@route, role_stage(1))

    for cred <- [:api_token, :service, nil] do
      assert {:error, :approval_route_interactive_only} = decide(ctx, ctx.a, "approve", cred)
    end

    assert decisions(ctx) == []
  end

  test "T-B1-11 a missing or unknown decision is refused, nothing written" do
    ctx = case!(@route, role_stage(1))
    assert {:error, :invalid_decision} = decide(ctx, ctx.a, nil)
    assert {:error, :invalid_decision} = decide(ctx, ctx.a, "maybe")
    assert decisions(ctx) == []
  end

  test "T-B1-13 a claimed task goes back to the role after an open decision" do
    ctx = case!(@route, role_stage(2))
    task = S.pending_task!(ctx, @node)

    task
    |> EngineTask.assignment_changeset(%{assignee_type: "USER", assignee_ref: ctx.a.id})
    |> Repo.update!(prefix: ctx.schema_name)

    assert {:ok, %{approval: %{"state" => "open"}}} = decide(ctx, ctx.a, "approve")
    assert %{assignee_type: "ROLE", assignee_ref: "approvers"} = S.pending_task!(ctx, @node)
  end

  test "T-B1-16 a route of another tenant makes no stage here" do
    other = case!(@route, role_stage(2))
    ctx = case!(@route, nil)
    assert other.schema_name != ctx.schema_name
    assert {:ok, _} = decide(ctx, ctx.a, nil)
    assert decisions(ctx) == []
  end

  defp stage_of(who, extra \\ %{}),
    do: Map.merge(%{"who" => who, "how_many" => 1, "one_action" => false}, extra)

  # Three people, each holding the role of one stage, on top of the case!/2 fixtures.
  defp staged!(stage_count, extra \\ %{}) do
    ctx = case!(@route, nil)
    approvers = for n <- 1..stage_count, do: S.insert_user!(ctx.schema_name, "s#{n}")

    for {user, n} <- Enum.with_index(approvers, 1),
        do: S.grant_role!(ctx.schema_name, "stage-#{n}", [user.id])

    stages =
      for n <- 1..stage_count,
          do: stage_of(%{"role" => "stage-#{n}"}, Map.get(extra, n, %{}))

    put_route!(ctx, stages)

    # The task was created before the route was saved: start a second instance to get it addressed.
    {:ok, created} =
      Engine.create(
        %{
          definition_id: ctx.definition.id,
          initial_variables: %{},
          actor_id: ctx.starter.id,
          idempotency_key: S.unique("t5064-start")
        },
        prefix: ctx.schema_name
      )

    Map.merge(ctx, %{instance_id: created.instance_id, approvers: approvers, stages: stages})
  end

  defp put_route!(ctx, stages) do
    {:ok, _} =
      Routes.put_route(
        ctx.schema_name,
        "stock",
        %{"stages" => stages, "reason" => "UAT #{System.unique_integer([:positive])}"},
        %{user_id: Ecto.UUID.generate(), trace_id: nil}
      )
  end

  defp assignee(ctx) do
    task = S.pending_task!(ctx, @node)
    {task.assignee_type, task.assignee_ref}
  end

  test "T-B2-01 two stages: stage 2 is not decidable until stage 1 is complete" do
    %{approvers: [first, second]} = ctx = staged!(2)
    assert assignee(ctx) == {"ROLE", "stage-1"}

    for user <- [second, ctx.outsider] do
      assert {:error, :approval_route_not_approver} = decide(ctx, user, "approve")
    end

    assert decisions(ctx) == []
    assert audit(ctx, "approval.decided") == []
    assert assignee(ctx) == {"ROLE", "stage-1"}
    assert {:ok, _} = decide(ctx, first, "approve")
  end

  test "T-B2-02 stage 1 complete re-addresses the task to stage 2 and takes no number" do
    %{approvers: [first, second]} = ctx = staged!(2)
    task = S.pending_task!(ctx, @node)

    assert {:ok, %{approval: approval, task_status: :pending}} = decide(ctx, first, "approve")

    assert %{"state" => "open", "stage" => 0, "stages" => 2, "approvals" => 1, "needed" => 1} =
             approval

    assert assignee(ctx) == {"ROLE", "stage-2"}
    assert S.pending_task!(ctx, @node).id == task.id
    assert [%{after_state: %{"stage" => 0, "state" => "open"}}] = audit(ctx, "approval.decided")
    # The completion (which allocates the number) has not run.
    assert node_tasks(ctx, "after-node") == []
    proj = Repo.get!(InstanceProjection, ctx.instance_id, prefix: ctx.schema_name)
    refute Map.has_key?(proj.variables, "approval_outcome")

    assert {:error, :approval_route_not_approver} = decide(ctx, first, "approve")
    assert {:ok, _} = decide(ctx, second, "approve")
    assert [%{status: :pending}] = node_tasks(ctx, "after-node")
  end

  test "T-B2-03 a reject at stage 2 cancels the instance, stage 3 never gets a task" do
    %{approvers: [first, second, third]} = ctx = staged!(3)
    assert {:ok, _} = decide(ctx, first, "approve")

    assert {:ok, %{instance_status: :cancelled, approval: %{"state" => "rejected", "stage" => 1}}} =
             decide(ctx, second, "reject")

    assert instance_status(ctx) == :cancelled
    assert [%{status: :cancelled, assignee_ref: "stage-2"}] = node_tasks(ctx, @node)
    assert node_tasks(ctx, "after-node") == []
    assert Enum.sort(Enum.map(decisions(ctx), & &1.stage)) == [0, 1]
    refute Enum.any?(decisions(ctx), &(&1.user_id == third.id))
  end

  test "T-B2-04 distinct_from_earlier: the stage 1 approver does not count at stage 2" do
    %{approvers: [first, second]} = ctx = staged!(2, %{2 => %{"distinct_from_earlier" => true}})
    S.grant_role!(ctx.schema_name, "both", [first.id, second.id])

    put_route!(ctx, [
      stage_of(%{"role" => "both"}),
      stage_of(%{"role" => "both"}, %{"distinct_from_earlier" => true})
    ])

    assert {:ok, %{approval: %{"state" => "open"}}} = decide(ctx, first, "approve")

    for decision <- ["approve", "reject"] do
      assert {:error, :approval_route_not_approver} = decide(ctx, first, decision)
    end

    assert length(decisions(ctx)) == 1
    assert {:ok, _} = decide(ctx, second, "approve")
    assert [%{status: :pending}] = node_tasks(ctx, "after-node")
  end

  test "T-B2-04b without distinct_from_earlier one person decides at two stages" do
    ctx = case!(@route, role_stage(1) ++ role_stage(1))
    assert {:ok, %{approval: %{"state" => "open"}}} = decide(ctx, ctx.a, "approve")
    assert {:ok, _} = decide(ctx, ctx.a, "approve")
    assert Enum.sort(Enum.map(decisions(ctx), & &1.stage)) == [0, 1]
    assert [%{status: :pending}] = node_tasks(ctx, "after-node")
  end

  test "T-B2-05 three stages, the instance completes only after the last, one number" do
    %{approvers: [first, second, third]} = ctx = staged!(3)

    for user <- [first, second] do
      assert {:ok, %{approval: %{"state" => "open"}}} = decide(ctx, user, "approve")
      assert node_tasks(ctx, "after-node") == []
    end

    assert {:ok, result} = decide(ctx, third, "approve")
    refute Map.has_key?(result, :approval)
    assert [%{status: :completed}] = node_tasks(ctx, @node)
    assert [%{status: :pending}] = node_tasks(ctx, "after-node")
    assert length(decisions(ctx)) == 3
  end

  test "T-B2-06 a route edited while an instance runs: the running task keeps counting by the stored decisions" do
    %{approvers: [first, second]} = ctx = staged!(2)
    assert {:ok, _} = decide(ctx, first, "approve")

    # The rule built: the route is read live; stored decisions count by their stage index. Raising
    # how_many of stage 1 sends the running task back to stage 1 (its one approval still counts).
    S.grant_role!(ctx.schema_name, "widened", [first.id, ctx.a.id])

    put_route!(ctx, [
      Map.put(stage_of(%{"role" => "widened"}), "how_many", 2),
      stage_of(%{"role" => "stage-2"})
    ])

    assert {:error, :approval_already_decided} = decide(ctx, first, "approve")
    assert {:error, :approval_route_not_approver} = decide(ctx, second, "approve")
    assert {:ok, %{approval: %{"stage" => 0, "approvals" => 2}}} = decide(ctx, ctx.a, "approve")
    assert assignee(ctx) == {"ROLE", "stage-2"}

    # A route cut to one stage that the stored decisions already satisfy: one more approval of it completes.
    put_route!(ctx, [stage_of(%{"role" => "stage-2"})])
    assert {:ok, _} = decide(ctx, second, "approve")
    assert [%{status: :pending}] = node_tasks(ctx, "after-node")
  end

  test "T-B2-07 a person stage addresses the task to that person" do
    ctx = case!(@route, nil)
    put_route!(ctx, role_stage(1) ++ [stage_of(%{"user_id" => ctx.b.id})])

    # The running task was created without a route: the first decision re-addresses it to stage 2.
    assert {:ok, _} = decide(ctx, ctx.a, "approve")
    assert assignee(ctx) == {"USER", ctx.b.id}
    assert {:ok, _} = decide(ctx, ctx.b, "approve")
    assert [%{status: :pending}] = node_tasks(ctx, "after-node")
  end

  # T-5447 (audit T-5436, finding 8): a tenant's copy of a module process carries no owner stamp.
  # The starter runs the BOUND copy and completes its approval step alone.
  defp bound_copy_case!(route_stages, after_start) do
    ctx = case!(%{}, route_stages)
    key = S.unique("t5447-standard")
    marked = graph(%{"approval_route" => true})

    standard =
      Repo.insert!(
        %ProcessDefinition{
          name: key,
          version: "1",
          status: :active,
          graph: marked,
          created_by: ctx.starter.id,
          owner_module: "stock",
          owner_module_version: "1.0.0",
          owner_manifest_hash: String.duplicate("a", 64),
          owner_body_hash: String.duplicate("b", 64)
        },
        prefix: ctx.schema_name
      )

    copy =
      Repo.insert!(
        %ProcessDefinition{
          name: key <> "-copy",
          version: "1",
          status: :active,
          graph: standard.graph,
          created_by: ctx.starter.id
        },
        prefix: ctx.schema_name
      )

    {:ok, _} =
      Bindings.bind(
        ctx.schema_name,
        key,
        %{"definition_id" => copy.id, "based_on_version" => 1, "reason" => "UAT"},
        %{
          user_id: ctx.a.id
        }
      )

    {:ok, created} =
      Engine.create(
        %{
          definition_id: copy.id,
          initial_variables: %{},
          actor_id: ctx.starter.id,
          idempotency_key: S.unique("t5447-start")
        },
        prefix: ctx.schema_name
      )

    after_start.(ctx, key)
    %{ctx | instance_id: created.instance_id}
  end

  test "T-5447 a bound copy keeps the module's route: the starter is refused, two people approve" do
    ctx = bound_copy_case!(role_stage(2), fn _ctx, _key -> :ok end)

    assert {:error, :approval_route_starter} = decide(ctx, ctx.starter, "approve")
    assert decisions(ctx) == []
    assert {:ok, %{approval: %{"state" => "open"}}} = decide(ctx, ctx.a, "approve")
    assert node_tasks(ctx, "after-node") == []
  end

  test "T-5447 the route stays for a running copy after an unbind" do
    ctx =
      bound_copy_case!(role_stage(1), fn ctx, key ->
        {:ok, _} = Bindings.unbind(ctx.schema_name, key, %{user_id: ctx.a.id})
      end)

    assert {:error, :approval_route_starter} = decide(ctx, ctx.starter, "approve")
    assert decisions(ctx) == []
    assert [%{status: :pending}] = node_tasks(ctx, @node)
  end

  test "T-5447 a copy that drops the approval_route mark cannot be bound" do
    ctx = case!(%{}, role_stage(1))
    key = S.unique("t5447-drop")

    insert = fn name, graph, extra ->
      Repo.insert!(
        struct(
          %ProcessDefinition{
            name: name,
            version: "1",
            status: :active,
            graph: graph,
            created_by: ctx.starter.id
          },
          extra
        ),
        prefix: ctx.schema_name
      )
    end

    insert.(key, graph(%{"approval_route" => true}),
      owner_module: "stock",
      owner_module_version: "1.0.0",
      owner_manifest_hash: String.duplicate("a", 64),
      owner_body_hash: String.duplicate("b", 64)
    )

    for {attrs, n} <- Enum.with_index([%{}, %{"approval_route" => "other"}]) do
      copy = insert.("#{key}-copy-#{n}", graph(attrs), [])

      assert {:error, :locked_node_changed} =
               Bindings.bind(
                 ctx.schema_name,
                 key,
                 %{"definition_id" => copy.id, "based_on_version" => 1, "reason" => "UAT"},
                 %{user_id: ctx.a.id}
               )
    end
  end
end
