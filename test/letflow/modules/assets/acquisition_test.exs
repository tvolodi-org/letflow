Code.require_file("documents_fixture.exs", __DIR__)

defmodule Letflow.Modules.Assets.AcquisitionTest do
  @moduledoc """
  T-2849 (owner D-205 / D-222 / D-228, PILOT-SUB): the composite `assets_acquire` of the assets pack.

  Tests: AQ-1 the shipped parent loads and validates, with the nodes of the design; AQ-2 a commission
  issued with the flag `acquisition` starts the composite and NOT the posting instance, and the
  issuing user completes `request`; AQ-3 the flag is a routing switch (the issued content keeps it,
  the record does not) and a non-boolean flag is refused; AQ-4 the decision of a second person starts
  the `assets_commission` child, which posts after its own approval; AQ-5 the same person cannot
  decide (four eyes); AQ-6 an unflagged commission is unchanged: its own posting instance; AQ-7 the
  public start of the composite is refused (the child is module-only, T-2444).

  Committed tenants, real routes, Sandbox `:auto`, `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Plug.Conn, only: [put_req_header: 3]

  alias Letflow.AssetsDocsFixture, as: D
  alias Letflow.AssetsRegisterFixture, as: S
  alias Letflow.Definitions.Graph
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Repo

  @moduletag timeout: 240_000

  setup do
    ctx = D.setup!([:a])
    {:ok, Map.put(ctx, :tok_u2, S.token(ctx, :a, ["TENANT_ADMIN"], sub: "second-admin"))}
  end

  defp flagged!(ctx), do: D.issue!(ctx, D.body(ctx.ma, %{"acquisition" => true}))

  defp instances(ctx, name, id) do
    Repo.all(
      from(p in InstanceProjection,
        join: d in Letflow.Definitions.ProcessDefinition,
        on: d.id == p.definition_id,
        where: d.name == ^name and fragment("?->>'document_id' = ?", p.variables, ^id),
        select: p
      ),
      prefix: ctx.schema
    )
  end

  test "AQ-1 the shipped parent loads and validates: the graph of the design" do
    pack = "priv/modules/assets/pack.json" |> File.read!() |> Jason.decode!()
    definition = Enum.find(pack["definitions"], &(&1["process_key"] == "assets_acquire"))

    assert definition
    {:ok, graph} = Graph.from_map(definition["graph"])
    assert %{valid: true, violations: []} = Graph.validate_graph(graph)
    assert Enum.map(graph.nodes, & &1.id) == ~w(start request decide commission receive end)

    child = Enum.find(graph.nodes, &(&1.id == "commission"))
    assert child.attributes["definition_name"] == "assets_commission"
    assert child.attributes["interface"]["outputs"] == []
  end

  test "AQ-2 a flagged commission starts the composite, not a posting instance", ctx do
    doc = flagged!(ctx)

    assert [parent] = instances(ctx, "assets_acquire", doc["id"])
    assert parent.status == :active
    assert instances(ctx, "assets_commission", doc["id"]) == []
    assert D.pending_task(ctx, doc["id"], "request") == nil
    assert D.pending_task(ctx, doc["id"], "decide")
    assert D.counts(ctx, doc["id"]) == %{entries: %{}, marks: 0}
  end

  test "AQ-3 the flag is a routing switch, kept in the issued content only", ctx do
    doc = flagged!(ctx)
    refute Map.has_key?(D.get!(ctx, doc["id"]), "acquisition")

    %{rows: [[flag]]} =
      Repo.query!(
        ~s|SELECT v.content->'header'->>'acquisition' FROM "#{ctx.schema}".document_versions v WHERE v.document_id = $1 AND v.status = 'issued'|,
        [Ecto.UUID.dump!(doc["id"])]
      )

    assert flag == "true"

    bad = D.request(:post, "/documents", ctx.tok_a, D.body(ctx.ma, %{"acquisition" => "yes"}))
    assert bad.status == 422
  end

  test "AQ-4 the decision of a second person starts the child, which posts", ctx do
    doc = flagged!(ctx)
    decide = D.pending_task(ctx, doc["id"], "decide")
    assert D.claim_and_complete(decide, ctx.tok_u2).status == 200

    assert [child] = instances(ctx, "assets_commission", doc["id"])
    assert child.parent_instance_id
    post = D.pending_task(ctx, doc["id"], "post")
    assert post
    assert D.claim_and_complete(post, ctx.tok_a).status == 200
    assert D.counts(ctx, doc["id"]).marks == 1
    assert D.pending_task(ctx, doc["id"], "receive")
  end

  test "AQ-5 the issuing user cannot decide their own request", ctx do
    doc = flagged!(ctx)
    decide = D.pending_task(ctx, doc["id"], "decide")
    # The four eyes refuses the issuing person already at the claim.
    assert D.task_route(decide, ctx.tok_a, "claim", "{}").status == 403
    assert instances(ctx, "assets_commission", doc["id"]) == []
  end

  test "AQ-6 an unflagged commission posts through its own instance, as before", ctx do
    doc = D.issue!(ctx)
    assert instances(ctx, "assets_acquire", doc["id"]) == []
    assert [_one] = instances(ctx, "assets_commission", doc["id"])
    assert D.pending_task(ctx, doc["id"], "post")
  end

  test "AQ-7 the public start of the composite is refused", ctx do
    conn =
      Plug.Test.conn(
        :post,
        "/api/v1/instances",
        Jason.encode!(%{"definition_name" => "assets_acquire", "initial_variables" => %{}})
      )
      |> put_req_header("authorization", "Bearer " <> ctx.tok_a)
      |> put_req_header("content-type", "application/json")
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

    assert conn.status in [404, 422]
  end
end
