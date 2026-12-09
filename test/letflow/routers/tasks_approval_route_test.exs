defmodule Letflow.Routers.TasksApprovalRouteTest do
  @moduledoc """
  T-4304 (BP-PLATFORM-39 part B1): `POST /tasks/:id/complete` at an approval route stage, through
  `Letflow.Routers.Tasks.call/2` with a hand-assigned `auth_context` (the credential kind is the part
  under test). R-B1-1 open, R-B1-3 the 409, R-B1-4 reject, R-B1-5 starter, R-B1-6 token, R-B1-7 bad decision.
  """

  use Letflow.DataCase, async: false

  import Plug.Conn
  import Plug.Test

  alias Letflow.Approval.Routes
  alias Letflow.Engine
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo
  alias Letflow.SodSupport, as: S

  @opts Letflow.Routers.Tasks.init([])
  @node "approve-it"

  defp case! do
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
    S.grant_role!(t.schema_name, "approvers", [a.id, b.id, starter.id])

    {:ok, _} =
      Routes.put_route(
        t.schema_name,
        "stock",
        %{
          "stages" => [
            %{"who" => %{"role" => "approvers"}, "how_many" => 2, "one_action" => false}
          ],
          "reason" => "UAT"
        },
        %{user_id: Ecto.UUID.generate(), trace_id: nil}
      )

    graph = %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => @node,
          "node_type" => "HUMAN_TASK",
          "attributes" => %{"role" => "approvers", "approval_route" => "stock"}
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => @node},
        %{"id" => "e2", "source" => @node, "target" => "end"}
      ]
    }

    definition = S.activate!(t.schema_name, graph, %{})

    {:ok, created} =
      Engine.create(
        %{
          definition_id: definition.id,
          initial_variables: %{},
          actor_id: starter.id,
          idempotency_key: S.unique("t4304r")
        },
        prefix: t.schema_name
      )

    Map.merge(t, %{instance_id: created.instance_id, starter: starter, a: a, b: b})
  end

  defp post(ctx, user, credential, body) do
    task = S.pending_task!(ctx, @node)

    conn(:post, "/#{task.id}/complete")
    |> Map.put(:body_params, body)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: user.id,
      tenant_id: ctx.tenant_id,
      roles: ["TASK_WORKER"],
      credential: credential
    })
    |> assign(:trace_id, "t4304-trace")
    |> then(&Letflow.Routers.Tasks.call(&1, @opts))
  end

  test "R-B1-1/3 the first approval answers open, the same person again is a 409" do
    ctx = case!()
    conn = post(ctx, ctx.a, :oidc, %{"decision" => "approve"})
    assert conn.status == 200

    assert %{"approval" => %{"state" => "open", "needed" => 2}, "task_status" => "PENDING"} =
             Jason.decode!(conn.resp_body)

    again = post(ctx, ctx.a, :oidc, %{})
    assert again.status == 409
    assert again.resp_body =~ "approval_already_decided"
  end

  test "R-B1-2 the second different approval completes the instance" do
    ctx = case!()
    assert post(ctx, ctx.a, :oidc, %{"decision" => "approve"}).status == 200
    conn = post(ctx, ctx.b, :oidc, %{"decision" => "approve"})
    assert conn.status == 200
    refute conn.resp_body =~ "\"approval\""
  end

  test "R-B1-4 a reject cancels the instance" do
    ctx = case!()
    conn = post(ctx, ctx.a, :oidc, %{"decision" => "reject"})
    assert conn.status == 200

    assert %{"instance_status" => "CANCELLED", "approval" => %{"state" => "rejected"}} =
             Jason.decode!(conn.resp_body)
  end

  test "R-B1-5 the starter is refused with 403" do
    ctx = case!()
    conn = post(ctx, ctx.starter, :oidc, %{"decision" => "approve"})
    assert conn.status == 403
    assert conn.resp_body =~ "approval_route_starter"
  end

  test "R-B1-6 an API token credential is refused with 403" do
    ctx = case!()
    conn = post(ctx, ctx.a, :api_token, %{"decision" => "approve"})
    assert conn.status == 403
    assert conn.resp_body =~ "approval_route_interactive_only"
  end

  test "R-B1-7 a bad decision is 422" do
    ctx = case!()
    conn = post(ctx, ctx.a, :oidc, %{"decision" => "maybe"})
    assert conn.status == 422
    assert conn.resp_body =~ "invalid_decision"
  end
end
