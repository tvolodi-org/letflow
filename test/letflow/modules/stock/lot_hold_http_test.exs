Code.require_file("two_side_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.LotHoldHttpTest do
  @moduledoc """
  MES-S2 (T-4250, BP-MES-10): the lot rule of the stock posting guard through the real router.
  LH1 the setting route, LH2 setting off posts, LH3 setting on answers 409 `posting_held` and
  writes nothing, LH4 release and post again. Committed tenant, Sandbox `:auto`, `async: false`.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Installs
  alias Letflow.Repo
  alias Letflow.StockFixture, as: S
  alias Letflow.StockPostingFixture, as: P
  alias Letflow.StockTwoSideFixture, as: T

  setup do
    ctx = P.setup!()
    Map.put(ctx, :m2, T.b2!(ctx))
  end

  defp api(ctx, method, path, body, token \\ nil) do
    Plug.Test.conn(method, "/api/v1" <> path, Jason.encode!(body))
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> (token || ctx.tok_a))
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp complete_route(ctx, task) do
    Plug.Test.conn(:post, "/api/v1/tasks/#{task.id}/complete", "{}")
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> ctx.tok_a)
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp set_on!(ctx, value) do
    settings = %{"count_freeze_limit_minutes" => 120, "lot_hold_enabled" => value}
    assert {:ok, _} = Installs.put_settings("stock", settings, prefix: ctx.schema)
  end

  defp quality!(ctx, status) do
    assert {:ok, _} =
             CatalogItems.set_lot_quality(ctx.schema, ctx.ma.lot, status, %{
               actor_id: ctx.holder.id,
               idempotency_key: Ecto.UUID.generate()
             })
  end

  # stock of the lot item (default receipt carries the lot) and of the plain item at side A,
  # then a hand over document of both lines to side B, issued and ready to post.
  defp hand_over_task!(ctx) do
    receipt = P.issue!(ctx)
    P.post_and_complete!(ctx, receipt["id"])
    T.receive!(ctx, ctx.ma, "10")
    body = T.body("hand_over", ctx.ma, ctx.ma, ctx.m2)
    doc = T.issue!(ctx, body)
    {doc, P.pending_task(ctx, doc["id"], "post")}
  end

  defp entries(ctx, doc_id), do: P.counts(ctx, doc_id).entries

  defp held_audits(ctx) do
    %{rows: rows} =
      Repo.query!(
        ~s|SELECT after_state::text FROM "#{ctx.schema}".audit_entries WHERE action = 'ledger.posting_held'|,
        []
      )

    rows
  end

  test "LH1 the setting is boolean, stored through the settings route, and needs ModulesManage",
       ctx do
    ok = %{"lot_hold_enabled" => true, "count_freeze_limit_minutes" => 120}
    path = "/tenant/modules/stock/settings"
    assert api(ctx, :put, path, ok).status == 200
    assert api(ctx, :put, path, %{"lot_hold_enabled" => "yes"}).status == 422

    storekeeper = S.token(ctx, :a, ["STOREKEEPER"], sub: "sk-lh1")
    assert api(ctx, :put, path, Map.put(ok, "lot_hold_enabled", false), storekeeper).status == 403
  end

  test "LH2 with the setting off a quarantined lot is handed over", ctx do
    quality!(ctx, "quarantine")
    {doc, task} = hand_over_task!(ctx)
    conn = complete_route(ctx, task)
    assert conn.status == 200, conn.resp_body
    assert P.get!(ctx, doc["id"])["state"] == "posted"
  end

  test "LH3 and LH4 with the setting on a held lot answers 409 posting_held; released posts",
       ctx do
    quality!(ctx, "quarantine")
    set_on!(ctx, true)
    {doc, task} = hand_over_task!(ctx)

    conn = complete_route(ctx, task)
    assert conn.status == 409, conn.resp_body
    body = S.json(conn)
    assert inspect(body) =~ "posting_held"
    assert inspect(body) =~ "lot-quarantine"

    assert entries(ctx, doc["id"]) == %{}
    assert P.pending_task(ctx, doc["id"], "post").id == task.id
    assert P.get!(ctx, doc["id"])["state"] == "issued"
    assert [[state]] = held_audits(ctx)
    assert state =~ "lot-quarantine"

    quality!(ctx, "released")
    conn = complete_route(ctx, task)
    assert conn.status == 200, conn.resp_body
    assert P.get!(ctx, doc["id"])["state"] == "posted"
  end
end
