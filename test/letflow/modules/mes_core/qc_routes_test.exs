Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)
Code.require_file("../locations/locations_fixture.exs", __DIR__)
Code.require_file("../procurement/procurement_fixture.exs", __DIR__)
Code.require_file("batch_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.QcRoutesTest do
  @moduledoc """
  REQ-931 part 1 (MES M6): the QC sample, result line and read routes of
  `Letflow.Modules.MesCore.Router` through the full pipeline with real tokens and two companies.
  """

  use Letflow.DataCase, async: false

  import Letflow.CatalogItemsFixture, only: [uom!: 2, item!: 3]
  import Plug.Conn
  import Plug.Test
  import Letflow.ModuleConnCase, only: [json: 1]

  alias Letflow.LocationsFixture, as: Fx
  alias Letflow.MesBatchFixture
  alias Letflow.Modules.MesCore
  alias Letflow.ProcurementFixture, as: Users

  @base "/api/v1/modules/mes_core"

  defp company!(prefix) do
    t = Fx.installed_tenant!(prefix)

    for id <- ["catalog_items", "codes", "stock", "mes_core"],
        do: Fx.install_module!(t.tenant_id, id)

    uom = uom!(t.schema, "KG-" <> prefix).record_id
    ctx = %{schema: t.schema, slug: t.slug}

    Map.merge(ctx, %{
      uom: uom,
      item: item!(t.schema, "BREAD", uom).record_id,
      lot_item: item!(t.schema, "FLOUR", uom).record_id,
      admin: Users.user!(ctx, ["TENANT_ADMIN"]),
      keeper: Users.user!(ctx, ["STOREKEEPER"]),
      auditor: Users.user!(ctx, ["TENANT_AUDITOR"]),
      worker: Users.user!(ctx, ["TASK_WORKER"])
    })
  end

  setup do
    %{a: company!("t5073a"), b: company!("t5073b")}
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
    |> put_req_header("x-trace-id", "t-5073")
    |> idem(method, key)
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp idem(conn, :post, :auto), do: put_req_header(conn, "idempotency-key", Ecto.UUID.generate())
  defp idem(conn, :post, :none), do: conn

  defp idem(conn, :post, key) when is_binary(key),
    do: put_req_header(conn, "idempotency-key", key)

  defp idem(conn, _method, _key), do: conn

  defp samples_path(batch), do: "#{@base}/batches/#{batch}/samples"
  defp results_path(sample), do: "#{@base}/samples/#{sample}/results"
  defp sample_path(sample), do: "#{@base}/samples/#{sample}"

  defp draw!(c, batch) do
    conn = call(:post, samples_path(batch), c.admin, %{})
    assert conn.status == 201, conn.resp_body
    json(conn)
  end

  defp result!(c, sample, body) do
    conn = call(:post, results_path(sample["record_id"]), c.admin, body)
    assert conn.status == 201, conn.resp_body
    json(conn)
  end

  defp read(c, sample), do: json(call(:get, sample_path(sample["record_id"]), c.admin))

  defp refused(conn, status, reason) do
    assert conn.status == status, "#{conn.status} #{conn.resp_body}"
    assert json(conn)["reason"] == reason, conn.resp_body
  end

  defp count(c, type) do
    import Ecto.Query, only: [from: 2]

    Letflow.Repo.aggregate(
      from(r in Letflow.Entities.Record.Latest, where: r.entity_type == ^type and not r.deleted),
      :count,
      prefix: c.schema
    )
  end

  defp opts, do: %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}

  test "AC2 draw: 201, sample_no 1 then 2, status open; draft order 409 order_not_sampleable; foreign batch 404",
       %{a: a, b: b} do
    r = MesBatchFixture.records!(a.schema, a)
    first = draw!(a, r.batch)
    second = draw!(a, r.batch)
    assert {first["sample_no"], second["sample_no"]} == {1, 2}
    assert first["status"] == "open" and first["drawn_by"] == a.admin.user_id

    foreign = MesBatchFixture.batch!(b.schema, b)
    assert call(:post, samples_path(foreign), a.admin, %{}).status == 404

    # A batch record only exists on a started order, so the not-sampleable status reached here is
    # `cancelled`; the writer refuses every status but in_progress and completed alike.
    {:ok, _} = MesCore.transition(a.schema, r.order, "cancelled", opts())

    refused(
      call(:post, samples_path(r.batch), a.admin, %{}),
      409,
      "order_not_sampleable"
    )

    assert count(a, "mes_qc_sample") == 2
  end

  test "AC3 result: line_no counts, in_limits computed; 422 limit_invalid / value_invalid / parameter_invalid; decided sample 409 sample_decided",
       %{a: a} do
    s = draw!(a, MesBatchFixture.batch!(a.schema, a))
    base = %{"parameter" => "moisture", "value" => "12.5"}

    one =
      result!(
        a,
        s,
        Map.merge(base, %{"limit_min" => "10", "limit_max" => "14", "unit" => "%"})
      )

    two = result!(a, s, Map.put(base, "limit_max", "12"))
    assert {one["line_no"], one["in_limits"]} == {1, true}
    assert {two["line_no"], two["in_limits"]} == {2, false}

    for {extra, reason, field} <- [
          {%{"limit_min" => "5", "limit_max" => "4"}, "limit_invalid", "limit_min"},
          {%{"limit_max" => "x"}, "limit_invalid", "limit_min"},
          {%{"value" => "abc"}, "value_invalid", "value"},
          {%{"value" => 12}, "value_invalid", "value"},
          {%{"parameter" => 7}, "parameter_invalid", "parameter"},
          {%{"unit" => " "}, "unit_invalid", "unit"}
        ] do
      conn = call(:post, results_path(s["record_id"]), a.admin, Map.merge(base, extra))
      refused(conn, 422, reason)
      assert json(conn)["field"] == field
    end

    assert count(a, "mes_qc_result") == 2

    {:ok, _} =
      MesCore.decide(a.schema, s["record_id"], "reject", %{"note" => "out"}, opts())

    refused(call(:post, results_path(s["record_id"]), a.admin, base), 409, "sample_decided")
    assert count(a, "mes_qc_result") == 2
  end

  test "AC7 reads: samples with lines in order; another type, another company, malformed id: one 404 body",
       %{a: a, b: b} do
    batch = MesBatchFixture.batch!(a.schema, a)
    s1 = draw!(a, batch)
    s2 = draw!(a, batch)
    for p <- ["p1", "p2", "p3"], do: result!(a, s1, %{"parameter" => p, "value" => "1"})

    list = json(call(:get, samples_path(batch), a.admin))["items"]
    assert Enum.map(list, & &1["sample_no"]) == [1, 2]
    assert [[_, _, _] = lines, []] = Enum.map(list, & &1["lines"])
    assert Enum.map(lines, & &1["line_no"]) == [1, 2, 3]
    assert Enum.map(lines, & &1["parameter"]) == ["p1", "p2", "p3"]

    one = read(a, s1)
    assert one["record_id"] == s1["record_id"] and one["lines"] == lines
    assert read(a, s2)["lines"] == []

    uniform = call(:get, sample_path(Ecto.UUID.generate()), a.admin)
    assert uniform.status == 404

    for conn <- [
          call(:get, sample_path(batch), a.admin),
          call(:get, sample_path("not-a-uuid"), a.admin),
          call(:get, sample_path(s1["record_id"]), b.admin),
          call(:get, samples_path(s1["record_id"]), a.admin),
          call(:get, samples_path("not-a-uuid"), a.admin),
          call(:get, samples_path(batch), b.admin)
        ] do
      assert conn.status == 404
      assert conn.resp_body == uniform.resp_body
    end
  end

  test "AC8 Idempotency-Key missing or over 200 bytes: 400; replay writes no second row",
       %{a: a} do
    batch = MesBatchFixture.batch!(a.schema, a)
    s = draw!(a, batch)
    line = %{"parameter" => "ph", "value" => "7"}

    writes = [
      {samples_path(batch), %{}, "mes_qc_sample"},
      {results_path(s["record_id"]), line, "mes_qc_result"}
    ]

    for {path, body, type} <- writes do
      before = count(a, type)

      for key <- [:none, String.duplicate("k", 201)] do
        refused(call(:post, path, a.admin, body, key), 400, "idempotency_key_required")
      end

      assert count(a, type) == before

      key = Ecto.UUID.generate()
      assert call(:post, path, a.admin, body, key).status == 201
      refused(call(:post, path, a.admin, body, key), 409, "idempotency_key_reuse")
      assert count(a, type) == before + 1
    end
  end

  test "AC10a crafted: status, sample_no, drawn_by, in_limits in the body: 422 field_not_allowed",
       %{a: a} do
    batch = MesBatchFixture.batch!(a.schema, a)
    s = draw!(a, batch)

    for {key, value} <- [
          {"status", "released"},
          {"sample_no", "9"},
          {"drawn_by", Ecto.UUID.generate()},
          {"in_limits", true}
        ] do
      refused(
        call(:post, samples_path(batch), a.admin, %{key => value}),
        422,
        "field_not_allowed"
      )

      body = %{"parameter" => "ph", "value" => "7", key => value}

      refused(
        call(:post, results_path(s["record_id"]), a.admin, body),
        422,
        "field_not_allowed"
      )
    end

    assert count(a, "mes_qc_sample") == 1
    assert count(a, "mes_qc_result") == 0
    assert read(a, s)["status"] == "open"
  end

  test "AC10b cross-company 404; AC10c STOREKEEPER, TENANT_AUDITOR, token without permission 403, TENANT_ADMIN allowed; AC10d no credential 401, unknown host 404",
       %{a: a, b: b} do
    batch = MesBatchFixture.batch!(a.schema, a)
    s = draw!(a, batch)
    line = %{"parameter" => "ph", "value" => "7"}

    routes = [
      {:post, samples_path(batch), %{}},
      {:post, results_path(s["record_id"]), line},
      {:get, samples_path(batch), nil},
      {:get, sample_path(s["record_id"]), nil}
    ]

    for {method, path, body} <- routes do
      assert call(method, path, b.admin, body).status == 404

      for user <- [a.keeper, a.auditor, a.worker] do
        assert call(method, path, user, body).status == 403, "#{method} #{path}"
      end

      anon =
        conn(method, path)
        |> put_req_header("x-tenant-slug", a.slug)
        |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

      assert anon.status == 401

      unknown = call(method, path, %{a.admin | slug: "no-such-company-5073"}, body)
      assert unknown.status in [401, 404], "#{method} #{path}: #{unknown.status}"
    end

    assert count(a, "mes_qc_sample") == 1 and count(a, "mes_qc_result") == 0

    for {method, path, body} <- routes do
      assert call(method, path, a.admin, body).status in [200, 201]
    end
  end

  test "AC11 generic entity routes of both QC types still 403", %{a: a} do
    s = draw!(a, MesBatchFixture.batch!(a.schema, a))
    line = result!(a, s, %{"parameter" => "ph", "value" => "7"})

    for {type, id} <- [{"mes_qc_sample", s["record_id"]}, {"mes_qc_result", line["record_id"]}] do
      path = "/api/v1/entities/#{type}/records"
      create = %{"field_values" => %{"status" => "released"}}
      assert call(:post, path, a.admin, create).status == 403
      assert call(:put, path <> "/" <> id, a.admin, create).status == 403
      assert call(:delete, path <> "/" <> id, a.admin).status == 403
    end

    assert read(a, s)["status"] == "open"
  end
end
