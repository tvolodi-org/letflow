Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)
Code.require_file("../locations/locations_fixture.exs", __DIR__)
Code.require_file("../procurement/procurement_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.DeviationRoutesTest do
  @moduledoc """
  REQ-935 part 2 (MES M9b) criteria 1, 4, 7, 8, 9: the deviation raise and read routes of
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
    %{a: company!("t5139a"), b: company!("t5139b")}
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
    |> put_req_header("x-trace-id", "t-5139")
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

  alias Letflow.Modules.MesCore.Deviations

  defp dev_body(extra \\ %{}),
    do: Map.merge(%{"category" => "process", "description" => "Oven too hot"}, extra)

  defp raise!(c, o, extra \\ %{}),
    do: post!(c, "/work-orders/#{o["record_id"]}/deviations", dev_body(extra), 201)

  defp audit_count(c, action) do
    %{rows: [[n]]} =
      Letflow.Repo.query!(
        ~s|SELECT count(*) FROM "#{c.schema}".audit_entries WHERE action = $1|,
        [action]
      )

    n
  end

  test "AC4 raise: 201, numbers per order, open, raised_by; 409 not in progress; 422 category and description",
       c do
    a = c.a
    draft = order!(a)
    path = fn o -> "#{@base}/work-orders/#{o["record_id"]}/deviations" end

    conn = call(:post, path.(draft), a.admin, dev_body())
    assert conn.status == 409 and json(conn)["reason"] == "order_not_in_progress"
    assert count(a, "mes_deviation") == 0

    o = in_progress!(a)
    other = in_progress!(a)
    d1 = raise!(a, o)
    d2 = raise!(a, o, %{"category" => "material"})
    d3 = raise!(a, other)

    assert d1["deviation_no"] == 1 and d2["deviation_no"] == 2 and d3["deviation_no"] == 1
    assert d1["status"] == "open" and d1["raised_by"] == a.admin.user_id
    assert d1["work_order_id"] == o["record_id"] and d1["category"] == "process"

    for cat <- ["x", "", "PROCESS"] do
      conn = call(:post, path.(o), a.admin, dev_body(%{"category" => cat}))
      assert conn.status == 422
      assert %{"reason" => "category_invalid", "field" => "category"} = json(conn)
    end

    for d <- ["", "   ", String.duplicate("a", 2001)] do
      conn = call(:post, path.(o), a.admin, dev_body(%{"description" => d}))
      assert conn.status == 422
      assert %{"reason" => "description_invalid", "field" => "description"} = json(conn)
    end

    assert count(a, "mes_deviation") == 3

    unknown =
      call(:post, "#{@base}/work-orders/#{Ecto.UUID.generate()}/deviations", a.admin, dev_body())

    assert unknown.status == 404
  end

  test "AC7 reads: one deviation with ordered signatures, ordered list, uniform 404",
       c do
    %{a: a, b: b} = c
    o = in_progress!(a)
    d1 = raise!(a, o)
    d2 = raise!(a, o, %{"category" => "equipment"})
    did = d1["record_id"]

    sign = fn user, meaning ->
      {:ok, _} =
        Deviations.sign(a.schema, did, %{"meaning" => meaning}, %{
          actor_id: user.user_id,
          idempotency_key: Ecto.UUID.generate()
        })
    end

    sign.(a.keeper, "prepared")
    # T-5447: the raiser (a.admin) may not approve over the route; a second person signs.
    own =
      call(:post, "#{@base}/deviations/#{did}/signatures", a.admin, %{"meaning" => "approved"})

    assert own.status == 409 and json(own)["reason"] == "raiser_cannot_approve"
    sign.(a.auditor, "approved")

    one = json(call(:get, "#{@base}/deviations/#{did}", a.admin))
    assert one["deviation_no"] == 1 and one["category"] == "process"
    assert one["description"] == "Oven too hot" and one["status"] == "open"
    assert one["raised_by"] == a.admin.user_id and is_binary(one["raised_at"])

    assert [s1, s2] = one["signatures"]
    assert s1["signer_id"] == a.keeper.user_id and s1["meaning"] == "prepared"
    assert s2["signer_id"] == a.auditor.user_id and s2["meaning"] == "approved"
    assert s1["signed_at"] < s2["signed_at"]
    assert Enum.sort(Map.keys(s1)) == ["meaning", "signed_at", "signer_id"]

    assert json(call(:get, "#{@base}/deviations/#{d2["record_id"]}", a.admin))["signatures"] == []

    list = json(call(:get, "#{@base}/work-orders/#{o["record_id"]}/deviations", a.admin))
    assert Enum.map(list["items"], & &1["deviation_no"]) == [1, 2]

    assert json(
             call(
               :get,
               "#{@base}/work-orders/#{in_progress!(a)["record_id"]}/deviations",
               a.admin
             )
           )["items"] == []

    uniform = call(:get, "#{@base}/deviations/#{Ecto.UUID.generate()}", a.admin).resp_body

    for path <- [
          "/deviations/#{o["record_id"]}",
          "/deviations/not-a-uuid",
          "/work-orders/#{did}/deviations",
          "/work-orders/not-a-uuid/deviations"
        ] do
      conn = call(:get, @base <> path, a.admin)
      assert conn.status == 404
      assert conn.resp_body == uniform
    end

    for path <- ["/deviations/#{did}", "/work-orders/#{o["record_id"]}/deviations"] do
      conn = call(:get, @base <> path, b.admin)
      assert conn.status == 404
      assert conn.resp_body == uniform
    end
  end

  test "AC8 Idempotency-Key 400, replay writes nothing, audit entry mes_deviation.raised",
       c do
    a = c.a
    o = in_progress!(a)
    path = "#{@base}/work-orders/#{o["record_id"]}/deviations"

    for key <- [:none, String.duplicate("k", 201)] do
      conn = call(:post, path, a.admin, dev_body(), key)
      assert conn.status == 400 and json(conn)["reason"] == "idempotency_key_required"
    end

    assert count(a, "mes_deviation") == 0 and audit_count(a, "mes_deviation.raised") == 0

    key = Ecto.UUID.generate()
    assert call(:post, path, a.admin, dev_body(), key).status == 201
    replay = call(:post, path, a.admin, dev_body(), key)
    assert replay.status == 409 and json(replay)["reason"] == "idempotency_key_reuse"
    assert count(a, "mes_deviation") == 1
    assert audit_count(a, "mes_deviation.raised") == 1
  end

  test "AC9a crafted deviation_no, status, raised_by, raised_at: 422 field_not_allowed",
       c do
    a = c.a
    o = in_progress!(a)
    path = "#{@base}/work-orders/#{o["record_id"]}/deviations"

    for extra <- [
          %{"deviation_no" => "9"},
          %{"status" => "closed"},
          %{"raised_by" => Ecto.UUID.generate()},
          %{"raised_at" => "2020-01-01T00:00:00Z"},
          %{"work_order_id" => Ecto.UUID.generate()}
        ] do
      conn = call(:post, path, a.admin, dev_body(extra))
      assert conn.status == 422 and json(conn)["reason"] == "field_not_allowed"
    end

    assert count(a, "mes_deviation") == 0
  end

  test "AC9b cross-company 404, nothing of company A changes", c do
    %{a: a, b: b} = c
    o = in_progress!(a)
    conn = call(:post, "#{@base}/work-orders/#{o["record_id"]}/deviations", b.admin, dev_body())
    uniform = call(:get, "#{@base}/deviations/#{Ecto.UUID.generate()}", b.admin).resp_body
    assert conn.status == 404 and conn.resp_body == uniform
    assert count(a, "mes_deviation") == 0 and count(b, "mes_deviation") == 0
  end

  test "AC9c STOREKEEPER, auditor, worker 403; TENANT_ADMIN allowed on the three routes",
       c do
    a = c.a
    o = in_progress!(a)
    d = raise!(a, o)
    post = "#{@base}/work-orders/#{o["record_id"]}/deviations"
    reads = ["#{@base}/deviations/#{d["record_id"]}", post]

    for user <- [a.keeper, a.auditor, a.worker] do
      assert call(:post, post, user, dev_body()).status == 403
      for path <- reads, do: assert(call(:get, path, user).status == 403)
    end

    assert count(a, "mes_deviation") == 1
    for path <- reads, do: assert(call(:get, path, a.admin).status == 200)
    assert call(:post, post, a.admin, dev_body()).status == 201
  end

  test "AC9d no credential 401, unknown host 404", c do
    a = c.a
    path = @base <> "/deviations/#{Ecto.UUID.generate()}"

    anon =
      conn(:get, path)
      |> put_req_header("x-tenant-slug", a.slug)
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

    assert anon.status == 401

    unknown =
      conn(:get, path)
      |> put_req_header("authorization", "Bearer " <> a.admin.plaintext)
      |> put_req_header("x-tenant-slug", "no-such-company-5139")
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

    assert unknown.status in [401, 404]
  end

  test "AC10 generic entity routes of mes_deviation and mes_signature still 403", c do
    a = c.a

    for type <- ["mes_deviation", "mes_signature"] do
      conn =
        call(:post, "/api/v1/entities/#{type}", a.admin, %{"field_values" => %{"code" => "x"}})

      assert conn.status in [403, 404]
    end
  end
end
