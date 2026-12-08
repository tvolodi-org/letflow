Code.require_file("stock_fixture.exs", __DIR__)
Code.require_file("documents_fixture.exs", __DIR__)
Code.require_file("posting_fixture.exs", __DIR__)
Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.MinimumsTest do
  @moduledoc """
  T-4225 / BP-STOCK-56 / D-269: the minimum quantity per item and place (`PUT/GET/DELETE /minimums`)
  and the low-stock list (`GET /minimums?below=true`), through the full router with real tokens on
  committed tenants. Test ids M1..M17 follow the design. `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.CatalogItemsFixture, as: Cat
  alias Letflow.Identity.User
  alias Letflow.Modules.Locations
  alias Letflow.Repo
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.StockPostingFixture, as: P
  alias Letflow.Support.RoleScopeGrantsFixture, as: RSG

  @moduletag timeout: 300_000

  setup do
    ctx = P.setup!([:a, :b, :s])
    ctx = Map.merge(ctx, P.tenant_b!(ctx))

    on_exit(fn -> Application.delete_env(:letflow, :stock_minimum_cap) end)

    Map.merge(ctx, %{tok_sk: S.token(ctx, :a, ["STOREKEEPER"], sub: "min-keeper")})
  end

  defp req(method, path, tok, body \\ nil), do: D.request(method, path, tok, body)

  defp status!(conn, status) do
    assert conn.status == status, "expected #{status}, got #{conn.status}: #{conn.resp_body}"
    conn
  end

  defp put_min(_ctx, tok, m, extra \\ %{}) do
    body = Map.merge(%{"sku" => m.item, "location" => m.location, "minimum" => "5"}, extra)
    req(:put, "/minimums", tok, body)
  end

  defp rows(ctx, query \\ "") do
    req(:get, "/minimums" <> query, ctx.tok_a) |> status!(200) |> S.json() |> Map.fetch!("rows")
  end

  defp count(schema), do: Repo.aggregate("stock_minimum", :count, prefix: schema)

  defp receive!(ctx, m, qty) do
    S.post!(ctx.schema, "receipt", %{
      lines: [S.line(m.item, qty, %{to: S.side(m.unit, m.location)})]
    })
  end

  test "M1 the migration creates stock_minimum with a unique pair index", ctx do
    {:ok, %{rows: idx}} =
      Repo.query(
        "SELECT indexname FROM pg_indexes WHERE schemaname = $1 AND tablename = 'stock_minimum'",
        [ctx.schema]
      )

    assert ["stock_minimum_pair_index"] in idx
    assert count(ctx.schema) == 0
  end

  test "M2 STOREKEEPER sets a minimum; a second PUT replaces it (one row)", ctx do
    body = put_min(ctx, ctx.tok_sk, ctx.ma) |> status!(200) |> S.json()
    assert body["minimum"] == "5" and body["sku"] == ctx.ma.item
    put_min(ctx, ctx.tok_sk, ctx.ma, %{"minimum" => 7}) |> status!(200)
    assert count(ctx.schema) == 1
    assert [%{"minimum" => "7"}] = rows(ctx)
  end

  test "M3 TENANT_ADMIN sets a minimum", ctx do
    put_min(ctx, ctx.tok_a, ctx.ma, %{"minimum" => "2.5"}) |> status!(200)
    assert [%{"minimum" => "2.5"}] = rows(ctx)
  end

  test "M4 the list carries names, codes, on_hand and below", ctx do
    put_min(ctx, ctx.tok_a, ctx.ma) |> status!(200)
    [row] = rows(ctx)
    assert row["item_code"] =~ "I" and is_binary(row["item_name"])
    assert row["location_code"] =~ "L" and is_binary(row["location_name"])
    assert row["on_hand"] == "0" and row["below"] == true
  end

  test "M5 below: stock 3 under minimum 5 is listed with shortfall 2", ctx do
    receive!(ctx, ctx.ma, "3")
    put_min(ctx, ctx.tok_a, ctx.ma) |> status!(200)
    assert [row] = rows(ctx, "?below=true")
    assert row["on_hand"] == "3" and row["shortfall"] == "2" and row["below"] == true
  end

  test "M6 not below: minimum 2 with stock 3 is not in the low list but in the full list", ctx do
    receive!(ctx, ctx.ma, "3")
    put_min(ctx, ctx.tok_a, ctx.ma, %{"minimum" => "2"}) |> status!(200)
    assert rows(ctx, "?below=true") == []
    assert [%{"below" => false, "shortfall" => "0"}] = rows(ctx, "?below=false")
  end

  test "M7 a pair without a minimum is never listed", ctx do
    receive!(ctx, ctx.ma, "1")
    assert rows(ctx) == []
    assert rows(ctx, "?below=true") == []
  end

  test "M8 per place: only the place under its minimum is listed", ctx do
    {:ok, l2} =
      Locations.create_node(
        ctx.schema,
        %{
          "code" => "L2-#{System.unique_integer([:positive])}",
          "name" => "L2",
          "node_kind" => "zone"
        },
        %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}
      )

    receive!(ctx, ctx.ma, "10")
    put_min(ctx, ctx.tok_a, ctx.ma) |> status!(200)
    put_min(ctx, ctx.tok_a, ctx.ma, %{"location" => l2["record_id"]}) |> status!(200)
    assert [row] = rows(ctx, "?below=true")
    assert row["location"] == l2["record_id"]
  end

  test "M9 a pair with no ledger rows has on_hand 0 and is below", ctx do
    put_min(ctx, ctx.tok_a, ctx.ma, %{"minimum" => "1"}) |> status!(200)
    assert [%{"on_hand" => "0", "below" => true}] = rows(ctx, "?below=true")
  end

  test "M10 negative, non-numeric, exponent, long, extra key and non-map are refused", ctx do
    for v <- [-1, "-1", "abc", "1e3", "123456789012345678901", "1.1234567", nil] do
      body = put_min(ctx, ctx.tok_a, ctx.ma, %{"minimum" => v}) |> status!(422) |> S.json()
      assert body["reason"] == "minimum_invalid"
    end

    put_min(ctx, ctx.tok_a, ctx.ma, %{"x" => 1}) |> status!(422)
    req(:put, "/minimums", ctx.tok_a, [1]) |> status!(422)
    put_min(ctx, ctx.tok_a, ctx.ma, %{"sku" => "not-a-uuid"}) |> status!(422)
    assert count(ctx.schema) == 0
  end

  test "M11 an item or place of another company is 404 and nothing is written", ctx do
    put_min(ctx, ctx.tok_a, %{item: ctx.mb.item, location: ctx.ma.location}) |> status!(404)
    put_min(ctx, ctx.tok_a, %{item: ctx.ma.item, location: ctx.mb.location}) |> status!(404)
    assert count(ctx.schema) == 0 and count(ctx.b.schema_name) == 0
  end

  test "M12 an inactive item is 422 master_inactive", ctx do
    uom = Cat.uom!(ctx.schema, "MIN#{System.unique_integer([:positive])}")

    item =
      Cat.item!(ctx.schema, "MI#{System.unique_integer([:positive])}", uom.record_id, %{
        "active" => false
      })

    m = %{item: item.record_id, location: ctx.ma.location}
    body = put_min(ctx, ctx.tok_a, m) |> status!(422) |> S.json()
    assert body["reason"] == "master_inactive"
  end

  test "M13 a role without the permission gets 403 on all three routes", ctx do
    tok = S.token(ctx, :a, ["TASK_WORKER"], sub: "min-worker")
    put_min(ctx, tok, ctx.ma) |> status!(403)
    req(:get, "/minimums", tok) |> status!(403)
    req(:delete, "/minimums/#{Ecto.UUID.generate()}", tok) |> status!(403)
  end

  # Not covered by a test: two concurrent PUTs of the same NEW (item, place) pair. A sequential test cannot
  # force that race; the arbiter is the unique index with `ON CONFLICT ... DO UPDATE` in `Minimums.put/3`
  # (the later writer wins, no unique_violation escapes), and the returned-id path is run by M2/M15/M18.
  test "M14 a scoped caller gets the uniform 404 on GET, PUT and DELETE", ctx do
    s = S.tenant!("stk-ms", ctx.names.s)
    node = RSG.node!(s.schema_name)
    tok = S.token(ctx, :s, ["TENANT_ADMIN"], sub: "min-scoped")
    S.get("/balances", tok) |> status!(200)

    _ =
      RSG.raw_delete_rows!(
        s.schema_name,
        RSG.group_of!(s.schema_name, "TENANT_ADMIN"),
        "TENANT_ADMIN"
      )

    user = Repo.one!(from(u in User, where: u.username == "min-scoped"), prefix: s.schema_name)
    :ok = RSG.raw_user_row!(s.schema_name, user.id, "TENANT_ADMIN", node)

    req(:get, "/minimums", tok) |> status!(404)

    req(:put, "/minimums", tok, %{
      "sku" => ctx.ma.item,
      "location" => ctx.ma.location,
      "minimum" => 1
    })
    |> status!(404)

    req(:delete, "/minimums/#{Ecto.UUID.generate()}", tok) |> status!(404)
  end

  test "M15delete removes the row; unknown and non-uuid ids are 404", ctx do
    id = put_min(ctx, ctx.tok_a, ctx.ma) |> status!(200) |> S.json() |> Map.fetch!("id")
    req(:delete, "/minimums/#{id}", ctx.tok_a) |> status!(204)
    assert count(ctx.schema) == 0 and rows(ctx) == []
    req(:delete, "/minimums/#{id}", ctx.tok_a) |> status!(404)
    req(:delete, "/minimums/zzz", ctx.tok_a) |> status!(404)
  end

  test "M18 another company's minimum id is the same 404 as an unknown id and survives", ctx do
    id = put_min(ctx, ctx.tok_a, ctx.ma) |> status!(200) |> S.json() |> Map.fetch!("id")
    foreign = req(:delete, "/minimums/#{id}", ctx.tok_b)
    unknown = req(:delete, "/minimums/#{Ecto.UUID.generate()}", ctx.tok_b)
    assert foreign.status == 404 and unknown.status == 404
    strip = fn b -> b |> Jason.decode!() |> Map.delete("trace_id") end
    assert strip.(foreign.resp_body) == strip.(unknown.resp_body)
    assert count(ctx.schema) == 1
  end

  test "M19 the list of one company never carries another company's minimum", ctx do
    id = put_min(ctx, ctx.tok_a, ctx.ma) |> status!(200) |> S.json() |> Map.fetch!("id")
    other = req(:get, "/minimums", ctx.tok_b) |> status!(200) |> S.json() |> Map.fetch!("rows")
    assert other == []
    refute Enum.any?(other, &(&1["id"] == id))
    assert [%{"id" => ^id}] = rows(ctx)
  end

  test "M16 the cap: a new pair over the cap is 422, replacing an existing pair is 200", ctx do
    Application.put_env(:letflow, :stock_minimum_cap, 1)
    put_min(ctx, ctx.tok_a, ctx.ma) |> status!(200)

    other = D.masters!(ctx.schema)
    body = put_min(ctx, ctx.tok_a, other) |> status!(422) |> S.json()
    assert body["reason"] == "too_many_minimums"
    put_min(ctx, ctx.tok_a, ctx.ma, %{"minimum" => "9"}) |> status!(200)
    assert count(ctx.schema) == 1
  end

  test "M17 reading writes nothing", ctx do
    put_min(ctx, ctx.tok_a, ctx.ma) |> status!(200)
    before = count(ctx.schema)
    rows(ctx)
    rows(ctx, "?below=true")
    assert count(ctx.schema) == before
    req(:get, "/minimums?x=1", ctx.tok_a) |> status!(422)
    req(:get, "/minimums?below=maybe", ctx.tok_a) |> status!(422)
  end
end
