defmodule Letflow.Approval.StageTest do
  @moduledoc """
  T-4304 (BP-PLATFORM-39 part B1): `Letflow.Approval.Stage` through the real `Letflow.Engine.complete_task/3`.
  IDs T-B1-01.. of the design (docs of the task): no route = today's behaviour, entry addressing, N approvers,
  the 409, reject cancels, the starter (D-11), the `:oidc` fence, the claim release, tenant isolation.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Approval.Decision
  alias Letflow.Approval.Routes
  alias Letflow.Audit.Entry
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

  test "T-B1-17 a route of several stages fails closed until slice 2B: no completion, no row" do
    two = role_stage(1) ++ role_stage(1)
    ctx = case!(@route, two)
    assert {:error, :approval_route_multi_stage} = decide(ctx, ctx.a, "approve")
    assert decisions(ctx) == []
    assert %{status: :pending} = S.pending_task!(ctx, @node)
  end
end
