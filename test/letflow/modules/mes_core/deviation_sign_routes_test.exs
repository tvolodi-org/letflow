Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)
Code.require_file("../locations/locations_fixture.exs", __DIR__)
Code.require_file("../procurement/procurement_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.DeviationSignRoutesTest do
  @moduledoc """
  REQ-935 part 3 (MES M9c) criteria 5, 6, 7, 8, 9: the sign and close routes of a deviation
  (`Letflow.Modules.MesCore.Router`) through the full pipeline with real tokens and two companies.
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
      worker: Users.user!(ctx, ["TASK_WORKER"]),
      admin2: Users.user!(ctx, ["TENANT_ADMIN"])
    })
  end

  setup do
    %{a: company!("t5140a"), b: company!("t5140b")}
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
    |> put_req_header("x-trace-id", "t-5140")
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

  defp dev_body(extra \\ %{}),
    do: Map.merge(%{"category" => "process", "description" => "Oven too hot"}, extra)

  defp deviation!(c) do
    o = in_progress!(c)
    {o, post!(c, "/work-orders/#{o["record_id"]}/deviations", dev_body(), 201)}
  end

  defp audit_count(c, action) do
    %{rows: [[n]]} =
      Letflow.Repo.query!(
        ~s|SELECT count(*) FROM "#{c.schema}".audit_entries WHERE action = $1|,
        [action]
      )

    n
  end

  defp sign(c, d, body, user \\ nil, key \\ :auto),
    do:
      call(:post, "#{@base}/deviations/#{d["record_id"]}/signatures", user || c.admin, body, key)

  defp close(c, d, body \\ %{}, user \\ nil, key \\ :auto),
    do: call(:post, "#{@base}/deviations/#{d["record_id"]}/close", user || c.admin, body, key)

  test "AC5 sign: 201 with signer, meaning, signed_at, deviation_id; four keys; refusals", c do
    %{a: a, b: b} = c
    {_o, d} = deviation!(a)

    conn = sign(a, d, %{"meaning" => "prepared"})
    assert conn.status == 201, conn.resp_body
    s = json(conn)
    assert s["signer_id"] == a.admin.user_id and s["meaning"] == "prepared"
    assert s["deviation_id"] == d["record_id"] and is_binary(s["signed_at"])

    # T-5447: the raiser (a.admin) may not sign these; a second person does.
    for m <- ["verified", "approved", "released"] do
      {_o, d2} = deviation!(a)
      own = sign(a, d2, %{"meaning" => m})
      assert own.status == 409 and json(own)["reason"] == "raiser_cannot_approve"
      assert sign(a, d2, %{"meaning" => m}, a.admin2).status == 201
    end

    for m <- ["Reviewed", "", "PREPARED"] do
      conn = sign(a, d, %{"meaning" => m}, a.admin2)
      assert conn.status == 422
      assert %{"reason" => "meaning_invalid", "field" => "meaning"} = json(conn)
    end

    nontext = sign(a, d, %{"meaning" => 7}, a.admin2)
    assert nontext.status == 422
    assert %{"reason" => "field_invalid", "field" => "meaning"} = json(nontext)

    dup = sign(a, d, %{"meaning" => "prepared"})
    assert dup.status == 409 and json(dup)["reason"] == "already_signed"
    assert sign(a, d, %{"meaning" => "approved"}, a.admin2).status == 201

    {_o, d3} = deviation!(a)
    assert sign(a, d3, %{"meaning" => "approved"}, a.admin2).status == 201
    assert close(a, d3).status == 200
    late = sign(a, d3, %{"meaning" => "approved"}, a.admin2)
    assert late.status == 409 and json(late)["reason"] == "deviation_closed"

    uniform = call(:get, "#{@base}/deviations/#{Ecto.UUID.generate()}", a.admin).resp_body
    {o, _} = deviation!(a)

    for id <- [Ecto.UUID.generate(), "not-a-uuid", o["record_id"]] do
      conn = sign(a, %{"record_id" => id}, %{"meaning" => "prepared"})
      assert conn.status == 404 and conn.resp_body == uniform
    end

    conn = sign(b, d, %{"meaning" => "prepared"}, b.admin)
    assert conn.status == 404 and conn.resp_body == uniform
  end

  test "AC6 close: not_signed 409; with a signature 200 closed; again 409; open to closed only",
       c do
    a = c.a
    {_o, d} = deviation!(a)
    r = close(a, d)
    assert r.status == 409 and json(r)["reason"] == "not_signed"

    assert sign(a, d, %{"meaning" => "approved"}, a.admin2).status == 201
    ok = close(a, d)
    assert ok.status == 200 and json(ok)["status"] == "closed"

    assert json(call(:get, "#{@base}/deviations/#{d["record_id"]}", a.admin))["status"] ==
             "closed"

    again = close(a, d)
    assert again.status == 409 and json(again)["reason"] == "deviation_closed"
    assert close(a, %{"record_id" => Ecto.UUID.generate()}).status == 404
  end

  # T-5447: one TENANT_ADMIN raises, signs "approved" and closes. Every step of it is refused.
  test "T-5447 one person cannot raise, approve and close a deviation", c do
    a = c.a
    {_o, d} = deviation!(a)

    approve = sign(a, d, %{"meaning" => "approved"})
    assert approve.status == 409 and json(approve)["reason"] == "raiser_cannot_approve"

    none = close(a, d)
    assert none.status == 409 and json(none)["reason"] == "not_signed"

    assert sign(a, d, %{"meaning" => "prepared"}).status == 201
    own = close(a, d)
    assert own.status == 409 and json(own)["reason"] == "not_approved"

    assert json(call(:get, "#{@base}/deviations/#{d["record_id"]}", a.admin))["status"] == "open"
    assert audit_count(a, "mes_deviation.closed") == 0
  end

  test "AC8 Idempotency-Key 400, replay writes nothing, audit entries in the same transaction",
       c do
    a = c.a
    {_o, d} = deviation!(a)

    for key <- [:none, String.duplicate("k", 201)] do
      conn = sign(a, d, %{"meaning" => "prepared"}, nil, key)
      assert conn.status == 400 and json(conn)["reason"] == "idempotency_key_required"
      assert close(a, d, %{}, nil, key).status == 400
    end

    assert count(a, "mes_signature") == 0 and audit_count(a, "mes_signature.signed") == 0

    key = Ecto.UUID.generate()
    assert sign(a, d, %{"meaning" => "prepared"}, nil, key).status == 201
    replay = sign(a, d, %{"meaning" => "prepared"}, nil, key)

    # the same signer already signed, so the writer answers already_signed before the key is looked at
    assert replay.status == 409 and json(replay)["reason"] == "already_signed"

    # a second signer who has not signed yet reaches the key lookup: the key is spent
    reuse = sign(a, d, %{"meaning" => "verified"}, a.admin2, key)
    assert reuse.status == 409 and json(reuse)["reason"] == "idempotency_key_reuse"

    assert count(a, "mes_signature") == 1 and audit_count(a, "mes_signature.signed") == 1

    assert sign(a, d, %{"meaning" => "approved"}, a.admin2).status == 201
    ckey = Ecto.UUID.generate()
    assert close(a, d, %{}, nil, ckey).status == 200
    assert close(a, d, %{}, nil, ckey).status == 409
    assert audit_count(a, "mes_deviation.closed") == 1
  end

  test "AC9a crafted keys in a sign body 422 field_not_allowed; a close body with any key 422",
       c do
    a = c.a
    {_o, d} = deviation!(a)

    for extra <- [
          %{"signer_id" => Ecto.UUID.generate()},
          %{"signed_at" => "2020-01-01T00:00:00Z"},
          %{"deviation_id" => Ecto.UUID.generate()},
          %{"status" => "closed"}
        ] do
      conn = sign(a, d, Map.merge(%{"meaning" => "prepared"}, extra))
      assert conn.status == 422 and json(conn)["reason"] == "field_not_allowed"
    end

    assert count(a, "mes_signature") == 0
    assert sign(a, d, %{"meaning" => "prepared"}).status == 201

    for extra <- [%{"status" => "open"}, %{"meaning" => "approved"}] do
      conn = close(a, d, extra)
      assert conn.status == 422 and json(conn)["reason"] == "field_not_allowed"
    end

    assert json(call(:get, "#{@base}/deviations/#{d["record_id"]}", a.admin))["status"] == "open"
  end

  test "AC9b cross-company 404 on close, nothing changes", c do
    %{a: a, b: b} = c
    {_o, d} = deviation!(a)
    assert sign(a, d, %{"meaning" => "prepared"}).status == 201
    conn = close(b, d, %{}, b.admin)
    uniform = call(:get, "#{@base}/deviations/#{Ecto.UUID.generate()}", b.admin).resp_body
    assert conn.status == 404 and conn.resp_body == uniform
    assert json(call(:get, "#{@base}/deviations/#{d["record_id"]}", a.admin))["status"] == "open"
  end

  test "AC9c STOREKEEPER, auditor, worker 403; TENANT_ADMIN allowed", c do
    a = c.a
    {_o, d} = deviation!(a)

    for user <- [a.keeper, a.auditor, a.worker] do
      assert sign(a, d, %{"meaning" => "prepared"}, user).status == 403
      assert close(a, d, %{}, user).status == 403
    end

    assert count(a, "mes_signature") == 0
    assert sign(a, d, %{"meaning" => "approved"}, a.admin2).status == 201
    assert close(a, d).status == 200
  end

  test "AC9d no credential 401, unknown host refused", c do
    a = c.a
    path = @base <> "/deviations/#{Ecto.UUID.generate()}/close"

    anon =
      conn(:post, path)
      |> put_req_header("x-tenant-slug", a.slug)
      |> put_req_header("idempotency-key", Ecto.UUID.generate())
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

    assert anon.status == 401

    unknown =
      conn(:post, path)
      |> put_req_header("authorization", "Bearer " <> a.admin.plaintext)
      |> put_req_header("x-tenant-slug", "no-such-company-5140")
      |> put_req_header("idempotency-key", Ecto.UUID.generate())
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

    assert unknown.status == 401
  end

  test "AC7 the batch report of the order shows the deviation with its signature", c do
    a = c.a
    {o, d} = deviation!(a)

    b =
      post!(
        a,
        "/work-orders/#{o["record_id"]}/batches",
        %{"lot_code" => "L1", "quantity" => "10"},
        201
      )

    assert sign(a, d, %{"meaning" => "prepared"}).status == 201
    assert sign(a, d, %{"meaning" => "approved"}, a.admin2).status == 201

    conn = call(:get, "#{@base}/batches/#{b["record_id"]}/report", a.admin)
    assert conn.status == 200, conn.resp_body
    assert [dev] = json(conn)["deviations"]
    assert dev["deviation_no"] == 1 and dev["status"] == "open"
    assert Enum.map(dev["signatures"], & &1["meaning"]) == ["prepared", "approved"]
    assert Enum.map(dev["signatures"], & &1["signer_id"]) == [a.admin.user_id, a.admin2.user_id]
  end
end
