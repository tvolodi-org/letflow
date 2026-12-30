Code.require_file("../stock/count_freeze_fixture.exs", __DIR__)
Code.require_file("batch_fixture.exs", __DIR__)
Code.require_file("../procurement/procurement_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.TraceRoutesTest do
  @moduledoc """
  REQ-932 (MES M7): `GET /trace/backward/:lot_id` and `GET /trace/forward/:lot_id` through the full pipeline
  with real tokens and two companies. T1..T4, T6 and T7 of the task; T5 (source scan) is in `trace_test.exs`.
  The scenario is the P2 proof's: one raw lot, a batch that consumes it and makes a lot, a second batch that
  consumes that lot and makes the finished lot. Committed tenants, Sandbox `:auto`, `async: false`.
  """

  use Letflow.DataCase, async: false

  import Letflow.MesBatchFixture, only: [records!: 3]
  import Plug.Conn
  import Plug.Test

  alias Letflow.CatalogItemsFixture, as: Cat
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.LedgerFixture, as: LFx
  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Installs
  alias Letflow.Repo
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.StockPostingFixture, as: P
  alias Letflow.Support.TokenMintFixture

  @moduletag timeout: 300_000
  @base "/api/v1/modules/mes_core"

  # -- setup ------------------------------------------------------------------------------------

  defp opts, do: %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}

  defp stock!(x, m) do
    line = %{
      "catalog_item_id" => m.lot_item,
      "catalog_uom_id" => m.uom,
      "catalog_lot_id" => m.lot,
      "quantity" => "10"
    }

    doc = P.issue!(x, D.body(m, nil, %{"lines" => [line]}))
    P.post_and_complete!(x, doc["id"])
  end

  # mes_core installed, 10 of the raw lot in stock, an in-progress order with one batch record.
  defp company!(x, m) do
    {:ok, _} =
      Installs.install("mes_core", Ecto.UUID.generate(), prefix: x.schema, rationale: "REQ-932")

    stock!(x, m)
    product = Cat.item!(x.schema, Fx.unique("P"), m.uom, %{"tracking_policy" => "lot"}).record_id
    records = records!(x.schema, m, product)
    Map.merge(x, %{m: m, product: product, order: records.order, batch: records.batch})
  end

  defp world!(_) do
    ctx = P.setup!([:a, :b])
    other = P.tenant_b!(ctx)
    a = company!(ctx, ctx.ma)
    holder_b = TokenMintFixture.role_holder!(other.b.schema_name, ["TENANT_ADMIN"])
    ctx_b = Map.merge(ctx, %{schema: other.b.schema_name, tok_a: other.tok_b, holder: holder_b})
    b = company!(ctx_b, other.mb)
    %{ctx: ctx, a: a, b: Map.put(b, :tenant_id, other.b.tenant.id)}
  end

  defp call(method, path, token, extra \\ []) do
    conn =
      conn(method, @base <> path)
      |> then(fn c ->
        if token, do: put_req_header(c, "authorization", "Bearer " <> token), else: c
      end)

    conn =
      Enum.reduce(extra, conn, fn {k, v}, c -> put_req_header(c, k, v) end)

    Letflow.Router.call(conn, Letflow.Router.init([]))
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

  defp ok!(conn, status \\ 200) do
    assert conn.status == status, "#{conn.status} #{conn.resp_body}"
    body_of(conn)
  end

  defp post(path, token, body) do
    conn(:post, @base <> path, Jason.encode!(body))
    |> put_req_header("content-type", "application/json")
    |> put_req_header("authorization", "Bearer " <> token)
    |> put_req_header("idempotency-key", Ecto.UUID.generate())
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp consume!(c, lot, quantity) do
    line = %{
      "lot_id" => lot,
      "location_id" => c.m.location,
      "quantity" => quantity,
      "responsible_id" => c.m.employee
    }

    ok!(post("/work-orders/#{c.order}/consume", c.tok_a, %{"lines" => [line]}))
  end

  defp produce!(c, code, quantity) do
    body = %{
      "lot_code" => code,
      "location_id" => c.m.location,
      "quantity" => quantity,
      "responsible_id" => c.m.employee
    }

    ok!(post("/work-orders/#{c.order}/produce", c.tok_a, body))["lot_id"]
  end

  defp backward(c, lot, token \\ nil), do: call(:get, "/trace/backward/#{lot}", token || c.tok_a)
  defp forward(c, lot, token \\ nil), do: call(:get, "/trace/forward/#{lot}", token || c.tok_a)

  # raw (a.m.lot) -> batch 1 -> mid lot -> batch 2 -> finished lot
  defp chain!(a) do
    consume!(a, a.m.lot, "3")
    mid = produce!(a, "MID-" <> Fx.unique("L"), "5")
    {:ok, _} = CatalogItems.set_lot_quality(a.schema, mid, "released", opts())

    product2 =
      Cat.item!(a.schema, Fx.unique("P2"), a.m.uom, %{"tracking_policy" => "lot"}).record_id

    rec2 = records!(a.schema, %{a.m | lot_item: a.product}, product2)
    two = %{a | order: rec2.order, batch: rec2.batch}
    consume!(two, mid, "2")
    fin = produce!(two, "FIN-" <> Fx.unique("L"), "4")
    %{mid: mid, fin: fin, two: two}
  end

  defp counts(c) do
    %{rows: [[audit]]} = Repo.query!(~s|SELECT count(*) FROM "#{c.schema}".audit_entries|)
    %{rows: [[entries]]} = Repo.query!(~s|SELECT count(*) FROM "#{c.schema}".ledger_entry|)
    %{rows: [[legs]]} = Repo.query!(~s|SELECT count(*) FROM "#{c.schema}".ledger_leg|)
    {audit, entries, legs}
  end

  # -- tests ------------------------------------------------------------------------------------

  describe "T1 backward" do
    setup :world!

    test "T1 backward of a finished lot: batch, consumed lots with quantity and unit; consumed lot made by a batch carries it, chain not deeper",
         %{a: a} do
      %{mid: mid, fin: fin, two: two} = chain!(a)
      body = ok!(backward(a, fin))

      assert %{"lot_id" => ^fin, "item_id" => _} = body["lot"]
      assert [%{"batch" => batch, "consumed" => [line]}] = body["chain"]
      assert batch["batch_record_id"] == two.batch and batch["batch_no"] == 1
      assert batch["work_order_id"] == two.order and is_binary(batch["work_order_number"])
      assert batch["recipe_version_no"] == 1

      assert line["lot_id"] == mid and line["item_id"] == a.product

      # the quantity is the signed leg quantity of the consume leg, as the forward answer carries it
      assert Decimal.equal?(Decimal.new(line["quantity"]), -2)
      assert line["uom_id"] == a.m.uom and is_binary(line["lot_code"])

      # the consumed lot was made by batch 1: it carries that batch, and nothing deeper
      assert %{"batch_record_id" => first, "batch_no" => 1, "work_order_number" => num} =
               line["produced_by"]

      assert first == a.batch and is_binary(num)
      refute Map.has_key?(line["produced_by"], "consumed")

      mid_body = ok!(backward(a, mid))
      assert [%{"consumed" => [raw]}] = mid_body["chain"]
      assert raw["lot_id"] == a.m.lot and raw["produced_by"] == nil
      assert Decimal.equal?(Decimal.new(raw["quantity"]), -3)
    end
  end

  # REQ-932 AC4: the backward answer carries the signed leg quantity of every consumed line, as the
  # forward answer carries the signed leg quantity of every movement.
  describe "T9 signed quantities" do
    setup :world!

    test "T9 the same lot consumed twice into one batch: one entry per leg, each with its own signed quantity",
         %{a: a} do
      consume!(a, a.m.lot, "3")
      consume!(a, a.m.lot, "2")

      mid = produce!(a, "MID-" <> Fx.unique("L"), "5")
      {:ok, _} = CatalogItems.set_lot_quality(a.schema, mid, "released", opts())

      body = ok!(backward(a, mid))

      assert [%{"batch" => batch, "consumed" => [first, second]}] = body["chain"]
      assert batch["batch_record_id"] == a.batch

      for line <- [first, second] do
        assert line["lot_id"] == a.m.lot
        assert line["item_id"] == a.m.lot_item
        assert line["uom_id"] == a.m.uom
        assert is_binary(line["lot_code"])
        # the raw lot was not made by a batch
        assert line["produced_by"] == nil
      end

      # the ledger order, oldest first: the first consume, then the second
      assert Decimal.equal?(Decimal.new(first["quantity"]), -3)
      assert Decimal.equal?(Decimal.new(second["quantity"]), -2)
    end
  end

  describe "T2 forward" do
    setup :world!

    test "T2 forward of a raw lot: consume leg, other movements; unknown movement: empty list; lot not produced here: empty chain, 200",
         %{a: a} do
      chain!(a)
      body = ok!(forward(a, a.m.lot))
      causes = Enum.map(body["movements"], & &1["cause"])
      assert "batch_consume" in causes

      consume = Enum.find(body["movements"], &(&1["cause"] == "batch_consume"))
      assert consume["batch"]["batch_record_id"] == a.batch
      assert Decimal.equal?(Decimal.new(consume["quantity"]), -3)
      assert consume["uom_id"] == a.m.uom and consume["location_id"] == a.m.location

      other = Enum.reject(body["movements"], &(&1["cause"] in ["batch_consume", "batch_produce"]))
      assert [issue] = other
      assert issue["cause"] == "receipt"
      assert Decimal.equal?(Decimal.new(issue["quantity"]), 10)
      assert issue["uom_id"] == a.m.uom and issue["location_id"] == a.m.location
      assert issue["batch"] == nil

      # a lot made by a batch: the produce leg names the batch
      %{mid: mid} = chain_ids(a)
      produce = Enum.find(ok!(forward(a, mid))["movements"], &(&1["cause"] == "batch_produce"))
      assert produce["batch"]["batch_record_id"] == a.batch

      # a lot with no movement, and a lot that was not produced here
      empty = Cat.lot!(a.schema, a.m.lot_item, Fx.unique("EMPTY")).record_id
      assert %{"movements" => []} = ok!(forward(a, empty))
      assert %{"chain" => []} = ok!(backward(a, empty))
      assert %{"chain" => []} = ok!(backward(a, a.m.lot))
    end
  end

  defp chain_ids(a) do
    %{rows: rows} =
      Repo.query!(
        ~s|SELECT DISTINCT l.k5 FROM "#{a.schema}".ledger_leg l JOIN "#{a.schema}".ledger_entry e ON e.posting_seq = l.posting_seq AND e.ledger_id = l.ledger_id WHERE e.cause = 'batch_produce' AND e.related_document_id = $1|,
        [a.batch]
      )

    %{mid: rows |> List.first() |> List.first()}
  end

  describe "T3 reversal" do
    setup :world!

    test "T3 a reversed consume drops out of both answers", %{a: a} do
      %{fin: fin, two: two} = chain!(a)
      assert [_] = ok!(backward(a, fin))["chain"] |> hd() |> Map.fetch!("consumed")

      %{rows: [[entry]]} =
        Repo.query!(
          ~s|SELECT id::text FROM "#{a.schema}".ledger_entry WHERE cause = 'batch_consume' AND related_document_id = $1|,
          [two.batch]
        )

      reg =
        Map.drop(Letflow.Modules.Stock.manifest().ledger["stock"], [
          :posting_guard,
          :ledger_ids,
          :policy
        ])

      rev =
        LFx.reversal_capability(a.schema, entry,
          registration_name: "stock",
          registration: reg,
          ledger_id: "stock"
        )

      assert {:ok, _} = LFx.post_tx(rev)

      assert [%{"consumed" => []}] = ok!(backward(a, fin))["chain"]
      %{mid: mid} = chain_ids(a)
      movements = ok!(forward(a, mid))["movements"]
      assert Enum.map(movements, & &1["cause"]) == ["batch_produce"]
    end
  end

  describe "T4 refusals" do
    setup :world!

    test "T4 a refused ledger authorization (no sign-in principal) is the uniform 404; foreign, unknown, malformed lot: one body; company A's lot never in B's answer",
         %{ctx: ctx, a: a, b: b} do
      uniform = Map.delete(body_of(backward(b, Ecto.UUID.generate())), "trace_id")

      for conn <- [
            backward(b, a.m.lot),
            forward(b, a.m.lot),
            backward(b, "not-a-uuid"),
            forward(b, "not-a-uuid"),
            forward(b, Ecto.UUID.generate())
          ] do
        assert conn.status == 404, conn.resp_body
        assert Map.delete(body_of(conn), "trace_id") == uniform
      end

      # B's own answer never names A's lot or batch
      chain!(a)
      %{fin: fin_b} = chain!(b)
      text = backward(b, fin_b).resp_body <> forward(b, b.m.lot).resp_body
      refute text =~ a.m.lot
      refute text =~ a.batch

      # the ledger authorization refuses an API token (it is not a sign-in principal, the stock read
      # needs one) and the answer is the same uniform 404, although the token holds MesTraceRead
      tenant = ctx.a.tenant

      user =
        Letflow.ProcurementFixture.user!(%{schema: a.schema, slug: tenant.slug}, ["TENANT_ADMIN"])

      token_headers = [{"x-tenant-slug", tenant.slug}]
      refused = call(:get, "/trace/backward/#{a.m.lot}", user.plaintext, token_headers)
      assert refused.status == 404, refused.resp_body
      assert Map.delete(body_of(refused), "trace_id") == uniform
    end
  end

  # REQ-932 AC5: the scope of a narrowed reader reaches the legs. The value is the real shared-access
  # authorization of the tenant with its scope replaced by a node list (the scope column is the stock
  # registration's own).
  describe "T8 scope" do
    setup :world!

    defp scoped(c, ids) do
      {:ok, auth} = Letflow.Ledger.authorize_shared_access(c.schema, c.tenant_id, "stock")
      %{auth | scope: {:nodes, ids}}
    end

    defp units(c, cause) do
      %{rows: rows} =
        Repo.query!(
          ~s|SELECT DISTINCT l.k3 FROM "#{c.schema}".ledger_leg l JOIN "#{c.schema}".ledger_entry e ON e.posting_seq = l.posting_seq AND e.ledger_id = l.ledger_id WHERE e.cause = $1|,
          [cause]
        )

      List.flatten(rows)
    end

    test "T8 only the legs of the reader's org units are in the answer; hidden legs are absent",
         %{a: a, ctx: ctx} do
      %{mid: mid, fin: fin} = chain!(a)
      a = Map.put(a, :tenant_id, ctx.a.tenant.id)
      [unit] = units(a, "batch_consume")
      assert is_binary(unit) and unit != ""
      assert units(a, "batch_produce") == [unit]

      {:ok, in_fwd} = Letflow.Modules.MesCore.Trace.forward(a.schema, scoped(a, [unit]), mid)
      assert Enum.map(in_fwd["movements"], & &1["cause"]) == ["batch_produce", "batch_consume"]

      {:ok, in_bwd} = Letflow.Modules.MesCore.Trace.backward(a.schema, scoped(a, [unit]), fin)
      assert [%{"consumed" => [%{"lot_id" => ^mid}]}] = in_bwd["chain"]

      # the same lots for a reader of another unit: no leg, so no chain, no consumed line, no movement
      other = scoped(a, [Ecto.UUID.generate()])

      assert {:ok, %{"chain" => []}} =
               Letflow.Modules.MesCore.Trace.backward(a.schema, other, fin)

      assert {:ok, %{"movements" => []}} =
               Letflow.Modules.MesCore.Trace.forward(a.schema, other, mid)

      assert {:ok, %{"movements" => []}} =
               Letflow.Modules.MesCore.Trace.forward(a.schema, other, a.m.lot)

      # an empty node set sees nothing: no produce leg is visible, so the chain is empty
      assert {:ok, %{"chain" => []}} =
               Letflow.Modules.MesCore.Trace.backward(a.schema, scoped(a, []), fin)

      # a hand-built map is not an Authorized value: the read refuses it
      assert_raise FunctionClauseError, fn ->
        Letflow.Ledger.TraceRead.legs(
          %{prefix: a.schema, ledger_id: "stock", scope: :all},
          %{k1: :k1, k5: :k5, place: :k2},
          []
        )
      end

      # a scoped value without a scope column sees nothing
      nocol = %{scoped(a, [unit]) | scope_col: nil}

      assert {:ok, %{"movements" => []}} =
               Letflow.Modules.MesCore.Trace.forward(a.schema, nocol, mid)
    end
  end

  describe "T6 no write" do
    setup :world!

    test "T6 audit and ledger row counts are equal before and after; same answer on a second call",
         %{a: a} do
      %{fin: fin} = chain!(a)
      before = counts(a)
      first = {ok!(backward(a, fin)), ok!(forward(a, fin)), ok!(forward(a, a.m.lot))}
      second = {ok!(backward(a, fin)), ok!(forward(a, fin)), ok!(forward(a, a.m.lot))}
      assert first == second
      assert counts(a) == before
    end
  end

  describe "T7 negatives" do
    setup :world!

    test "T7 a crafted query parameter with a foreign tenant id is ignored", %{a: a, b: b} do
      %{fin: fin} = chain!(a)
      plain = ok!(backward(a, fin))

      crafted =
        conn(
          :get,
          "#{@base}/trace/backward/#{fin}?tenant_id=#{b.tenant_id}&lot_id=#{b.m.lot}&prefix=#{b.schema}"
        )
        |> put_req_header("authorization", "Bearer " <> a.tok_a)
        |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

      assert ok!(crafted) == plain
    end

    test "T7 STOREKEEPER and TENANT_AUDITOR are 403, TENANT_ADMIN is 200; 401 without a credential; unknown host refused",
         %{ctx: ctx, a: a} do
      for role <- ["STOREKEEPER", "TENANT_AUDITOR", "TASK_WORKER"] do
        token = S.token(ctx, :a, [role], sub: "r-#{role}")

        for conn <- [backward(a, a.m.lot, token), forward(a, a.m.lot, token)],
            do: assert(conn.status == 403, "#{role}: #{conn.status} #{conn.resp_body}")
      end

      assert backward(a, a.m.lot).status == 200
      assert forward(a, a.m.lot).status == 200
      assert call(:get, "/trace/backward/#{a.m.lot}", nil).status == 401
      assert call(:get, "/trace/forward/#{a.m.lot}", nil).status == 401

      user =
        Letflow.ProcurementFixture.user!(%{schema: a.schema, slug: ctx.a.tenant.slug}, [
          "TENANT_ADMIN"
        ])

      for dir <- ["backward", "forward"] do
        conn =
          call(:get, "/trace/#{dir}/#{a.m.lot}", user.plaintext, [
            {"x-tenant-slug", "no-such-company-5075"}
          ])

        assert conn.status == 401, conn.resp_body
      end

      # an API token without the permission is refused
      task_user =
        Letflow.ProcurementFixture.user!(%{schema: a.schema, slug: ctx.a.tenant.slug}, [
          "TASK_WORKER"
        ])

      conn =
        call(:get, "/trace/backward/#{a.m.lot}", task_user.plaintext, [
          {"x-tenant-slug", ctx.a.tenant.slug}
        ])

      assert conn.status == 403, conn.resp_body
    end
  end
end
