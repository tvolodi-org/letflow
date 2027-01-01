Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)
Code.require_file("../locations/locations_fixture.exs", __DIR__)
Code.require_file("../procurement/procurement_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.WorkOrdersRoutesTest do
  @moduledoc """
  REQ-927 (MES M3) criteria 1..9, the HTTP half: the work order and batch record routes of
  `Letflow.Modules.MesCore.Router` through the full pipeline with real tokens and two companies.
  """

  use Letflow.DataCase, async: false

  import Letflow.CatalogItemsFixture, only: [uom!: 2, item!: 3]
  import Plug.Conn
  import Plug.Test
  import Letflow.ModuleConnCase, only: [json: 1]

  alias Letflow.LocationsFixture, as: Fx
  alias Letflow.ProcurementFixture, as: Users

  @base "/api/v1/modules/mes_core"

  defp company!(prefix) do
    t = Fx.installed_tenant!(prefix)

    for id <- ["catalog_items", "codes", "stock", "mes_core"],
        do: Fx.install_module!(t.tenant_id, id)

    uom = uom!(t.schema, "KG-" <> prefix)
    flour = item!(t.schema, "FLOUR", uom.record_id)
    bread = item!(t.schema, "BREAD", uom.record_id)
    ctx = %{schema: t.schema, slug: t.slug}

    Map.merge(ctx, %{
      uom: uom.record_id,
      flour: flour.record_id,
      bread: bread.record_id,
      admin: Users.user!(ctx, ["TENANT_ADMIN"]),
      keeper: Users.user!(ctx, ["STOREKEEPER"]),
      auditor: Users.user!(ctx, ["TENANT_AUDITOR"]),
      worker: Users.user!(ctx, ["TASK_WORKER"])
    })
  end

  setup do
    %{a: company!("t5000a"), b: company!("t5000b")}
  end

  defp call(method, path, user, body \\ nil, key \\ :auto) do
    base =
      case body do
        nil ->
          conn(method, path)

        b ->
          conn(method, path, Jason.encode!(b))
          |> put_req_header("content-type", "application/json")
      end

    base
    |> put_req_header("authorization", "Bearer " <> user.plaintext)
    |> put_req_header("x-tenant-slug", user.slug)
    |> put_req_header("x-trace-id", "t-5000")
    |> idem(method, key)
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp idem(conn, :post, :auto), do: put_req_header(conn, "idempotency-key", Ecto.UUID.generate())
  defp idem(conn, :post, :none), do: conn

  defp idem(conn, :post, key) when is_binary(key),
    do: put_req_header(conn, "idempotency-key", key)

  defp idem(conn, _method, _key), do: conn

  defp post!(c, path, body, status) do
    conn = call(:post, @base <> path, c.admin, body)
    assert conn.status == status, "#{path}: #{conn.status} #{conn.resp_body}"
    json(conn)
  end

  defp approved_version!(c) do
    n = System.unique_integer([:positive])
    product = item!(c.schema, "P#{n}", c.uom).record_id
    code = "R-#{n}"

    r =
      post!(
        c,
        "/recipes",
        %{"product_item_id" => product, "code" => code, "name" => "Bread"},
        201
      )

    rid = r["record_id"]
    v = post!(c, "/recipes/#{rid}/versions", %{}, 201)
    vp = "/recipes/#{rid}/versions/#{v["record_id"]}"

    post!(
      c,
      vp <> "/lines",
      %{"item_id" => c.flour, "uom_id" => c.uom, "quantity" => "12.5"},
      201
    )

    post!(c, vp <> "/approve", %{}, 200)
    {r, v}
  end

  defp order_body(c, v, extra \\ %{}),
    do:
      Map.merge(
        %{"recipe_version_id" => v["record_id"], "quantity" => "100", "uom_id" => c.uom},
        extra
      )

  defp order!(c) do
    {_r, v} = approved_version!(c)
    post!(c, "/work-orders", order_body(c, v), 201)
  end

  defp transition!(c, o, to, status \\ 200),
    do: post!(c, "/work-orders/#{o["record_id"]}/transition", %{"to" => to}, status)

  defp in_progress!(c) do
    o = order!(c)
    transition!(c, o, "released")
    transition!(c, o, "in_progress")
    o
  end

  defp count(c, type) do
    import Ecto.Query, only: [from: 2]

    Letflow.Repo.aggregate(
      from(r in Letflow.Entities.Record.Latest, where: r.entity_type == ^type and not r.deleted),
      :count,
      prefix: c.schema
    )
  end

  test "AC1: both atoms declared and named by route policies, granted to plant roles" do
    m = Letflow.Modules.MesCore.manifest()
    assert [:MesWorkOrderManage, :MesWorkOrderRead] -- m.permissions == []

    # REQ-936 part 5: operator and shift lead write (the whole table is in mes_role_matrix_test.exs).
    assert Enum.sort(for {r, ps} <- m.role_grants, :MesWorkOrderManage in ps, do: r) ==
             [:MES_OPERATOR, :MES_SHIFT_LEAD]

    named = Enum.uniq(for {_, _, p} <- m.route_policies, do: p)
    assert [:MesWorkOrderManage, :MesWorkOrderRead] -- named == []
    assert Version.compare(m.version, "0.6.0") == :gt
  end

  test "AC2: create 201 with number and draft; sequence per year; refusals", c do
    a = c.a
    {_r, v} = approved_version!(a)
    o1 = post!(a, "/work-orders", order_body(a, v), 201)
    o2 = post!(a, "/work-orders", order_body(a, v), 201)
    year = Integer.to_string(Letflow.Identity.TenantTimezone.fallback_year(DateTime.utc_now()))
    assert o1["number"] == "WO-#{year}-000001" and o1["status"] == "draft"
    assert o2["number"] == "WO-#{year}-000002"

    other_uom = uom!(a.schema, "BOX-5000").record_id

    bad_uom =
      call(:post, @base <> "/work-orders", a.admin, order_body(a, v, %{"uom_id" => other_uom}))

    assert bad_uom.status == 422 and json(bad_uom)["reason"] == "uom_invalid"

    for q <- ["0", "-1", "abc"] do
      conn = call(:post, @base <> "/work-orders", a.admin, order_body(a, v, %{"quantity" => q}))
      assert conn.status == 422
      assert %{"reason" => "quantity_invalid", "field" => "quantity"} = json(conn)
    end

    # a draft version is not approved
    r = post!(a, "/recipes", %{"product_item_id" => a.flour, "code" => "R-2", "name" => "x"}, 201)
    draft = post!(a, "/recipes/#{r["record_id"]}/versions", %{}, 201)
    conn = call(:post, @base <> "/work-orders", a.admin, order_body(a, draft))
    assert conn.status == 409 and json(conn)["reason"] == "version_not_approved"
    assert count(a, "mes_work_order") == 2
  end

  test "AC3: the status flow as a table; other steps 409, unknown target 422", c do
    a = c.a

    flow = %{
      "draft" => ["released", "cancelled"],
      "released" => ["in_progress", "cancelled"],
      "in_progress" => ["completed", "cancelled"],
      "completed" => [],
      "cancelled" => []
    }

    states = Map.keys(flow)

    for from <- states, to <- states do
      o = order!(a)

      path =
        case from do
          "draft" -> []
          "released" -> ["released"]
          "in_progress" -> ["released", "in_progress"]
          "completed" -> ["released", "in_progress", :batch, "completed"]
          "cancelled" -> ["cancelled"]
        end

      for step <- path do
        if step == :batch do
          post!(
            a,
            "/work-orders/#{o["record_id"]}/batches",
            %{"lot_code" => "L1", "quantity" => "1"},
            201
          )
        else
          transition!(a, o, step)
        end
      end

      if to == "completed" and from == "in_progress" do
        post!(
          a,
          "/work-orders/#{o["record_id"]}/batches",
          %{"lot_code" => "L1", "quantity" => "1"},
          201
        )
      end

      conn =
        call(:post, "#{@base}/work-orders/#{o["record_id"]}/transition", a.admin, %{"to" => to})

      if to in flow[from] do
        assert conn.status == 200 and json(conn)["status"] == to
      else
        assert conn.status == 409 and json(conn)["reason"] == "transition_refused",
               "#{from}->#{to}"

        read = json(call(:get, "#{@base}/work-orders/#{o["record_id"]}", a.admin))
        assert read["status"] == from
      end
    end

    o = order!(a)

    conn =
      call(:post, "#{@base}/work-orders/#{o["record_id"]}/transition", a.admin, %{"to" => "bogus"})

    assert conn.status == 422
    assert %{"reason" => "status_invalid", "field" => "to"} = json(conn)
  end

  test "AC4: completed needs a batch record, the order stays in_progress", c do
    a = c.a
    o = in_progress!(a)

    conn =
      call(:post, "#{@base}/work-orders/#{o["record_id"]}/transition", a.admin, %{
        "to" => "completed"
      })

    assert conn.status == 409 and json(conn)["reason"] == "no_batches"

    assert json(call(:get, "#{@base}/work-orders/#{o["record_id"]}", a.admin))["status"] ==
             "in_progress"

    post!(
      a,
      "/work-orders/#{o["record_id"]}/batches",
      %{"lot_code" => "L1", "quantity" => "5"},
      201
    )

    assert transition!(a, o, "completed")["status"] == "completed"
  end

  test "AC5: batch records count from 1 on an in_progress order only; no update or delete", c do
    a = c.a
    o = order!(a)
    path = "#{@base}/work-orders/#{o["record_id"]}/batches"
    body = %{"lot_code" => "L1", "quantity" => "5"}

    conn = call(:post, path, a.admin, body)
    assert conn.status == 409 and json(conn)["reason"] == "order_not_in_progress"

    transition!(a, o, "released")
    transition!(a, o, "in_progress")
    b1 = post!(a, "/work-orders/#{o["record_id"]}/batches", body, 201)
    b2 = post!(a, "/work-orders/#{o["record_id"]}/batches", %{body | "lot_code" => "L2"}, 201)
    assert b1["batch_no"] == 1 and b2["batch_no"] == 2
    assert b1["recorded_by"] == a.admin.user_id and is_binary(b1["recorded_at"])

    bad = call(:post, path, a.admin, %{"lot_code" => " ", "quantity" => "5"})
    assert bad.status == 422 and json(bad)["field"] == "lot_code"
    bad = call(:post, path, a.admin, %{"lot_code" => "L3", "quantity" => "0"})
    assert bad.status == 422 and json(bad)["field"] == "quantity"

    for method <- [:put, :patch, :delete] do
      conn = call(method, path <> "/#{b1["record_id"]}", a.admin, %{"quantity" => "9"})
      assert conn.status in [403, 404, 405]
    end

    read = json(call(:get, "#{@base}/work-orders/#{o["record_id"]}", a.admin))
    assert Enum.map(read["batches"], & &1["batch_no"]) == [1, 2]
    assert Enum.all?(read["batches"], &(&1["quantity"] == "5" or &1["lot_code"] == "L2"))
  end

  test "AC6: list and read; unknown or foreign id is one uniform 404", c do
    %{a: a, b: b} = c
    o = order!(a)
    assert [%{"number" => _}] = json(call(:get, @base <> "/work-orders", a.admin))["items"]
    assert json(call(:get, "#{@base}/work-orders/#{o["record_id"]}", a.admin))["batches"] == []

    uniform = call(:get, "#{@base}/work-orders/#{Ecto.UUID.generate()}", a.admin).resp_body
    assert uniform == call(:get, "#{@base}/work-orders/#{o["record_id"]}", b.admin).resp_body
    assert call(:get, "#{@base}/work-orders/not-a-uuid", a.admin).status == 404
    assert json(call(:get, @base <> "/work-orders", b.admin))["items"] == []
  end

  test "AC7: Idempotency-Key required; a replay writes nothing twice; one audit entry", c do
    a = c.a
    {_r, v} = approved_version!(a)
    no_key = call(:post, @base <> "/work-orders", a.admin, order_body(a, v), :none)
    assert no_key.status == 400 and json(no_key)["reason"] == "idempotency_key_required"

    key = Ecto.UUID.generate()
    first = call(:post, @base <> "/work-orders", a.admin, order_body(a, v), key)
    assert first.status == 201
    replay = call(:post, @base <> "/work-orders", a.admin, order_body(a, v), key)
    assert replay.status == 409 and json(replay)["reason"] == "idempotency_key_reuse"
    assert count(a, "mes_work_order") == 1

    o = json(first)

    for path <- ["/transition", "/batches"] do
      conn =
        call(
          :post,
          "#{@base}/work-orders/#{o["record_id"]}#{path}",
          a.admin,
          %{"to" => "released"},
          :none
        )

      assert conn.status == 400
    end
  end

  test "AC8a: crafted completion fields are refused; a completed order cannot be re-opened", c do
    a = c.a
    {_r, v} = approved_version!(a)

    for extra <- [
          %{"status" => "completed"},
          %{"number" => "WO-1999-000001"},
          %{"recorded_by" => a.admin.user_id}
        ] do
      conn = call(:post, @base <> "/work-orders", a.admin, order_body(a, v, extra))
      assert conn.status == 422 and json(conn)["reason"] == "field_not_allowed"
    end

    assert count(a, "mes_work_order") == 0

    o = in_progress!(a)
    path = "#{@base}/work-orders/#{o["record_id"]}"

    for extra <- [
          %{"batch_no" => "7"},
          %{"recorded_by" => a.admin.user_id},
          %{"recorded_at" => "2020-01-01T00:00:00Z"},
          %{"status" => "completed"}
        ] do
      conn =
        call(
          :post,
          path <> "/batches",
          a.admin,
          Map.merge(%{"lot_code" => "L", "quantity" => "1"}, extra)
        )

      assert conn.status == 422 and json(conn)["reason"] == "field_not_allowed"
    end

    post!(
      a,
      "/work-orders/#{o["record_id"]}/batches",
      %{"lot_code" => "L", "quantity" => "1"},
      201
    )

    transition!(a, o, "completed")

    for body <- [
          %{"to" => "in_progress"},
          %{"to" => "draft"},
          %{"to" => "completed", "status" => "draft"}
        ] do
      assert call(:post, path <> "/transition", a.admin, body).status in [409, 422]
    end

    assert json(call(:get, path, a.admin))["status"] == "completed"
  end

  test "AC8b: company B gets the uniform 404 on every route and for A's version id", c do
    %{a: a, b: b} = c
    {_r, v} = approved_version!(a)
    o = post!(a, "/work-orders", order_body(a, v), 201)
    oid = o["record_id"]
    uniform = call(:get, "#{@base}/work-orders/#{Ecto.UUID.generate()}", b.admin).resp_body

    for {method, path, body} <- [
          {:get, "#{@base}/work-orders/#{oid}", nil},
          {:post, "#{@base}/work-orders/#{oid}/transition", %{"to" => "released"}},
          {:post, "#{@base}/work-orders/#{oid}/batches", %{"lot_code" => "L", "quantity" => "1"}},
          {:post, @base <> "/work-orders", order_body(b, v)}
        ] do
      conn = call(method, path, b.admin, body)
      assert conn.status == 404
      assert conn.resp_body == uniform
    end

    assert json(call(:get, "#{@base}/work-orders/#{oid}", a.admin))["status"] == "draft"
    assert count(b, "mes_work_order") == 0
  end

  test "AC8c: the permission matrix per route", c do
    a = c.a
    o = order!(a)
    oid = o["record_id"]

    writes = [
      {@base <> "/work-orders",
       %{"recipe_version_id" => o["recipe_version_id"], "quantity" => "1", "uom_id" => a.uom}},
      {"#{@base}/work-orders/#{oid}/transition", %{"to" => "released"}},
      {"#{@base}/work-orders/#{oid}/batches", %{"lot_code" => "L", "quantity" => "1"}}
    ]

    reads = [@base <> "/work-orders", "#{@base}/work-orders/#{oid}"]

    for user <- [a.keeper, a.auditor, a.worker] do
      for {path, body} <- writes, do: assert(call(:post, path, user, body).status == 403)
      for path <- reads, do: assert(call(:get, path, user).status == 403)
    end

    for path <- reads, do: assert(call(:get, path, a.admin).status == 200)
    assert count(a, "mes_work_order") == 1
    assert json(call(:get, "#{@base}/work-orders/#{oid}", a.admin))["status"] == "draft"
  end

  test "AC8d: no credential is 401, an unknown host is 404 or 401", c do
    a = c.a

    anon =
      conn(:get, @base <> "/work-orders")
      |> put_req_header("x-tenant-slug", a.slug)
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

    assert anon.status == 401

    unknown =
      conn(:get, @base <> "/work-orders")
      |> put_req_header("authorization", "Bearer " <> a.admin.plaintext)
      |> put_req_header("x-tenant-slug", "no-such-company-5000")
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

    assert unknown.status in [401, 404]
  end
end
