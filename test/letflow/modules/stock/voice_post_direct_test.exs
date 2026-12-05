Code.require_file("posting_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.VoicePostDirectTest do
  @moduledoc """
  T-4084: the typed "Провести" route `POST /voice/documents/:id/post-direct` and the `can_post` /
  `four_eyes_on` fields of the document read, through the full router with real tokens on committed
  tenants. No audio, no token, and the company voice switch is never turned on here.
  Tests: PD-1..PD-7.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.StockPostingFixture, as: P

  setup do
    ctx = P.setup!([:a, :b])
    ctx = Map.merge(ctx, P.tenant_b!(ctx))
    Map.put(ctx, :tok_keeper, S.token(ctx, :a, ["STOREKEEPER"], sub: "keeper-1"))
  end

  defp direct(id, tok, key \\ nil) do
    conn =
      Plug.Test.conn(:post, S.base() <> "/voice/documents/#{id}/post-direct", "{}")
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> tok)
      |> Plug.Conn.put_req_header("content-type", "application/json")

    conn = if key, do: Plug.Conn.put_req_header(conn, "idempotency-key", key), else: conn
    Letflow.Router.call(conn, Letflow.Router.init([]))
  end

  defp four_eyes!(ctx) do
    # the graph of a module-owned version is immutable by trigger: lift it for this tenant, restore after
    q =
      &Letflow.Repo.query!("ALTER TABLE \"#{ctx.schema}\".process_definitions #{&1} TRIGGER USER")

    q.("DISABLE")
    on_exit(fn -> q.("ENABLE") end)

    for d <-
          Letflow.Repo.all(
            from(d in Letflow.Definitions.ProcessDefinition, where: is_nil(d.archived_at)),
            prefix: ctx.schema
          ) do
      nodes =
        Enum.map(d.graph["nodes"], fn
          %{"id" => "post"} = n ->
            Map.put(n, "attributes", Map.put(n["attributes"] || %{}, "distinct_from", ["submit"]))

          n ->
            n
        end)

      {1, _} =
        Letflow.Repo.update_all(
          from(x in Letflow.Definitions.ProcessDefinition, where: x.id == ^d.id),
          [set: [graph: Map.put(d.graph, "nodes", nodes)]],
          prefix: ctx.schema
        )
    end
  end

  test "PD-1 posts a draft with no audio, no token and the voice switch off; audit says typed",
       ctx do
    doc = P.save!(ctx)

    assert %{"outcome" => "posted", "by" => "typed"} =
             direct(doc["id"], ctx.tok_a) |> P.status!(200)

    assert P.get!(ctx, doc["id"])["posted_at"]
    assert P.counts(ctx, doc["id"]).entries == %{"receipt" => 1}

    %{rows: rows} =
      Letflow.Repo.query!(
        "SELECT after_state FROM \"#{ctx.schema}\".audit_entries WHERE action = 'stock.document.voice_post' AND resource_id::text = $1",
        [doc["id"]]
      )

    assert Enum.any?(rows, fn [st] -> st["by"] == "typed" and st["outcome"] == "posted" end)
  end

  test "PD-2 a user without the approve right is refused 403 post_not_permitted", ctx do
    doc = P.save!(ctx)

    assert %{"reason" => "post_not_permitted"} =
             direct(doc["id"], ctx.tok_keeper) |> P.status!(403)

    assert P.get!(ctx, doc["id"])["state"] == "draft"
  end

  # The stamped definition cannot be edited and stay active, so the frozen copy of each new instance
  # gets the second-person rule instead (what a company with the rule ON has).
  defp snapshot_four_eyes!(ctx) do
    t = "\"#{ctx.schema}\".instance_definition_snapshots"

    Letflow.Repo.query!("""
    CREATE FUNCTION "#{ctx.schema}".pd_four_eyes() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN
      NEW.graph := jsonb_set(NEW.graph, '{nodes}', (SELECT jsonb_agg(CASE WHEN n->>'id' = 'post'
        THEN jsonb_set(n, '{attributes,distinct_from}', '["submit"]') ELSE n END)
        FROM jsonb_array_elements(NEW.graph->'nodes') n));
      RETURN NEW;
    END $$
    """)

    Letflow.Repo.query!(
      "CREATE TRIGGER pd_four_eyes BEFORE INSERT ON #{t} FOR EACH ROW EXECUTE FUNCTION \"#{ctx.schema}\".pd_four_eyes()"
    )
  end

  test "PD-3 a four-eyes document is never posted by the route", ctx do
    snapshot_four_eyes!(ctx)
    doc = P.save!(ctx)

    assert %{"outcome" => "issued_not_posted", "reason" => "waits_for_approval"} =
             direct(doc["id"], ctx.tok_a) |> P.status!(200)

    refute P.get!(ctx, doc["id"])["posted_at"]
  end

  test "PD-4 another tenant's id answers like an unknown id", ctx do
    foreign = D.request(:post, "/documents", ctx.tok_b, D.body(ctx.mb)) |> P.status!(201)
    a = direct(foreign["id"], ctx.tok_a) |> P.status!(404)
    b = direct(Ecto.UUID.generate(), ctx.tok_a) |> P.status!(404)
    assert Map.delete(a, "trace_id") == Map.delete(b, "trace_id")
  end

  test "PD-5 a retry with the same idempotency key replays the first outcome and posts once",
       ctx do
    doc = P.save!(ctx)
    first = direct(doc["id"], ctx.tok_a, "k-1") |> P.status!(200)
    assert %{"outcome" => "posted"} = first
    assert direct(doc["id"], ctx.tok_a, "k-1") |> P.status!(200) == first
    assert P.counts(ctx, doc["id"]).entries == %{"receipt" => 1}
  end

  test "PD-6 can_post and four_eyes_on on the document read, four-eyes OFF and ON", ctx do
    doc = P.save!(ctx)

    assert %{"can_post" => true, "four_eyes_on" => false} =
             D.request(:get, "/documents/#{doc["id"]}", ctx.tok_a) |> P.status!(200)

    assert %{"can_post" => false, "four_eyes_on" => false} =
             D.request(:get, "/documents/#{doc["id"]}", ctx.tok_keeper) |> P.status!(200)

    P.issue!(ctx)
    four_eyes!(ctx)

    assert %{"can_post" => true, "four_eyes_on" => true} =
             D.request(:get, "/documents/#{doc["id"]}", ctx.tok_a) |> P.status!(200)

    assert %{"can_post" => false, "four_eyes_on" => true} =
             D.request(:get, "/documents/#{doc["id"]}", ctx.tok_keeper) |> P.status!(200)
  end

  test "PD-7 an already issued document is refused 422 document_not_draft", ctx do
    issued = P.issue!(ctx)
    assert %{"reason" => "document_not_draft"} = direct(issued["id"], ctx.tok_a) |> P.status!(422)
  end
end
