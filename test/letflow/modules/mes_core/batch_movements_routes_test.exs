Code.require_file("../stock/count_freeze_fixture.exs", __DIR__)
Code.require_file("batch_fixture.exs", __DIR__)
Code.require_file("../procurement/procurement_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.BatchMovementsRoutesTest do
  @moduledoc """
  REQ-929 (MES M4b): `POST /work-orders/:id/consume`, `.../produce` and
  `GET .../batch-movements` through the full pipeline with real tokens and two companies.
  Test names start with the acceptance criterion (AC1..AC10) they prove. Committed tenants,
  Sandbox `:auto`, `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Letflow.MesBatchFixture, only: [records!: 3]
  import Plug.Conn
  import Plug.Test

  alias Letflow.CatalogItemsFixture, as: Cat
  alias Letflow.CountFreezeFixture, as: Freeze
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.LedgerPostFixture, as: LPF
  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Installs
  alias Letflow.Modules.MesCore
  alias Letflow.Modules.MesCore.BatchMovements
  alias Letflow.Repo
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.StockPostingFixture, as: P
  alias Letflow.Support.TokenMintFixture

  @moduletag timeout: 300_000
  @base "/api/v1/modules/mes_core"

  # -- setup ------------------------------------------------------------------------------------

  defp opts, do: %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}

  # 10 units of the lot of the lot-tracked item at the masters' location, through a real receipt.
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

  # mes_core installed, stock of the ingredient, and an in-progress order with one batch record.
  defp company!(x, m, stock? \\ true) do
    {:ok, _} =
      Installs.install("mes_core", Ecto.UUID.generate(),
        prefix: x.schema,
        rationale: "REQ-929"
      )

    if stock?, do: stock!(x, m)

    product =
      Cat.item!(x.schema, Fx.unique("P"), m.uom, %{"tracking_policy" => "lot"}).record_id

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

    %{ctx: ctx, a: a, b: b}
  end

  defp call(method, path, token, body \\ nil, key \\ :auto) do
    conn =
      case body do
        nil ->
          conn(method, @base <> path)

        body ->
          conn(method, @base <> path, Jason.encode!(body))
          |> put_req_header("content-type", "application/json")
      end

    conn =
      case token do
        nil -> conn
        token -> put_req_header(conn, "authorization", "Bearer " <> token)
      end

    conn =
      cond do
        method != :post or key == :none -> conn
        key == :auto -> put_req_header(conn, "idempotency-key", Ecto.UUID.generate())
        true -> put_req_header(conn, "idempotency-key", key)
      end

    Letflow.Router.call(conn, Letflow.Router.init([]))
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

  defp ok!(conn, status \\ 200) do
    assert conn.status == status, "#{conn.status} #{conn.resp_body}"
    body_of(conn)
  end

  defp consume_body(c, quantity \\ "4", extra \\ %{}) do
    line =
      Map.merge(
        %{
          "lot_id" => c.m.lot,
          "location_id" => c.m.location,
          "quantity" => quantity,
          "responsible_id" => c.m.employee
        },
        extra
      )

    %{"lines" => [line]}
  end

  defp produce_body(c, code, extra \\ %{}),
    do:
      Map.merge(
        %{
          "lot_code" => code,
          "location_id" => c.m.location,
          "quantity" => "8",
          "responsible_id" => c.m.employee
        },
        extra
      )

  defp consume(c, body \\ nil, token \\ nil, key \\ :auto),
    do:
      call(
        :post,
        "/work-orders/#{c.order}/consume",
        token || c.tok_a,
        body || consume_body(c),
        key
      )

  defp produce(c, body \\ nil, token \\ nil, key \\ :auto),
    do:
      call(
        :post,
        "/work-orders/#{c.order}/produce",
        token || c.tok_a,
        body || produce_body(c, Fx.unique("OUT")),
        key
      )

  # -- what was written -------------------------------------------------------------------------

  defp on_hand(c, sku) do
    %{rows: [[sum]]} =
      Repo.query!(
        ~s|SELECT COALESCE(sum(on_hand), 0) FROM "#{c.schema}".ledger_balance WHERE ledger_id = 'stock' AND k1 = $1|,
        [sku]
      )

    sum
  end

  defp lots(c) do
    Repo.aggregate(
      from(r in Letflow.Entities.Record.Latest,
        where: r.entity_type == "catalog_lot" and not r.deleted
      ),
      :count,
      prefix: c.schema
    )
  end

  defp instances(c),
    do:
      Repo.aggregate(Letflow.EventStore.InstanceProjection, :count, :instance_id,
        prefix: c.schema
      )

  defp snapshot(c),
    do:
      {LPF.ledger_counts(c.schema), lots(c), instances(c), audits(c, "mes_batch_record.consumed")}

  defp audits(c, action) do
    %{rows: [[n]]} =
      Repo.query!(~s|SELECT count(*) FROM "#{c.schema}".audit_entries WHERE action = $1|, [action])

    n
  end

  # The platform's ledger audit entries of the stock ledger (the batch event register writes its own).
  defp stock_posted(c) do
    %{rows: [[n]]} =
      Repo.query!(
        ~s|SELECT count(*) FROM "#{c.schema}".audit_entries WHERE action = 'ledger.posted' AND after_state->>'ledger_id' = 'stock'|
      )

    n
  end

  defp entry(c, cause) do
    %{rows: rows} =
      Repo.query!(
        ~s|SELECT related_document_id, correlation_id FROM "#{c.schema}".ledger_entry WHERE ledger_id = 'stock' AND cause = $1|,
        [cause]
      )

    rows
  end

  defp lot_record(c, id), do: elem(CatalogItems.lookup(c.schema, id), 1)

  # -- tests ------------------------------------------------------------------------------------

  describe "AC1 consume" do
    setup :world!

    test "AC1 one negative leg per line, related document the batch record", %{a: a} do
      body = ok!(consume(a, consume_body(a, "4")))
      assert body["batch_record_id"] == a.batch and body["work_order_id"] == a.order
      assert Decimal.equal?(on_hand(a, a.m.lot_item), 6)
      assert entry(a, "batch_consume") == [[a.batch, a.order]]
      assert audits(a, "mes_batch_record.consumed") == 1
    end

    test "AC1 over the balance is 409 insufficient_balance and writes nothing", %{a: a} do
      before = snapshot(a)

      body = %{
        "lines" => hd(consume_body(a, "6")["lines"]) |> then(&[&1, Map.put(&1, "quantity", "6")])
      }

      conn = consume(a, body)
      assert conn.status == 409, conn.resp_body
      assert body_of(conn)["reason"] == "insufficient_balance"
      assert snapshot(a) == before
      assert Decimal.equal?(on_hand(a, a.m.lot_item), 10)
    end

    test "AC1 a unit other than the lot's item base unit is 422", %{a: a} do
      other = Cat.uom!(a.schema, Fx.unique("BOX")).record_id
      before = snapshot(a)
      conn = consume(a, consume_body(a, "1", %{"uom_id" => other}))
      assert %{"reason" => "unit_mismatch", "field" => "uom_id"} = ok!(conn, 422)
      assert snapshot(a) == before
    end
  end

  describe "AC2 produce" do
    setup :world!

    test "AC2 the output lot is born quarantine and posted with batch_produce", %{a: a} do
      body = ok!(produce(a, produce_body(a, "OUT-1")))
      lot = lot_record(a, body["lot_id"])
      assert lot["quality_status"] == "quarantine" and lot["item_id"] == a.product
      assert Decimal.equal?(on_hand(a, a.product), 8)
      assert entry(a, "batch_produce") == [[a.batch, a.order]]
      assert audits(a, "mes_batch_record.produced") == 1
    end

    test "AC2 with lot_hold_enabled the output lot cannot be issued before release", %{a: a} do
      %{"lot_id" => lot} = ok!(produce(a, produce_body(a, "OUT-2")))

      {:ok, _} =
        Installs.put_settings("stock", %{"lot_hold_enabled" => true}, prefix: a.schema)

      line = %{
        "catalog_item_id" => a.product,
        "catalog_uom_id" => a.m.uom,
        "catalog_lot_id" => lot,
        "quantity" => "1"
      }

      issue = D.body(a.m, nil, %{"kind" => "issue", "lines" => [line]})
      doc = P.issue!(a, Map.delete(issue, "counterparty_id"))
      task = P.pending_task(a, doc["id"], "post")

      assert {:error, {:entity_write_refused_detailed, _, _, "posting_held", _}} =
               P.complete(a, task)

      {:ok, _} = CatalogItems.set_lot_quality(a.schema, lot, "released", opts())
      assert {:ok, _} = P.complete(a, task)
    end

    test "AC2 AC8a a body that names quality_status released is 422 and no lot is created",
         %{a: a} do
      before = snapshot(a)
      conn = produce(a, produce_body(a, "OUT-3", %{"quality_status" => "released"}))
      assert %{"reason" => "field_not_allowed", "field" => "quality_status"} = ok!(conn, 422)
      assert snapshot(a) == before
    end

    test "AC2 a lot code already used for the product is 409 and writes nothing", %{a: a} do
      ok!(produce(a, produce_body(a, "OUT-4")))
      before = snapshot(a)
      conn = produce(a, produce_body(a, "OUT-4"))
      assert %{"reason" => "lot_code_taken"} = ok!(conn, 409)
      assert snapshot(a) == before
    end

    test "AC2 a refused posting leaves no lot behind", %{a: a} do
      {:ok, _} = Installs.put_settings("stock", %{"lot_hold_enabled" => true}, prefix: a.schema)

      {1, _} =
        Repo.update_all(
          from(t in Letflow.Modules.TenantModule, where: t.module_id == "stock"),
          [set: [manifest_hash: String.duplicate("d", 64)]],
          prefix: a.schema
        )

      before = snapshot(a)
      conn = produce(a)
      assert conn.status >= 400, conn.resp_body
      assert snapshot(a) == before
    end
  end

  describe "a company that has never posted stock" do
    test "AC2 produce is the company's first stock posting: 200 and a quarantine lot" do
      ctx = P.setup!([:a])
      a = company!(ctx, ctx.ma, false)

      body = ok!(produce(a))

      assert %{"quality_status" => "quarantine"} = lot_record(a, body["lot_id"])
      assert stock_posted(a) == 1
    end
  end

  describe "AC3 AC4 the order's state and recipe" do
    setup :world!

    test "AC3 an item that is not a line of the recipe version is 422 item_not_in_recipe",
         %{a: a} do
      other = Cat.item!(a.schema, Fx.unique("X"), a.m.uom, %{"tracking_policy" => "lot"})
      lot = Cat.lot!(a.schema, other.record_id, Fx.unique("XL")).record_id
      conn = consume(a, consume_body(a, "1", %{"lot_id" => lot}))
      assert %{"reason" => "item_not_in_recipe", "field" => "lines"} = ok!(conn, 422)
    end

    test "AC3 a version that is no longer approved is 409 version_not_approved", %{a: a} do
      {:ok, order} = Letflow.Modules.ReadApi.lookup(a.schema, a.order, ["mes_work_order"])

      {:ok, version} =
        Letflow.Modules.ReadApi.lookup(a.schema, order["recipe_version_id"], [
          "mes_recipe_version"
        ])

      {:ok, v2} = MesCore.create_version(a.schema, version["recipe_id"], opts())

      {:ok, _} =
        MesCore.add_line(
          a.schema,
          v2["record_id"],
          %{"item_id" => a.m.lot_item, "uom_id" => a.m.uom, "quantity" => "1"},
          opts()
        )

      {:ok, _} = MesCore.approve_version(a.schema, v2["record_id"], opts())

      for conn <- [consume(a), produce(a)],
          do: assert(%{"reason" => "version_not_approved"} = ok!(conn, 409))
    end

    test "AC4 only an in_progress order moves; the table of the other states", %{a: a} do
      for status <- ["draft", "released", "completed", "cancelled"] do
        order = records!(a.schema, a.m, Cat.item!(a.schema, Fx.unique("P"), a.m.uom).record_id)

        {:ok, fv} = Letflow.Modules.ReadApi.lookup(a.schema, order.order, ["mes_work_order"])

        {:ok, _} =
          MesCore.Recipes.run(a.schema, opts(), "test", fn actor, idem ->
            MesCore.Recipes.write(
              a.schema,
              :update,
              "mes_work_order",
              order.order,
              fv |> Map.drop(["record_id", "entity_type"]) |> Map.put("status", status),
              actor,
              idem,
              "mes_work_order.#{status}"
            )
          end)

        x = %{a | order: order.order}
        before = snapshot(a)

        for conn <- [consume(x), produce(x)],
            do: assert(%{"reason" => "order_not_in_progress"} = ok!(conn, 409))

        assert snapshot(a) == before, status
      end
    end

    test "AC3 an order with no batch record is 409 no_batches", %{a: a} do
      {:ok, fv} = Letflow.Modules.ReadApi.lookup(a.schema, a.order, ["mes_work_order"])

      {:ok, order} =
        MesCore.create_work_order(
          a.schema,
          %{
            "recipe_version_id" => fv["recipe_version_id"],
            "quantity" => "1",
            "uom_id" => a.m.uom
          },
          opts()
        )

      for to <- ["released", "in_progress"],
          do: {:ok, _} = MesCore.transition(a.schema, order["record_id"], to, opts())

      assert %{"reason" => "no_batches"} = ok!(consume(%{a | order: order["record_id"]}), 409)
    end
  end

  describe "the holder of the stock" do
    setup :world!

    test "AC1 without responsible_id only unassigned stock moves", %{a: a} do
      line = hd(consume_body(a, "1")["lines"]) |> Map.delete("responsible_id")
      before = snapshot(a)
      assert %{"reason" => "insufficient_balance"} = ok!(consume(a, %{"lines" => [line]}), 409)
      assert snapshot(a) == before
    end

    test "AC8b a responsible of the other company is the uniform 404", %{a: a, b: b} do
      before = {snapshot(a), snapshot(b)}

      for conn <- [
            consume(b, consume_body(b, "1", %{"responsible_id" => a.m.employee})),
            produce(b, produce_body(b, "X", %{"responsible_id" => a.m.employee}))
          ] do
        assert conn.status == 404, conn.resp_body
      end

      assert {snapshot(a), snapshot(b)} == before
    end
  end

  describe "AC5 AC8c who may post" do
    setup :world!

    test "AC5 the TENANT_ADMIN completes it; STOREKEEPER and others are refused 403, nothing written",
         %{ctx: ctx, a: a} do
      before = snapshot(a)

      for role <- ["STOREKEEPER", "TENANT_AUDITOR", "TASK_WORKER"] do
        token = S.token(ctx, :a, [role], sub: "r-#{role}")

        for conn <- [consume(a, nil, token), produce(a, nil, token)],
            do: assert(conn.status == 403, "#{role}: #{conn.status} #{conn.resp_body}")
      end

      assert snapshot(a) == before
      assert consume(a).status == 200
      assert produce(a).status == 200
    end

    test "AC8c an API token without the permission is refused 403", %{ctx: ctx, a: a} do
      tenant = ctx.a.tenant

      user =
        Letflow.ProcurementFixture.user!(%{schema: a.schema, slug: tenant.slug}, ["TASK_WORKER"])

      before = snapshot(a)

      for path <- ["consume", "produce"] do
        conn =
          conn(:post, "#{@base}/work-orders/#{a.order}/#{path}", "{}")
          |> put_req_header("content-type", "application/json")
          |> put_req_header("authorization", "Bearer " <> user.plaintext)
          |> put_req_header("x-tenant-slug", tenant.slug)
          |> put_req_header("idempotency-key", Ecto.UUID.generate())
          |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

        assert conn.status == 403, conn.resp_body
      end

      assert snapshot(a) == before
    end

    test "AC8d no credential is 401", %{a: a} do
      for path <- ["consume", "produce"] do
        conn = call(:post, "/work-orders/#{a.order}/#{path}", nil, %{})
        assert conn.status == 401
      end

      assert call(:get, "/work-orders/#{a.order}/batch-movements", nil).status == 401
    end

    test "AC8d an unknown host is refused and writes nothing", %{ctx: ctx, a: a} do
      # An API token is checked against the request's company, a sign-in token names its own.
      user =
        Letflow.ProcurementFixture.user!(%{schema: a.schema, slug: ctx.a.tenant.slug}, [
          "TENANT_ADMIN"
        ])

      before = snapshot(a)

      requests = [
        {:post, "consume", consume_body(a)},
        {:post, "produce", produce_body(a, Fx.unique("OUT"))},
        {:get, "batch-movements", nil}
      ]

      for {method, path, body} <- requests do
        conn =
          conn(method, "#{@base}/work-orders/#{a.order}/#{path}", body && Jason.encode!(body))
          |> put_req_header("content-type", "application/json")
          |> put_req_header("authorization", "Bearer " <> user.plaintext)
          |> put_req_header("x-tenant-slug", "no-such-company-5002")
          |> put_req_header("idempotency-key", Ecto.UUID.generate())
          |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

        assert conn.status in [401, 404], "#{path}: #{conn.status} #{conn.resp_body}"
      end

      assert snapshot(a) == before
    end

    test "AC7 STOREKEEPER cannot read the movements, TENANT_ADMIN can", %{ctx: ctx, a: a} do
      token = S.token(ctx, :a, ["STOREKEEPER"], sub: "r-read")
      path = "/work-orders/#{a.order}/batch-movements"

      assert call(:get, path, token).status == 403
      assert call(:get, path, a.tok_a).status == 200
    end

    test "AC1 no line and more than 20 lines are 422 lines_invalid", %{a: a} do
      before = snapshot(a)
      [line] = consume_body(a)["lines"]

      for lines <- [[], List.duplicate(line, 21)] do
        assert %{"reason" => "lines_invalid"} = ok!(consume(a, %{"lines" => lines}), 422)
      end

      assert snapshot(a) == before
    end
  end

  describe "AC6 idempotency" do
    setup :world!

    test "AC6 the key is required and a replayed key posts nothing twice", %{a: a} do
      before = snapshot(a)

      for path <- ["consume", "produce"] do
        body = if path == "consume", do: consume_body(a), else: produce_body(a, "K-0")
        conn = call(:post, "/work-orders/#{a.order}/#{path}", a.tok_a, body, :none)
        assert %{"reason" => "idempotency_key_required"} = ok!(conn, 400)
      end

      assert snapshot(a) == before

      key = Ecto.UUID.generate()
      body = produce_body(a, "K-1")
      posted = stock_posted(a)
      ok!(produce(a, body, nil, key))
      after_first = snapshot(a)

      for conn <- [produce(a, body, nil, key), consume(a, nil, nil, key)],
          do: assert(%{"reason" => "idempotency_key_reuse"} = ok!(conn, 409))

      assert snapshot(a) == after_first

      # One ledger audit entry and one mes_core audit entry for the posting.
      assert audits(a, "mes_batch_record.produced") == 1
      assert stock_posted(a) == posted + 1

      ok!(consume(a))
      assert audits(a, "mes_batch_record.consumed") == 1
      assert stock_posted(a) == posted + 2
    end

    test "AC6 a refused call leaves its key free for the retry", %{a: a} do
      key = Ecto.UUID.generate()
      assert consume(a, consume_body(a, "11"), nil, key).status == 409
      ok!(consume(a, consume_body(a, "1"), nil, key))
    end
  end

  describe "AC7 batch movements" do
    setup :world!

    test "AC7 lists the consume and produce legs with lot and quantity", %{a: a, b: b} do
      ok!(consume(a, consume_body(a, "3")))
      %{"lot_id" => lot} = ok!(produce(a, produce_body(a, "M-1")))

      items =
        ok!(call(:get, "/work-orders/#{a.order}/batch-movements", a.tok_a))["items"]

      assert [
               %{"cause" => "batch_consume", "lot_id" => consumed_lot, "quantity" => q1},
               %{"cause" => "batch_produce", "lot_id" => ^lot, "quantity" => q2}
             ] = items

      assert consumed_lot == a.m.lot
      assert Decimal.equal?(q1, -3) and Decimal.equal?(q2, 8)
      assert Enum.all?(items, &(&1["batch_record_id"] == a.batch))

      uniform = call(:get, "/work-orders/#{Ecto.UUID.generate()}/batch-movements", b.tok_a)
      foreign = call(:get, "/work-orders/#{a.order}/batch-movements", b.tok_a)
      assert foreign.status == 404 and uniform.status == 404
      assert Map.delete(body_of(foreign), "trace_id") == Map.delete(body_of(uniform), "trace_id")
    end
  end

  describe "AC8 D-170 negatives" do
    setup :world!

    test "AC8a crafted posting fields are refused", %{a: a} do
      before = snapshot(a)

      for extra <- [
            %{"cause" => "issue"},
            %{"cause" => "receipt"},
            %{"sign" => "1"},
            %{"related_document_id" => Ecto.UUID.generate()},
            %{"org_unit" => a.m.unit},
            %{"mark" => "reversed"}
          ] do
        for conn <- [
              produce(a, produce_body(a, Fx.unique("C"), extra)),
              consume(a, Map.merge(consume_body(a), extra)),
              consume(a, consume_body(a, "1", extra))
            ] do
          assert %{"reason" => "field_not_allowed"} = ok!(conn, 422)
        end
      end

      assert snapshot(a) == before
    end

    test "AC8b company B cannot use A's order, lot or location; nothing is written", %{
      a: a,
      b: b
    } do
      before = {snapshot(a), snapshot(b)}
      uniform = Map.delete(body_of(produce(%{b | order: Ecto.UUID.generate()})), "trace_id")

      crossed = %{b | order: a.order}

      for conn <- [
            consume(crossed),
            produce(crossed),
            consume(b, consume_body(b, "1", %{"lot_id" => a.m.lot})),
            consume(b, consume_body(b, "1", %{"location_id" => a.m.location})),
            produce(b, produce_body(b, "X", %{"location_id" => a.m.location}))
          ] do
        assert conn.status == 404, conn.resp_body
        assert Map.delete(body_of(conn), "trace_id") == uniform
      end

      assert {snapshot(a), snapshot(b)} == before
    end
  end

  describe "AC8a the movement process is module-only" do
    setup :world!

    test "AC8a a public POST /instances of mes_batch_movement is refused and writes nothing",
         %{a: a} do
      # the first movement activates the pack process
      ok!(consume(a, consume_body(a, "1")))
      before = snapshot(a)

      conn =
        conn(
          :post,
          "/api/v1/instances",
          Jason.encode!(%{
            "definition_name" => BatchMovements.definition(),
            "initial_variables" => %{"batch_record_id" => a.batch, "batch_event" => "consume"}
          })
        )
        |> put_req_header("content-type", "application/json")
        |> put_req_header("authorization", "Bearer " <> a.tok_a)
        |> put_req_header("idempotency-key", Ecto.UUID.generate())
        |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

      assert conn.status in [403, 404, 409, 422], "#{conn.status} #{conn.resp_body}"
      assert snapshot(a) == before
    end
  end

  describe "the lock order with other stock writers" do
    setup :world!

    test "AC1 a consume takes the stock ledger hold before the audit chain: no deadlock",
         %{a: a} do
      # the first movement activates the pack process
      ok!(consume(a, consume_body(a, "1")))
      test = self()

      holder =
        Task.async(fn ->
          Repo.transaction(fn ->
            :ok = Letflow.Ledger.hold_exclusive!(a.schema, "stock")
            send(test, :held)

            receive do
              :write_audit -> :ok
            after
              60_000 -> raise "not released"
            end

            {:ok, _} =
              Letflow.Audit.insert_entry(
                Repo,
                %{
                  actor_id: Ecto.UUID.generate(),
                  action: "test.lock_order",
                  resource_type: "mes_batch_record",
                  resource_id: a.batch,
                  before_state: nil,
                  after_state: %{}
                },
                a.schema
              )
          end)
        end)

      assert_receive :held, 30_000
      mover = Task.async(fn -> consume(a, consume_body(a, "1")) end)
      wait_for_advisory_waiter!(500)
      send(holder.pid, :write_audit)

      assert {:ok, _} = Task.await(holder, 60_000)
      ok!(Task.await(mover, 60_000))
      assert audits(a, "test.lock_order") == 1
      assert audits(a, "mes_batch_record.consumed") == 2
    end
  end

  # Until some backend of this database waits for an advisory lock (the consume, on the ledger hold).
  defp wait_for_advisory_waiter!(0), do: flunk("the consume never waited for the ledger hold")

  defp wait_for_advisory_waiter!(tries) do
    %{rows: [[n]]} =
      Repo.query!("""
      SELECT count(*) FROM pg_locks
      WHERE locktype = 'advisory' AND NOT granted
        AND database = (SELECT oid FROM pg_database WHERE datname = current_database())
      """)

    if n == 0 do
      receive do
      after
        20 -> wait_for_advisory_waiter!(tries - 1)
      end
    end
  end

  describe "AC9 held lots" do
    setup :world!

    test "AC9 a quarantined lot is 409 posting_held lot-quarantine when lot_hold_enabled",
         %{a: a} do
      {:ok, _} = CatalogItems.set_lot_quality(a.schema, a.m.lot, "quarantine", opts())
      {:ok, _} = Installs.put_settings("stock", %{"lot_hold_enabled" => true}, prefix: a.schema)
      before = snapshot(a)

      conn = consume(a)
      body = ok!(conn, 409)
      assert body["reason"] == "posting_held"
      assert body["details"]["held_by"] == "lot-quarantine"
      assert snapshot(a) == before
    end
  end

  describe "AC9 the count freeze" do
    test "AC9 a consume of a frozen lot's location is 409 posting_held, nothing written" do
      ctx = S.setup_oidc!([:a])
      x = Freeze.world!(ctx, :a)
      # a11 is under the frozen root and linked to the count unit only, so the server's choice of
      # org unit for the place is the unit the freeze covers
      assert Letflow.Modules.Locations.org_unit_ids_for_location(x.s, x.w.a11) == [x.w.unit]
      x = company!(x, Freeze.at(x, x.w.a11))
      Freeze.frozen!(x)
      before = snapshot(x)

      conn = consume(x)
      body = ok!(conn, 409)
      # the stock freeze guard's own reason code; `held_by` names the count order
      assert body["reason"] == "location_frozen", inspect(body)
      assert snapshot(x) == before
    end
  end

  test "AC10 the movement process of the pack is the one the routes start" do
    {:ok, pack} = File.read("priv/modules/mes_core/pack.json")
    assert [%{"process_key" => key}] = Jason.decode!(pack)["definitions"]
    assert key == BatchMovements.definition()
  end
end
