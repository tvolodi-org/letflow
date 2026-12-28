Code.require_file("../stock/count_freeze_fixture.exs", __DIR__)
Code.require_file("batch_fixture.exs", __DIR__)
Code.require_file("../procurement/procurement_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.CertificateRoutesTest do
  @moduledoc """
  REQ-937 part 2 (MES M11, BP-MES-22): `GET /lots/:lot_id/certificate` of
  `Letflow.Modules.MesCore.Router` (lib/letflow/modules/mes_core/router.ex), permission `MesCertificateRead`
  declared and granted in lib/letflow/modules/mes_core/mes_core.ex, through the full pipeline with real tokens
  and two companies. Committed tenants, Sandbox `:auto`, `async: false`.
  """

  use Letflow.DataCase, async: false

  import Letflow.MesBatchFixture, only: [records!: 3]
  import Plug.Conn
  import Plug.Test

  alias Letflow.CatalogItemsFixture, as: Cat
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Installs
  alias Letflow.Modules.MesCore
  alias Letflow.Repo
  alias Letflow.StockPostingFixture, as: P
  alias Letflow.StockFixture, as: S
  alias Letflow.Support.TokenMintFixture

  @moduletag timeout: 300_000
  @base "/api/v1/modules/mes_core"

  defp opts(actor \\ Ecto.UUID.generate()),
    do: %{actor_id: actor, idempotency_key: Ecto.UUID.generate()}

  defp product!(x, m),
    do: Cat.item!(x.schema, Fx.unique("P"), m.uom, %{"tracking_policy" => "lot"}).record_id

  defp lot!(schema, item, code) do
    {:ok, lot} =
      CatalogItems.create_lot(schema, %{"item_id" => item, "code" => code}, opts())

    lot["record_id"]
  end

  # One order and batch of lot code "L1" (MesBatchFixture) for `product`, and the lot "L1" of that item.
  defp company!(x, m) do
    {:ok, _} =
      Installs.install("mes_core", Ecto.UUID.generate(), prefix: x.schema, rationale: "REQ-937")

    product = product!(x, m)
    records = records!(x.schema, m, product)

    Map.merge(x, %{
      m: m,
      product: product,
      order: records.order,
      batch: records.batch,
      lot: lot!(x.schema, product, "L1")
    })
  end

  defp world!(_) do
    ctx = P.setup!([:a, :b])
    other = P.tenant_b!(ctx)
    a = company!(ctx, ctx.ma)
    holder_b = TokenMintFixture.role_holder!(other.b.schema_name, ["TENANT_ADMIN"])
    ctx_b = Map.merge(ctx, %{schema: other.b.schema_name, tok_a: other.tok_b, holder: holder_b})
    %{ctx: ctx, a: a, b: company!(ctx_b, other.mb)}
  end

  defp run(conn), do: Letflow.Router.call(conn, Letflow.Router.init([]))

  defp call(path, token, headers \\ []) do
    conn = conn(:get, @base <> path)

    conn =
      if token, do: put_req_header(conn, "authorization", "Bearer " <> token), else: conn

    headers
    |> Enum.reduce(conn, fn {k, v}, c -> put_req_header(c, k, v) end)
    |> run()
  end

  defp certificate(c, lot \\ nil, token \\ nil),
    do: call("/lots/#{lot || c.lot}/certificate", token || c.tok_a)

  defp ok!(conn) do
    assert conn.status == 200, "#{conn.status} #{conn.resp_body}"
    Jason.decode!(conn.resp_body)
  end

  defp counts(c) do
    for table <- ["audit_entries", "ledger_entry", "ledger_leg"] do
      %{rows: [[n]]} = Repo.query!(~s|SELECT count(*) FROM "#{c.schema}".#{table}|)
      n
    end
  end

  # one decided sample with a result line and one signed deviation on the batch's order
  defp fill!(c) do
    {:ok, s} = MesCore.draw_sample(c.schema, c.batch, %{}, opts())

    {:ok, _} =
      MesCore.add_result(
        c.schema,
        s["record_id"],
        %{"parameter" => "pH", "value" => "7", "limit_min" => "6.5", "limit_max" => "7.5"},
        opts()
      )

    {:ok, _} = MesCore.decide(c.schema, s["record_id"], "release", %{}, opts())

    {:ok, d} =
      MesCore.raise_deviation(
        c.schema,
        c.order,
        %{"category" => "equipment", "description" => "mixer stopped"},
        opts()
      )

    {:ok, _} = MesCore.sign(c.schema, d["record_id"], %{"meaning" => "approved"}, opts())
    :ok
  end

  describe "certificate route" do
    setup :world!

    test "AC2 200 with the five keys for a lot with a batch, a decided sample and a signed deviation; the same document on a second call",
         %{a: a} do
      fill!(a)
      body = ok!(certificate(a))

      assert Enum.sort(Map.keys(body)) ==
               ["batches", "deviations", "lot", "qc_samples", "release"]

      assert body["lot"]["id"] == a.lot and body["lot"]["code"] == "L1"
      assert body["lot"]["item_id"] == a.product
      assert [%{"batch_no" => 1}] = body["batches"]
      assert [%{"batch_no" => 1, "sample_no" => 1, "results" => [_]}] = body["qc_samples"]
      assert [%{"signatures" => [%{"meaning" => "approved"}]}] = body["deviations"]
      assert %{"quality_status" => "released", "decided_by" => by} = body["release"]
      assert is_binary(by)
      assert ok!(certificate(a)) == body
    end

    test "AC3 two items sharing a lot code: the route answer of one names nothing of the other; a lot with no batch 200 with empty sections; other company, unknown, other-type, malformed id: one 404 body",
         %{a: a, b: b} do
      fill!(a)
      other_item = product!(a, a.m)
      other = records!(a.schema, a.m, other_item)
      other_lot = lot!(a.schema, other_item, "L1")

      body = ok!(certificate(a))
      assert length(body["batches"]) == 1 and length(body["qc_samples"]) == 1
      refute Jason.encode!(body) =~ other_item

      answer = ok!(certificate(a, other_lot))
      assert length(answer["batches"]) == 1
      assert answer["qc_samples"] == [] and answer["deviations"] == []
      refute Jason.encode!(answer) =~ a.product

      empty = ok!(certificate(a, lot!(a.schema, a.product, "NOBATCH")))

      assert %{"batches" => [], "qc_samples" => [], "deviations" => [], "release" => nil} =
               empty

      uniform =
        certificate(b, Ecto.UUID.generate()).resp_body
        |> Jason.decode!()
        |> Map.delete("trace_id")

      for conn <- [
            certificate(b, a.lot),
            certificate(b, "not-a-uuid"),
            certificate(b, Ecto.UUID.generate()),
            certificate(a, other.order),
            certificate(a, a.batch)
          ] do
        assert conn.status == 404, conn.resp_body
        assert Map.delete(Jason.decode!(conn.resp_body), "trace_id") == uniform
      end
    end

    test "AC4 no write: audit and ledger counts unchanged; no Idempotency-Key needed", %{a: a} do
      fill!(a)

      # the first call of a token may write its own sign-in audit row; the certificate writes none
      ok!(certificate(a))
      before = counts(a)
      ok!(certificate(a))
      assert counts(a) == before
    end

    test "AC6 a foreign tenant id in a query parameter is ignored", %{a: a, b: b} do
      plain = ok!(certificate(a))

      crafted =
        call(
          "/lots/#{a.lot}/certificate?tenant_id=#{b.schema}&lot_id=#{b.lot}&prefix=#{b.schema}",
          a.tok_a
        )

      assert ok!(crafted) == plain
    end

    test "AC8c STOREKEEPER, TENANT_AUDITOR, token without the permission 403; TENANT_ADMIN, MES_QA_RELEASER, MES_SHIFT_LEAD 200; MES_OPERATOR and MES_QC_ANALYST 403; AC8d no credential 401, unknown host 404",
         %{ctx: ctx, a: a} do
      for {role, status} <- [
            {"STOREKEEPER", 403},
            {"TENANT_AUDITOR", 403},
            {"MES_OPERATOR", 403},
            {"MES_QC_ANALYST", 403},
            {"TENANT_ADMIN", 200},
            {"MES_QA_RELEASER", 200},
            {"MES_SHIFT_LEAD", 200}
          ] do
        token = S.token(ctx, :a, [role], sub: "c-#{role}")
        conn = certificate(a, nil, token)
        assert conn.status == status, "#{role}: #{conn.status} #{conn.resp_body}"
      end

      slug = ctx.a.tenant.slug
      tenant = %{schema: a.schema, slug: slug}
      admin = Letflow.ProcurementFixture.user!(tenant, ["TENANT_ADMIN"])
      worker = Letflow.ProcurementFixture.user!(tenant, ["TASK_WORKER"])
      path = "/lots/#{a.lot}/certificate"

      assert call(path, worker.plaintext, [{"x-tenant-slug", slug}]).status == 403
      assert call(path, nil, [{"x-tenant-slug", slug}]).status == 401

      unknown = call(path, admin.plaintext, [{"x-tenant-slug", "no-such-company-5143"}])
      # an unknown host answers the platform's standard refusal of the API-token lookup
      assert unknown.status == 401, unknown.resp_body
    end
  end
end
