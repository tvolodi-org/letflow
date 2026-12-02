Code.require_file("posting_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.ReceiveInspectTest do
  @moduledoc """
  T-3096 (owner D-205 / D-222 / D-228): the composite `stock_receive_inspect` of the stock pack.

  Tests: RI-1 the shipped parent loads and validates (CHK-24: every gateway has its default
  route) and the engine accepts its `module_call` step; RI-2 the public start of the composite is
  refused (404, INV-5) while the module start passes; RI-3 the inspection of a receipt flagged
  `inspection` starts the composite with the start variables built from the TWO saved documents,
  and the receipt starts no posting instance of its own; RI-4 a cancel of the inspection ends the
  composite AND its child (G-SUB-6); RI-5 the flag `inspection` is a routing switch: the body
  carries it, the saved version keeps it, the receipt's record does not.

  Committed tenants, real routes, Sandbox `:auto`, `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.ModuleCalls
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Documents.DocumentVersion
  alias Letflow.Entities.Record.Latest
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Modules.Stock.Documents.Kinds
  alias Letflow.Modules.Stock.Documents.Posting
  alias Letflow.Repo
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.StockPostingFixture, as: P

  @moduletag timeout: 240_000

  setup do
    P.setup!([:a, :b])
  end

  # -- the shipped definition ---------------------------------------------------------------------

  test "RI-1 the shipped parent loads and validates: the graph of the design" do
    pack = "priv/modules/stock/pack.json" |> File.read!() |> Jason.decode!()

    definition =
      Enum.find(pack["definitions"], &(&1["process_key"] == "stock_receive_inspect"))

    assert definition
    assert definition["version"] == "1.0.0"

    {:ok, graph} = Graph.from_map(definition["graph"])
    assert %{valid: true, violations: []} = Graph.validate_graph(graph)

    assert Enum.map(graph.nodes, & &1.id) ==
             ~w(start receipt inspect gw_damage prepare_writeoff gw_size approve writeoff end)

    # CHK-24: every gateway with outgoing edges has its default route.
    assert Enum.map(Enum.filter(graph.edges, & &1.is_default), & &1.source) ==
             ["gw_damage", "gw_size"]

    # The module call is not behind a sub-process (the engine refuses that at activation) and the
    # two children merge nothing back (the fence of a write-like call).
    assert [] = ModuleCalls.entry_path_violations(graph)
    assert [] = ModuleCalls.approval_path_violations(graph)

    for node <- graph.nodes, node.node_type == :SUB_PROCESS do
      assert node.attributes["interface"]["outputs"] == []
    end
  end

  # -- the start ----------------------------------------------------------------------------------

  test "RI-2 the public start is refused (404); the module start passes", ctx do
    assert :ok = Posting.ensure_composite_active(ctx.schema, nil)

    for name <- ~w(stock_receive_inspect stock_receipt stock_writeoff) do
      assert Repo.get_by(ProcessDefinition, [name: name, status: :active], prefix: ctx.schema),
             "#{name} is not active"
    end

    body = %{
      "definition_name" => "stock_receive_inspect",
      "initial_variables" => %{
        "document_id" => Ecto.UUID.generate(),
        "document_type" => "stock_receipt",
        "version_no" => 1,
        "org_unit_id" => ctx.ma.unit,
        "mark" => "posted",
        "posting" => %{},
        "inspection_document_id" => Ecto.UUID.generate(),
        "inspection_version_no" => 1,
        "damaged_total" => 0,
        "damaged_lines" => []
      }
    }

    conn = start_route(ctx.tok_a, body)
    assert conn.status == 404, "#{conn.status} #{conn.resp_body}"

    # the module start of the same definition passes
    definition =
      Repo.get_by!(ProcessDefinition, [name: "stock_receive_inspect", status: :active],
        prefix: ctx.schema
      )

    attrs = %{
      definition_id: definition.id,
      initial_variables: body["initial_variables"],
      actor_id: ctx.holder.id,
      idempotency_key: "t3096-module-start"
    }

    assert {:ok, %{instance_id: _id}} =
             Letflow.Engine.create(attrs, prefix: ctx.schema, module_start: true)
  end

  defp start_route(token, body) do
    Plug.Test.conn(:post, "/api/v1/instances", Jason.encode!(body))
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  # -- the composite starts ------------------------------------------------------------------------

  test "RI-3 the inspection of a flagged receipt starts the composite", ctx do
    receipt = P.issue!(ctx, Map.put(D.body(ctx.ma), "inspection", true))

    # the receipt starts NO posting instance of its own: the composite posts it
    refute P.pending_task(ctx, receipt["id"], "post")

    created =
      D.request(:post, "/inspections", ctx.tok_a, %{
        "receipt_document_id" => receipt["id"],
        "lines" => [
          %{"line_no" => 1, "damaged_quantity" => qty},
          %{"line_no" => 2, "damaged_quantity" => "0"}
        ]
      })
      |> P.status!(201)

    parent = composite(ctx.schema)
    assert parent, "the composite did not start"

    variables = Repo.get!(InstanceProjection, parent.instance_id, prefix: ctx.schema).variables
    assert variables["document_id"] == receipt["id"]
    assert variables["document_type"] == "stock_receipt"
    assert variables["inspection_document_id"] == created["id"]
    assert variables["damaged_total"] == 1.5, inspect(Posting.issued(ctx.schema, created["id"]))
    assert variables["damaged_lines"] == [%{"line_no" => 1, "quantity" => "1.500000000"}]

    # the receipt's own posting request does not exist; the composite's child waits for its post
    child = child_of(ctx.schema, parent.instance_id)
    assert child
    assert P.pending_task(ctx, receipt["id"], "post")

    assert Repo.get(InstanceProjection, child.instance_id, prefix: ctx.schema).parent_instance_id ==
             parent.instance_id
  end

  # -- the flag ------------------------------------------------------------------------------------

  test "RI-5 the flag is a routing switch: the body carries it, the record does not", ctx do
    # The shape takes the flag beside the header keys; a wrong type is refused.
    body = D.body(ctx.ma)

    assert {:ok, %{header: header}} =
             Kinds.parse(Map.put(body, "inspection", true), :create)

    assert header["inspection"] == true

    assert {:error, {"field_invalid", %{"field" => "inspection"}}} =
             Kinds.parse(Map.put(body, "inspection", "yes"), :create)

    # The saved version keeps the flag (the issue path reads it from there); the receipt's
    # RECORD does not carry it: the entity definitions enforce `additionalProperties: false`.
    created =
      D.request(:post, "/documents", ctx.tok_a, Map.put(D.body(ctx.ma), "inspection", true))
      |> P.status!(201)

    version = Repo.get_by!(DocumentVersion, [document_id: created["id"]], prefix: ctx.schema)
    assert version.content["header"]["inspection"] == true

    assert {:ok, record} = Latest.get(created["header_id"], "stock_receipt", ctx.schema)
    refute Map.has_key?(record.field_values, "inspection")
  end

  # -- the cancel from the top ----------------------------------------------------------------------

  test "RI-4 a cancel of the inspection cancels the composite and its child", ctx do
    receipt = P.issue!(ctx, Map.put(D.body(ctx.ma), "inspection", true))

    created =
      D.request(:post, "/inspections", ctx.tok_a, %{
        "receipt_document_id" => receipt["id"],
        "lines" => [
          %{"line_no" => 1, "damaged_quantity" => "1.5"},
          %{"line_no" => 2, "damaged_quantity" => "0"}
        ]
      })
      |> P.status!(201)

    parent = composite(ctx.schema)
    assert parent, "the composite did not start"

    child = child_of(ctx.schema, parent.instance_id)
    assert child, "the receipt child did not start"

    # The cancel of the inspection ends the whole tree: the composite waits for the inspection.
    cancelled =
      D.request(:post, "/documents/#{created["id"]}/cancel", ctx.tok_a, %{
        "reason" => "the goods were refused"
      })
      |> P.status!(200)

    assert cancelled["state"] == "cancelled"

    assert Repo.get!(InstanceProjection, parent.instance_id, prefix: ctx.schema).status ==
             :cancelled

    assert Repo.get!(InstanceProjection, child.instance_id, prefix: ctx.schema).status ==
             :cancelled
  end

  # -- the engine-owned damage; the cancel of the write-off ------------------------------------------

  defp start_with_damage(ctx, qty \\ "1.5") do
    receipt = P.issue!(ctx, Map.put(D.body(ctx.ma), "inspection", true))

    created =
      D.request(:post, "/inspections", ctx.tok_a, %{
        "receipt_document_id" => receipt["id"],
        "lines" => [
          %{"line_no" => 1, "damaged_quantity" => "1.5"},
          %{"line_no" => 2, "damaged_quantity" => "0"}
        ]
      })
      |> P.status!(201)

    {receipt, created}
  end

  defp inspect_task(ctx, parent_id) do
    Repo.one(
      from(t in Letflow.Engine.Task,
        where: t.instance_id == ^parent_id and t.node_id == "inspect" and t.status == :pending
      ),
      prefix: ctx.schema
    )
  end

  defp complete(task, token, body) do
    Plug.Test.conn(:post, "/api/v1/tasks/#{task.id}/complete", Jason.encode!(body))
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  test "RI-6 a completion cannot overwrite damaged_total (SF-03)", ctx do
    {receipt, _created} = start_with_damage(ctx)
    parent = composite(ctx.schema)
    # the `receipt` child posts first; the `inspect` task follows its completion
    P.post_and_complete!(ctx, receipt["id"])
    task = inspect_task(ctx, parent.instance_id) || flunk("no pending inspect task")

    tok = S.token(ctx, :a, ["STOREKEEPER"])

    for forged <- [0, 1] do
      conn = complete(task, tok, %{"damaged_total" => forged})
      assert conn.status == 422, "#{conn.status} #{conn.resp_body}"
      assert Jason.decode!(conn.resp_body)["code"] == "output_refused"
    end

    assert Repo.get!(InstanceProjection, parent.instance_id, prefix: ctx.schema).variables[
             "damaged_total"
           ] == 1.5

    assert Repo.get!(Letflow.Engine.Task, task.id, prefix: ctx.schema).status == :pending
  end

  test "RI-7 a cancel of the write-off document cancels parent first, then child", ctx do
    {receipt, _created} = start_with_damage(ctx, "0.5")
    parent = composite(ctx.schema)
    # the `receipt` child posts first; the `inspect` task follows its completion
    P.post_and_complete!(ctx, receipt["id"])
    task = inspect_task(ctx, parent.instance_id) || flunk("no pending inspect task")
    assert {:ok, _} = P.complete(ctx, task)

    variables = Repo.get!(InstanceProjection, parent.instance_id, prefix: ctx.schema).variables
    writeoff_id = variables["document_id"]
    assert variables["document_type"] == "stock_writeoff"

    children =
      Repo.all(
        from(p in InstanceProjection, where: p.parent_instance_id == ^parent.instance_id),
        prefix: ctx.schema
      )

    assert Enum.any?(children, &(&1.status == :active))

    D.request(:post, "/documents/#{writeoff_id}/cancel", ctx.tok_a, %{"reason" => "not wanted"})
    |> P.status!(200)

    assert Repo.get!(InstanceProjection, parent.instance_id, prefix: ctx.schema).status ==
             :cancelled

    for c <-
          Repo.all(
            from(p in InstanceProjection, where: p.parent_instance_id == ^parent.instance_id),
            prefix: ctx.schema
          ) do
      assert c.status == :cancelled
    end
  end

  # The instance of the composite `stock_receive_inspect` of the tenant.
  defp composite(schema) do
    Repo.one(
      from(p in InstanceProjection,
        join: d in ProcessDefinition,
        on: d.id == p.definition_id,
        where: d.name == "stock_receive_inspect" and p.status == :active,
        select: p
      ),
      prefix: schema
    )
  end

  defp child_of(schema, parent_instance_id) do
    Repo.one(
      from(p in InstanceProjection,
        where: p.parent_instance_id == ^parent_instance_id and p.status == :active,
        select: p
      ),
      prefix: schema
    )
  end
end
