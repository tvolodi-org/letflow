Code.require_file("documents_fixture.exs", __DIR__)

defmodule Letflow.Modules.Assets.ApprovalRouteTest do
  @moduledoc """
  T-5065 (REQ-918 part 2C, BP-PLATFORM-40): the assets approval tasks carry `approval_route`, so a
  route saved for the module `assets` decides who approves an assets document. Real documents through
  `Letflow.Router` with OIDC bearer tokens (a route stage accepts no other credential). Every approver
  here is a TENANT_ADMIN, so each of them holds `AssetsApprove`. Committed tenant, `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Approval.Decision
  alias Letflow.Approval.Routes
  alias Letflow.AssetsDocsFixture, as: D
  alias Letflow.AssetsRegisterFixture, as: S
  alias Letflow.Definitions.OwnerStamp
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Repo
  alias Letflow.SodSupport

  setup do
    ctx = D.setup!([:a])
    first = person!(ctx, "stage-one")
    second = person!(ctx, "stage-two")
    outsider = person!(ctx, "no-stage")
    SodSupport.grant_role!(ctx.schema, "assets-stage-1", [first.id])
    SodSupport.grant_role!(ctx.schema, "assets-stage-2", [second.id])
    {:ok, Map.merge(ctx, %{first: first, second: second, outsider: outsider})}
  end

  # A TENANT_ADMIN of the tenant with a subject of their own: the token and the user id it signs in as.
  defp person!(ctx, sub) do
    token = S.token(ctx, :a, ["TENANT_ADMIN"], sub: sub)

    me =
      Plug.Test.conn(:get, "/api/v1/me")
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
      |> D.status!(200)

    %{token: token, id: me["user_id"]}
  end

  defp put_route!(ctx) do
    stage = &%{"who" => %{"role" => &1}, "how_many" => 1, "one_action" => false}

    {:ok, _} =
      Routes.put_route(
        ctx.schema,
        "assets",
        %{
          "stages" => [stage.("assets-stage-1"), stage.("assets-stage-2")],
          "reason" => "T-5065 test"
        },
        %{user_id: Ecto.UUID.generate(), trace_id: nil}
      )
  end

  defp decide(task, person, decision) do
    body = Jason.encode!(%{"output_variables" => %{"decision" => decision}})
    D.task_route(task, person.token, "complete", body)
  end

  defp decisions(ctx), do: Repo.all(from(d in Decision, order_by: d.stage), prefix: ctx.schema)

  defp instance_status(ctx, task),
    do: Repo.get!(InstanceProjection, task.instance_id, prefix: ctx.schema).status

  defp posted_nothing!(ctx, doc) do
    assert D.counts(ctx, doc["id"]) == %{entries: %{}, marks: 0}
    after_doc = D.get!(ctx, doc["id"])
    assert after_doc["posted_at"] == nil and after_doc["entry_id"] == nil
    after_doc
  end

  test "T-C2-01 no route: an assets document approves by one click as before", ctx do
    doc = D.issue!(ctx)
    task = D.pending_task(ctx, doc["id"], "post")
    assert {task.assignee_type, task.assignee_ref} == {"ROLE", "TENANT_ADMIN"}

    posted = D.run_task!(ctx, doc["id"])
    assert posted["state"] == "posted" and posted["posted_at"]
    assert decisions(ctx) == []
  end

  test "T-C2-02 a two-stage route on assets: stage 1 then stage 2, then the document posts and takes its number",
       ctx do
    put_route!(ctx)
    doc = D.issue!(ctx)
    task = D.pending_task(ctx, doc["id"], "post")
    assert {task.assignee_type, task.assignee_ref} == {"ROLE", "assets-stage-1"}

    open = decide(task, ctx.first, "approve") |> D.status!(200)
    assert %{"state" => "open", "stage" => 0, "stages" => 2} = open["approval"]
    posted_nothing!(ctx, doc)

    task = D.pending_task(ctx, doc["id"], "post")
    assert {task.assignee_type, task.assignee_ref} == {"ROLE", "assets-stage-2"}
    decide(task, ctx.second, "approve") |> D.status!(200)

    posted = D.get!(ctx, doc["id"])
    assert posted["state"] == "posted" and posted["posted_at"]
    assert is_binary(posted["number"])
    assert %{marks: 1, entries: entries} = D.counts(ctx, doc["id"])
    assert entries != %{}
    assert Enum.map(decisions(ctx), &{&1.stage, &1.decision}) == [{0, "approve"}, {1, "approve"}]
  end

  # The assets document number is allocated at ISSUE, before any approval task exists, so a reject
  # cannot mean "no number at all": nothing is posted and the number does not change.
  test "T-C2-03 a reject at stage 2 leaves the document unposted, no number", ctx do
    put_route!(ctx)
    doc = D.issue!(ctx)
    task = D.pending_task(ctx, doc["id"], "post")
    decide(task, ctx.first, "approve") |> D.status!(200)

    task = D.pending_task(ctx, doc["id"], "post")
    rejected = decide(task, ctx.second, "reject") |> D.status!(200)
    assert %{"state" => "rejected", "stage" => 1} = rejected["approval"]

    assert instance_status(ctx, task) == :cancelled
    assert D.pending_task(ctx, doc["id"], "post") == nil
    after_doc = posted_nothing!(ctx, doc)
    assert after_doc["number"] == doc["number"]
  end

  test "T-C2-04 an instance started before the route was set finishes on its drawing", ctx do
    # A tenant of module 0.33.0: its draft is the drawing without the attribute.
    draw_as_before!(ctx, "assets_commission")
    doc = D.issue!(ctx)
    put_route!(ctx)

    posted = D.run_task!(ctx, doc["id"])
    assert posted["state"] == "posted"
    assert decisions(ctx) == []
  end

  test "T-C2-05 a person outside the stage who holds AssetsApprove is refused 403, nothing written",
       ctx do
    put_route!(ctx)
    doc = D.issue!(ctx)
    task = D.pending_task(ctx, doc["id"], "post")

    for person <- [ctx.outsider, ctx.second] do
      conn = decide(task, person, "approve")
      assert conn.status == 403, conn.resp_body
      # The task is addressed to the stage's role, so the tasks route refuses a non-holder itself.
      assert conn.resp_body =~ "caller does not hold the assigned role"
    end

    assert decisions(ctx) == []
    assert D.pending_task(ctx, doc["id"], "post").assignee_ref == "assets-stage-1"
    assert instance_status(ctx, task) == :active
    posted_nothing!(ctx, doc)
  end

  # A module-owned version is immutable (trigger), so the older pack is planted with the trigger
  # off, with the body hash the older install would have stamped.
  defp draw_as_before!(ctx, name) do
    draft = Repo.one!(from(d in ProcessDefinition, where: d.name == ^name), prefix: ctx.schema)

    graph =
      update_in(draft.graph, ["nodes", Access.all()], fn
        %{"attributes" => attributes} = node ->
          Map.put(node, "attributes", Map.delete(attributes, "approval_route"))

        node ->
          node
      end)

    refute graph == draft.graph
    table = ~s|"#{ctx.schema}".process_definitions|
    trigger = "process_definitions_owner_stamp_immutable"
    Repo.query!("ALTER TABLE #{table} DISABLE TRIGGER #{trigger}")

    {1, _} =
      Repo.update_all(
        from(d in ProcessDefinition, where: d.id == ^draft.id),
        [set: [graph: graph, owner_body_hash: OwnerStamp.graph_hash(graph)]],
        prefix: ctx.schema
      )

    Repo.query!("ALTER TABLE #{table} ENABLE TRIGGER #{trigger}")
  end
end
