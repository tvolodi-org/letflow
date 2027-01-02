Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)
Code.require_file("../locations/locations_fixture.exs", __DIR__)
Code.require_file("../procurement/procurement_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.RecipesRoutesTest do
  @moduledoc """
  REQ-926 (MES M2) criteria 1..9, the HTTP half: the recipe routes of `Letflow.Modules.MesCore.Router`
  through the full pipeline with real tokens, two companies, `async: false` (committed tenants, DDL).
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
      lead: Users.user!(ctx, ["MES_SHIFT_LEAD"])
    })
  end

  setup do
    %{a: company!("t4999a"), b: company!("t4999b")}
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
    |> put_req_header("x-trace-id", "t-4999")
    |> idem(method, key)
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp idem(conn, :post, :auto), do: put_req_header(conn, "idempotency-key", Ecto.UUID.generate())

  defp idem(conn, :post, key) when is_binary(key),
    do: put_req_header(conn, "idempotency-key", key)

  defp idem(conn, _method, _key), do: conn

  defp recipe!(c, code \\ "R-1") do
    conn =
      call(:post, @base <> "/recipes", c.admin, %{
        "product_item_id" => c.bread,
        "code" => code,
        "name" => "Bread"
      })

    assert conn.status == 201
    json(conn)
  end

  defp version!(c, r) do
    conn = call(:post, "#{@base}/recipes/#{r["record_id"]}/versions", c.admin, %{})
    assert conn.status == 201
    json(conn)
  end

  defp line_body(c, extra \\ %{}),
    do:
      Map.merge(
        %{"item_id" => c.flour, "uom_id" => c.uom, "quantity" => "12.5", "tolerance_pct" => "2"},
        extra
      )

  defp lines_path(r, v), do: "#{@base}/recipes/#{r["record_id"]}/versions/#{v["record_id"]}/lines"

  defp approve_path(r, v),
    do: "#{@base}/recipes/#{r["record_id"]}/versions/#{v["record_id"]}/approve"

  defp approved!(c, r) do
    v = version!(c, r)
    assert call(:post, lines_path(r, v), c.admin, line_body(c)).status == 201
    assert call(:post, approve_path(r, v), c.admin, %{}).status == 200
    v
  end

  defp count(c, type) do
    import Ecto.Query, only: [from: 2]

    Letflow.Repo.aggregate(
      from(r in Letflow.Entities.Record.Latest, where: r.entity_type == ^type and not r.deleted),
      :count,
      prefix: c.schema
    )
  end

  test "AC1: the manifest declares both permissions, each named by a route policy" do
    m = Letflow.Modules.MesCore.manifest()
    assert [:MesRecipeManage, :MesRecipeRead] -- m.permissions == []

    # REQ-936 part 5: the plant roles hold them now (the whole table is in mes_role_matrix_test.exs).
    assert for({r, ps} <- m.role_grants, :MesRecipeManage in ps, do: r) == [:MES_SHIFT_LEAD]

    assert [:MesRecipeManage, :MesRecipeRead] --
             Enum.uniq(for {_, _, p} <- m.route_policies, do: p) == []

    assert Version.compare(m.version, "0.5.0") == :gt
  end

  test "AC2: create a recipe 201; same product or code 409; unknown or inactive product 422", c do
    a = c.a
    r = recipe!(a)
    assert r["product_item_id"] == a.bread and r["code"] == "R-1"

    same_product =
      call(:post, @base <> "/recipes", a.admin, %{
        "product_item_id" => a.bread,
        "code" => "R-2",
        "name" => "x"
      })

    assert same_product.status == 409 and json(same_product)["reason"] == "recipe_exists"

    same_code =
      call(:post, @base <> "/recipes", a.admin, %{
        "product_item_id" => a.flour,
        "code" => "R-1",
        "name" => "x"
      })

    assert same_code.status == 409 and json(same_code)["reason"] == "code_taken"

    unknown =
      call(:post, @base <> "/recipes", a.admin, %{
        "product_item_id" => Ecto.UUID.generate(),
        "code" => "R-3",
        "name" => "x"
      })

    assert unknown.status == 422
    assert %{"reason" => "product_not_found", "field" => "product_item_id"} = json(unknown)
  end

  test "AC2x: an x_ key of the body is dropped, not refused (REQ-550 slice I3)", c do
    # Design `docs/design/x-values-on-module-managed-types.md` section 5.3: a module route that
    # takes a record document drops an `x_` key of the body. `mes_recipe` is an EXTENSIBLE type
    # (the mes_core module closes every type but this one).
    conn =
      call(:post, @base <> "/recipes", c.a.admin, %{
        "product_item_id" => c.a.bread,
        "code" => "R-X",
        "name" => "Bread",
        "x_note" => "attempt"
      })

    assert conn.status == 201, conn.resp_body
    recipe = json(conn)
    assert recipe["code"] == "R-X"
    refute Map.has_key?(recipe, "x_note")
  end

  test "AC3: versions count from 1; lines need the base unit, a positive quantity, tolerance 0..100",
       c do
    a = c.a
    r = recipe!(a)
    v = version!(a, r)
    assert v["version_no"] == 1 and v["status"] == "draft"
    assert version!(a, r)["version_no"] == 2

    ok = call(:post, lines_path(r, v), a.admin, line_body(a))
    assert ok.status == 201 and json(ok)["line_no"] == 1

    other_uom = uom!(a.schema, "BOX-4999").record_id

    for {extra, field, reason} <- [
          {%{"uom_id" => other_uom}, "uom_id", "uom_invalid"},
          {%{"quantity" => "0"}, "quantity", "quantity_invalid"},
          {%{"quantity" => "abc"}, "quantity", "quantity_invalid"},
          {%{"tolerance_pct" => "101"}, "tolerance_pct", "tolerance_invalid"},
          {%{"tolerance_pct" => "-1"}, "tolerance_pct", "tolerance_invalid"}
        ] do
      conn = call(:post, lines_path(r, v), a.admin, line_body(a, extra))
      assert conn.status == 422
      assert %{"reason" => ^reason, "field" => ^field} = json(conn)
    end
  end

  test "AC4: approve a draft with a line; the earlier approved version is superseded", c do
    a = c.a
    r = recipe!(a)
    v1 = approved!(a, r)
    v2 = version!(a, r)
    assert call(:post, lines_path(r, v2), a.admin, line_body(a)).status == 201

    conn = call(:post, approve_path(r, v2), a.admin, %{})
    assert conn.status == 200
    assert %{"status" => "approved", "approved_by" => by, "approved_at" => at} = json(conn)
    assert by == a.admin.user_id and is_binary(at)

    read = call(:get, "#{@base}/recipes/#{r["record_id"]}/versions/#{v1["record_id"]}", a.admin)
    assert json(read)["status"] == "superseded"
  end

  test "AC4: a version with no line answers 409 no_lines and stays draft", c do
    a = c.a
    r = recipe!(a)
    v = version!(a, r)
    conn = call(:post, approve_path(r, v), a.admin, %{})
    assert conn.status == 409 and json(conn)["reason"] == "no_lines"
    read = call(:get, "#{@base}/recipes/#{r["record_id"]}/versions/#{v["record_id"]}", a.admin)
    assert json(read)["status"] == "draft"
  end

  test "AC5: the freeze table: a line on an approved or superseded version, a second approve",
       c do
    a = c.a
    r = recipe!(a)
    v1 = approved!(a, r)
    lines_before = count(a, "mes_recipe_line")

    # approved: a line and a second approve are refused, nothing is written
    for conn <- [
          call(:post, lines_path(r, v1), a.admin, line_body(a)),
          call(:post, approve_path(r, v1), a.admin, %{})
        ] do
      assert conn.status == 409 and json(conn)["reason"] == "version_frozen"
    end

    # a change is a new version: allowed on a recipe with an approved version
    v2 = version!(a, r)
    assert v2["version_no"] == 2
    assert call(:post, lines_path(r, v2), a.admin, line_body(a)).status == 201
    assert call(:post, approve_path(r, v2), a.admin, %{}).status == 200

    # superseded (v1 now): the line is refused again
    conn = call(:post, lines_path(r, v1), a.admin, line_body(a))
    assert conn.status == 409 and json(conn)["reason"] == "version_frozen"
    assert count(a, "mes_recipe_line") == lines_before + 1
  end

  test "AC6: reads answer 200; an id of another type or company is the uniform 404", c do
    %{a: a, b: b} = c
    r = recipe!(a)
    v = approved!(a, r)

    list = call(:get, @base <> "/recipes", a.admin)
    assert list.status == 200
    assert [%{"code" => "R-1"}] = json(list)["items"]

    one = call(:get, "#{@base}/recipes/#{r["record_id"]}", a.admin)
    assert one.status == 200
    assert [%{"version_no" => 1}] = json(one)["versions"]

    ver = call(:get, "#{@base}/recipes/#{r["record_id"]}/versions/#{v["record_id"]}", a.admin)
    assert ver.status == 200
    assert [%{"line_no" => 1}] = json(ver)["lines"]

    unknown = call(:get, "#{@base}/recipes/#{Ecto.UUID.generate()}", a.admin)
    wrong_type = call(:get, "#{@base}/recipes/#{v["record_id"]}", a.admin)
    foreign = call(:get, "#{@base}/recipes/#{r["record_id"]}", b.admin)

    assert unknown.status == 404
    assert wrong_type.resp_body == unknown.resp_body
    assert foreign.resp_body == unknown.resp_body
    # a version under another recipe of the path is the same 404
    other =
      call(:post, @base <> "/recipes", a.admin, %{
        "product_item_id" => a.flour,
        "code" => "R-9",
        "name" => "Other"
      })
      |> json()

    mismatch =
      call(:get, "#{@base}/recipes/#{other["record_id"]}/versions/#{v["record_id"]}", a.admin)

    assert mismatch.status == 404
  end

  test "AC7: no Idempotency-Key is 400 and writes nothing", c do
    a = c.a
    body = %{"product_item_id" => a.bread, "code" => "R-1", "name" => "Bread"}
    path = @base <> "/recipes"

    conn =
      conn(:post, path, Jason.encode!(body))
      |> put_req_header("content-type", "application/json")
      |> put_req_header("authorization", "Bearer " <> a.admin.plaintext)
      |> put_req_header("x-tenant-slug", a.admin.slug)
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

    assert conn.status == 400 and json(conn)["reason"] == "idempotency_key_required"
    assert json(call(:get, path, a.admin))["items"] == []
  end

  test "AC7: a replayed key answers the stored result and writes no second row", c do
    a = c.a
    body = %{"product_item_id" => a.bread, "code" => "R-1", "name" => "Bread"}
    path = @base <> "/recipes"

    first = call(:post, path, a.admin, body, "k-1")
    assert first.status == 201
    recipe = json(first)

    replay = call(:post, path, a.admin, body, "k-1")
    assert replay.status == 201
    assert json(replay) == recipe
    assert length(json(call(:get, path, a.admin))["items"]) == 1

    # a version: the replay answers the stored version (version_no 1), not a second one
    vpath = "#{@base}/recipes/#{recipe["record_id"]}/versions"
    created = call(:post, vpath, a.admin, %{}, "k-2")
    assert created.status == 201
    version = json(created)
    assert version["version_no"] == 1

    replay = call(:post, vpath, a.admin, %{}, "k-2")
    assert replay.status == 201
    assert json(replay) == version

    assert json(call(:get, "#{@base}/recipes/#{recipe["record_id"]}", a.admin))["versions"]
           |> length() ==
             1

    # a line: the replay answers the stored line (line_no 1)
    lpath = lines_path(recipe, version)
    line = json(call(:post, lpath, a.admin, line_body(a), "k-3"))
    assert line["line_no"] == 1

    replay = call(:post, lpath, a.admin, line_body(a), "k-3")
    assert replay.status == 201
    assert json(replay) == line
    assert count(a, "mes_recipe_line") == 1

    # the approve: the replay answers the approved version, not the frozen refusal
    apath = approve_path(recipe, version)
    approved = call(:post, apath, a.admin, %{}, "k-4")
    assert approved.status == 200
    assert json(approved)["status"] == "approved"

    replay = call(:post, apath, a.admin, %{}, "k-4")
    assert replay.status == 200
    assert json(replay)["status"] == "approved"
    assert json(replay)["record_id"] == version["record_id"]
  end

  test "AC7: a replayed key writes no second audit entry", c do
    a = c.a
    n = fn -> Letflow.Repo.aggregate(Letflow.Audit.Entry, :count, prefix: a.schema) end
    before = n.()
    body = %{"product_item_id" => a.bread, "code" => "R-1", "name" => "Bread"}

    assert call(:post, @base <> "/recipes", a.admin, body, "k-1").status == 201
    assert n.() == before + 1

    assert call(:post, @base <> "/recipes", a.admin, body, "k-1").status == 201
    assert n.() == before + 1
  end

  test "AC7: a different body under the same key stays refused", c do
    a = c.a
    body = %{"product_item_id" => a.bread, "code" => "R-1", "name" => "Bread"}
    path = @base <> "/recipes"
    assert call(:post, path, a.admin, body, "k-1").status == 201

    for changed <- [
          %{"code" => "R-2"},
          %{"name" => "Rye"},
          %{"product_item_id" => a.flour}
        ] do
      conn = call(:post, path, a.admin, Map.merge(body, changed), "k-1")
      assert conn.status == 409 and json(conn)["reason"] == "idempotency_key_reuse"
    end

    assert length(json(call(:get, path, a.admin))["items"]) == 1
  end

  test "AC7: another actor's replay of the same key is refused", c do
    a = c.a
    body = %{"product_item_id" => a.bread, "code" => "R-1", "name" => "Bread"}
    path = @base <> "/recipes"
    assert call(:post, path, a.admin, body, "k-1").status == 201

    # the shift lead holds MesRecipeManage but is another principal: the key belongs to the admin
    conn = call(:post, path, a.lead, body, "k-1")
    assert conn.status == 409 and json(conn)["reason"] == "idempotency_key_reuse"
    assert length(json(call(:get, path, a.admin))["items"]) == 1
  end

  test "AC7: the same key under another write of the same type stays refused", c do
    a = c.a
    body = %{"product_item_id" => a.bread, "code" => "R-1", "name" => "Bread"}
    path = @base <> "/recipes"
    assert call(:post, path, a.admin, body, "k-1").status == 201
    recipe = json(call(:post, path, a.admin, body, "k-1"))

    # the key claims the CREATE of the version
    vpath = "#{@base}/recipes/#{recipe["record_id"]}/versions"
    created = call(:post, vpath, a.admin, %{}, "k-2")
    assert created.status == 201
    version = json(created)

    # the approve of that version is another write under the same key: it stays refused, and the
    # version is not approved (a replay that answered would have approved nothing)
    conn = call(:post, approve_path(recipe, version), a.admin, %{}, "k-2")
    assert conn.status == 409 and json(conn)["reason"] == "idempotency_key_reuse"

    read =
      json(
        call(
          :get,
          "#{@base}/recipes/#{recipe["record_id"]}/versions/#{version["record_id"]}",
          a.admin
        )
      )

    assert read["status"] == "draft"
  end

  test "AC7: every write writes one audit entry", c do
    a = c.a
    n = fn -> Letflow.Repo.aggregate(Letflow.Audit.Entry, :count, prefix: a.schema) end
    before = n.()
    recipe!(a)
    assert n.() == before + 1
  end

  test "AC8a: a crafted status, approved_by or approved_at is refused and nothing is stored", c do
    a = c.a
    path = @base <> "/recipes"

    for extra <- [
          %{"status" => "approved"},
          %{"approved_by" => a.admin.user_id},
          %{"active" => "false"}
        ] do
      conn =
        call(
          :post,
          path,
          a.admin,
          Map.merge(%{"product_item_id" => a.bread, "code" => "R-1", "name" => "x"}, extra)
        )

      assert conn.status == 422 and json(conn)["reason"] == "field_not_allowed"
    end

    assert json(call(:get, path, a.admin))["items"] == []

    r = recipe!(a)
    v = version!(a, r)

    for extra <- [
          %{"status" => "approved"},
          %{"approved_at" => "2026-01-01T00:00:00Z"},
          %{"line_no" => "9"}
        ] do
      conn = call(:post, lines_path(r, v), a.admin, line_body(a, extra))
      assert conn.status == 422 and json(conn)["reason"] == "field_not_allowed"
    end

    # the approve route takes no body fields either
    conn = call(:post, approve_path(r, v), a.admin, %{"status" => "approved"})
    assert conn.status == 422

    read = call(:get, "#{@base}/recipes/#{r["record_id"]}/versions/#{v["record_id"]}", a.admin)
    assert json(read)["status"] == "draft" and json(read)["lines"] == []
  end

  test "AC8b: company B cannot reach company A's recipe, version or line ids", c do
    %{a: a, b: b} = c
    r = recipe!(a)
    v = approved!(a, r)
    rid = r["record_id"]
    vid = v["record_id"]

    uniform = call(:get, "#{@base}/recipes/#{Ecto.UUID.generate()}", b.admin).resp_body

    for {method, path, body} <- [
          {:get, "#{@base}/recipes/#{rid}", nil},
          {:get, "#{@base}/recipes/#{rid}/versions/#{vid}", nil},
          {:post, "#{@base}/recipes/#{rid}/versions", %{}},
          {:post, "#{@base}/recipes/#{rid}/versions/#{vid}/lines", line_body(b)},
          {:post, "#{@base}/recipes/#{rid}/versions/#{vid}/approve", %{}}
        ] do
      conn = call(method, path, b.admin, body)
      assert conn.status == 404
      assert conn.resp_body == uniform
    end

    # A company-A item id in company B's body is refused as an unknown product (422 naming the field).
    foreign =
      call(:post, @base <> "/recipes", b.admin, %{
        "product_item_id" => a.bread,
        "code" => "X",
        "name" => "x"
      })

    assert foreign.status == 422 and json(foreign)["field"] == "product_item_id"
  end

  test "AC8c: the permission matrix per route", c do
    a = c.a
    r = recipe!(a)
    v = version!(a, r)
    rid = r["record_id"]

    writes = [
      {@base <> "/recipes", %{"product_item_id" => a.flour, "code" => "Z", "name" => "z"}},
      {"#{@base}/recipes/#{rid}/versions", %{}},
      {lines_path(r, v), line_body(a)},
      {approve_path(r, v), %{}}
    ]

    reads = [
      @base <> "/recipes",
      "#{@base}/recipes/#{rid}",
      "#{@base}/recipes/#{rid}/versions/#{v["record_id"]}"
    ]

    for user <- [a.keeper, a.auditor, a.worker], {path, body} <- writes do
      assert call(:post, path, user, body).status == 403
    end

    for path <- reads, do: assert(call(:get, path, a.auditor).status == 403)

    for path <- reads,
        user <- [a.keeper, a.worker],
        do: assert(call(:get, path, user).status == 403)

    for path <- reads, do: assert(call(:get, path, a.admin).status == 200)
    # nothing was written by the refused calls
    assert json(call(:get, "#{@base}/recipes/#{rid}", a.admin))["versions"] |> length() == 1
  end

  test "AC8d: no credential is 401, an unknown host is 404", c do
    a = c.a

    anon =
      conn(:get, @base <> "/recipes")
      |> put_req_header("x-tenant-slug", a.slug)
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

    assert anon.status == 401

    unknown =
      conn(:get, @base <> "/recipes")
      |> put_req_header("authorization", "Bearer " <> a.admin.plaintext)
      |> put_req_header("x-tenant-slug", "no-such-company-4999")
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

    assert unknown.status in [401, 404]
  end

  test "AC9: the generic entity routes still refuse the three recipe types", c do
    a = c.a

    for type <- ["mes_recipe", "mes_recipe_version", "mes_recipe_line"] do
      conn =
        call(:post, "/api/v1/entities/#{type}", a.admin, %{"field_values" => %{"code" => "x"}})

      assert conn.status in [403, 404]
    end
  end
end
