Code.require_file("posting_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.ApprovalRouteTest do
  @moduledoc """
  T-5067 (REQ-918 part 2E, BP-PLATFORM-40): the stock approval tasks carry `approval_route`, so a
  route saved for the module `stock` decides who approves a stock document. Real documents through
  `Letflow.Router` with OIDC bearer tokens (a route stage accepts no other credential). Every approver
  here is a TENANT_ADMIN, so each of them holds `StockApprove`. Committed tenant, `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Approval.Decision
  alias Letflow.Approval.Routes
  alias Letflow.Definitions.OwnerStamp
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Repo
  alias Letflow.SodSupport
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.StockOpeningFixture, as: O
  alias Letflow.StockPostingFixture, as: P

  @moduletag timeout: 240_000

  Code.require_file("opening_fixture.exs", __DIR__)

  setup do
    ctx = P.setup!([:a])
    first = person!(ctx, "stage-one")
    second = person!(ctx, "stage-two")
    outsider = person!(ctx, "no-stage")
    SodSupport.grant_role!(ctx.schema, "stock-stage-1", [first.id])
    SodSupport.grant_role!(ctx.schema, "stock-stage-2", [second.id])
    {:ok, Map.merge(ctx, %{first: first, second: second, outsider: outsider})}
  end

  # A TENANT_ADMIN of the tenant with a subject of their own: the token and the user id it signs in as.
  defp person!(ctx, sub) do
    token = S.token(ctx, :a, ["TENANT_ADMIN"], sub: sub)

    me =
      Plug.Test.conn(:get, "/api/v1/me")
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
      |> P.status!(200)

    %{token: token, id: me["user_id"]}
  end

  defp put_route!(ctx) do
    stage = &%{"who" => %{"role" => &1}, "how_many" => 1, "one_action" => false}

    {:ok, _} =
      Routes.put_route(
        ctx.schema,
        "stock",
        %{
          "stages" => [stage.("stock-stage-1"), stage.("stock-stage-2")],
          "reason" => "T-5067 test"
        },
        %{user_id: Ecto.UUID.generate(), trace_id: nil}
      )
  end

  # A receipt saved and issued through the routes; the issue starts the posting, its `post` task is pending.
  defp receipt!(ctx), do: P.issue!(ctx)

  defp decide(task, person, decision) do
    body = Jason.encode!(%{"output_variables" => %{"decision" => decision}})

    Plug.Test.conn(:post, "/api/v1/tasks/#{task.id}/complete", body)
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> person.token)
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp decisions(ctx), do: Repo.all(from(d in Decision, order_by: d.stage), prefix: ctx.schema)

  defp instance_status(ctx, task),
    do: Repo.get!(InstanceProjection, task.instance_id, prefix: ctx.schema).status

  defp balance(ctx, item) do
    path = "/balances?sku=#{item}&location=#{ctx.ma.location}&org_unit=#{ctx.ma.unit}"

    S.get(path, ctx.tok_a)
    |> P.status!(200)
    |> Map.fetch!("rows")
    |> Enum.reduce(Decimal.new(0), &Decimal.add(Decimal.new(&1["quantity"]), &2))
  end

  defp assert_balance(ctx, item, expected),
    do: assert(Decimal.eq?(balance(ctx, item), expected), "balance #{balance(ctx, item)}")

  defp posted_nothing!(ctx, doc) do
    assert P.counts(ctx, doc["id"]) == %{entries: %{}, marks: 0}
    assert P.get!(ctx, doc["id"])["posted_at"] == nil
    assert_balance(ctx, ctx.ma.item, 0)
  end

  defp stage_ref(ctx, doc, node) do
    task = P.pending_task(ctx, doc["id"], node)
    {task.assignee_type, task.assignee_ref}
  end

  test "T-E2-00 every packed approval node carries approval_route, the author's steps do not" do
    nodes =
      "priv/modules/stock/pack.json"
      |> File.read!()
      |> Jason.decode!()
      |> Map.fetch!("definitions")
      |> Enum.flat_map(& &1["graph"]["nodes"])
      |> Enum.filter(&(&1["node_type"] == "HUMAN_TASK"))

    {approval, own} =
      Enum.split_with(nodes, &(&1["attributes"]["required_permission"] == "StockApprove"))

    assert length(approval) == 11
    assert Enum.all?(approval, &(&1["attributes"]["approval_route"] == true))
    assert Enum.sort(Enum.map(own, & &1["id"])) == ["inspect", "submit", "submit"]
    refute Enum.any?(own, &Map.has_key?(&1["attributes"], "approval_route"))
  end

  test "T-E2-01 no route: a stock receipt approves by one click as before", ctx do
    doc = receipt!(ctx)
    assert stage_ref(ctx, doc, "post") == {"ROLE", "TENANT_ADMIN"}

    posted = P.post_and_complete!(ctx, doc["id"])
    assert posted["state"] == "posted" and posted["posted_at"]
    assert_balance(ctx, ctx.ma.item, 2)
    assert decisions(ctx) == []
  end

  test "T-E2-02 a two-stage route on stock: both stages, then the document posts, balance moves once",
       ctx do
    put_route!(ctx)
    doc = receipt!(ctx)
    assert stage_ref(ctx, doc, "post") == {"ROLE", "stock-stage-1"}
    task = P.pending_task(ctx, doc["id"], "post")

    open = decide(task, ctx.first, "approve") |> P.status!(200)
    assert %{"state" => "open", "stage" => 0, "stages" => 2} = open["approval"]
    posted_nothing!(ctx, doc)

    assert stage_ref(ctx, doc, "post") == {"ROLE", "stock-stage-2"}
    decide(P.pending_task(ctx, doc["id"], "post"), ctx.second, "approve") |> P.status!(200)

    posted = P.get!(ctx, doc["id"])
    assert posted["state"] == "posted" and posted["posted_at"]
    assert %{marks: 1, entries: %{"receipt" => 1}} = P.counts(ctx, doc["id"])
    assert_balance(ctx, ctx.ma.item, 2)
    assert Enum.map(decisions(ctx), &{&1.stage, &1.decision}) == [{0, "approve"}, {1, "approve"}]
  end

  test "T-E2-03 a reject at stage 1 leaves the balance unchanged", ctx do
    put_route!(ctx)
    doc = receipt!(ctx)
    task = P.pending_task(ctx, doc["id"], "post")

    rejected = decide(task, ctx.first, "reject") |> P.status!(200)
    assert %{"state" => "rejected", "stage" => 0} = rejected["approval"]

    assert instance_status(ctx, task) == :cancelled
    assert P.pending_task(ctx, doc["id"], "post") == nil
    posted_nothing!(ctx, doc)
  end

  describe "T-E2-04 quick count with a route waits for the route; without one it self-approves as today" do
    setup ctx do
      # The first quick count (equal to the book) activates the module's process definition.
      count!(ctx, "0")

      Plug.Test.conn(
        :put,
        "/api/v1/approval-rules/stock_quick_count/approve",
        Jason.encode!(%{"four_eyes" => false, "reason" => "one-person company"})
      )
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> ctx.tok_a)
      |> Plug.Conn.put_req_header("content-type", "application/json")
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
      |> P.status!(200)

      :ok
    end

    defp count!(ctx, quantity) do
      body = %{
        "org_unit_id" => ctx.ma.unit,
        "location_id" => ctx.ma.location,
        "responsible_id" => ctx.ma.employee,
        "catalog_item_id" => ctx.ma.item,
        "catalog_uom_id" => ctx.ma.uom,
        "counted_quantity" => quantity,
        "reason_code" => "recount"
      }

      D.request(:post, "/quick-counts", ctx.tok_a, body) |> P.status!(201)
    end

    test "with a route the count stays issued until the last stage", ctx do
      put_route!(ctx)
      doc = count!(ctx, "7")

      assert doc["state"] == "issued"
      task = O.task(ctx, doc["id"], "approve", :pending)
      assert {task.assignee_type, task.assignee_ref} == {"ROLE", "stock-stage-1"}
      assert_balance(ctx, ctx.ma.item, 0)

      decide(task, ctx.first, "approve") |> P.status!(200)
      assert_balance(ctx, ctx.ma.item, 0)

      task = O.task(ctx, doc["id"], "approve", :pending)
      decide(task, ctx.second, "approve") |> P.status!(200)

      assert P.get!(ctx, doc["id"])["state"] == "posted"
      assert_balance(ctx, ctx.ma.item, 7)
    end

    test "without a route the count posts at once", ctx do
      doc = count!(ctx, "7")

      assert doc["state"] == "posted"
      assert_balance(ctx, ctx.ma.item, 7)
      assert decisions(ctx) == []
    end
  end

  test "T-E2-05 a person outside the stage who holds StockApprove is refused 403", ctx do
    put_route!(ctx)
    doc = receipt!(ctx)
    task = P.pending_task(ctx, doc["id"], "post")

    for person <- [ctx.outsider, ctx.second] do
      conn = decide(task, person, "approve")
      assert conn.status == 403, conn.resp_body
      assert conn.resp_body =~ "caller does not hold the assigned role"
    end

    assert decisions(ctx) == []
    assert stage_ref(ctx, doc, "post") == {"ROLE", "stock-stage-1"}
    assert instance_status(ctx, task) == :active
    posted_nothing!(ctx, doc)
  end

  test "T-E2-06 a posting retried after a stage is complete posts once", ctx do
    put_route!(ctx)
    doc = receipt!(ctx)
    task = P.pending_task(ctx, doc["id"], "post")
    decide(task, ctx.first, "approve") |> P.status!(200)

    # the post button again, and the stage-1 approver again: neither posts nor starts a second process
    retried = P.req(ctx, :post, doc["id"], "post") |> P.status!(409)
    assert retried["reason"] == "posting_pending"
    assert decide(task, ctx.first, "approve").status == 403
    posted_nothing!(ctx, doc)

    decide(task, ctx.second, "approve") |> P.status!(200)
    assert decide(task, ctx.second, "approve").status == 409
    assert P.req(ctx, :post, doc["id"], "post").status == 409

    assert %{marks: 1, entries: %{"receipt" => 1}} = P.counts(ctx, doc["id"])
    assert_balance(ctx, ctx.ma.item, 2)
    assert length(decisions(ctx)) == 2
  end

  test "T-E2-07 an instance started before the route was set finishes on its drawing", ctx do
    # The first receipt installs the module-owned draft; it is replaced by the older drawing.
    draw_as_before!(ctx, "stock_receipt")
    doc = receipt!(ctx)
    put_route!(ctx)

    posted = P.post_and_complete!(ctx, doc["id"])
    assert posted["state"] == "posted"
    assert decisions(ctx) == []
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
