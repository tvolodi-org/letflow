Code.require_file("../stock/count_freeze_fixture.exs", __DIR__)
Code.require_file("batch_fixture.exs", __DIR__)
Code.require_file("../procurement/procurement_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.BatchReportRoutesTest do
  @moduledoc """
  REQ-933 (MES M8 part 1): `GET /batches/:batch_id/report` (`Letflow.Modules.MesCore.Router`, permission
  `MesBatchReportRead`) through the full pipeline with real tokens and two companies. AC2..AC6, AC8, AC9.
  Committed tenants, Sandbox `:auto`, `async: false`.
  """

  use Letflow.DataCase, async: false

  import Letflow.MesBatchFixture, only: [records!: 3]
  import Plug.Conn
  import Plug.Test

  alias Letflow.CatalogItemsFixture, as: Cat
  alias Letflow.EntityWritesFixture, as: Fx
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

  defp company!(x, m) do
    {:ok, _} =
      Installs.install("mes_core", Ecto.UUID.generate(), prefix: x.schema, rationale: "REQ-933")

    product = Cat.item!(x.schema, Fx.unique("P"), m.uom, %{"tracking_policy" => "lot"}).record_id
    records = records!(x.schema, m, product)
    Map.merge(x, %{m: m, order: records.order, batch: records.batch})
  end

  defp world!(_) do
    ctx = P.setup!([:a, :b])
    other = P.tenant_b!(ctx)
    a = company!(ctx, ctx.ma)
    holder_b = TokenMintFixture.role_holder!(other.b.schema_name, ["TENANT_ADMIN"])
    ctx_b = Map.merge(ctx, %{schema: other.b.schema_name, tok_a: other.tok_b, holder: holder_b})
    %{ctx: ctx, a: a, b: company!(ctx_b, other.mb)}
  end

  defp call(path, token, extra \\ []) do
    conn =
      conn(:get, @base <> path)
      |> then(fn c ->
        if token, do: put_req_header(c, "authorization", "Bearer " <> token), else: c
      end)

    conn = Enum.reduce(extra, conn, fn {k, v}, c -> put_req_header(c, k, v) end)
    Letflow.Router.call(conn, Letflow.Router.init([]))
  end

  defp report(c, id \\ nil, token \\ nil),
    do: call("/batches/#{id || c.batch}/report", token || c.tok_a)

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

  defp ok!(conn) do
    assert conn.status == 200, "#{conn.status} #{conn.resp_body}"
    body_of(conn)
  end

  defp counts(c) do
    %{rows: [[audit]]} = Repo.query!(~s|SELECT count(*) FROM "#{c.schema}".audit_entries|)
    %{rows: [[entries]]} = Repo.query!(~s|SELECT count(*) FROM "#{c.schema}".ledger_entry|)
    %{rows: [[legs]]} = Repo.query!(~s|SELECT count(*) FROM "#{c.schema}".ledger_leg|)
    {audit, entries, legs}
  end

  # two samples (the second drawn later, with two result lines on the first), two deviations, two signatures
  defp fill!(c) do
    {:ok, s1} = MesCore.draw_sample(c.schema, c.batch, %{}, opts())

    {:ok, _} =
      MesCore.add_result(
        c.schema,
        s1["record_id"],
        %{"parameter" => "pH", "value" => "7", "limit_min" => "6.5", "limit_max" => "7.5"},
        opts()
      )

    {:ok, _} =
      MesCore.add_result(
        c.schema,
        s1["record_id"],
        %{"parameter" => "moisture", "value" => "9"},
        opts()
      )

    {:ok, _} = MesCore.draw_sample(c.schema, c.batch, %{}, opts())

    {:ok, d1} =
      MesCore.raise_deviation(
        c.schema,
        c.order,
        %{"category" => "equipment", "description" => "mixer stopped"},
        opts()
      )

    {:ok, _} =
      MesCore.raise_deviation(
        c.schema,
        c.order,
        %{"category" => "process", "description" => "late start"},
        opts()
      )

    {:ok, _} = MesCore.sign(c.schema, d1["record_id"], %{"meaning" => "Reviewed"}, opts())
    {:ok, _} = MesCore.sign(c.schema, d1["record_id"], %{"meaning" => "Approved"}, opts())
    :ok
  end

  describe "report" do
    setup :world!

    test "AC2 report shape: keys batch, work_order, recipe_version, qc_samples, deviations with the listed fields; lists in the stated order",
         %{a: a} do
      fill!(a)
      body = ok!(report(a))

      assert Enum.sort(Map.keys(body)) ==
               ["batch", "deviations", "qc_samples", "recipe_version", "work_order"]

      assert Enum.sort(Map.keys(body["batch"])) ==
               ["batch_no", "lot_code", "quantity", "recorded_at", "recorded_by"]

      assert Enum.sort(Map.keys(body["work_order"])) ==
               ["number", "product_item_id", "quantity", "status", "uom_id"]

      assert Enum.sort(Map.keys(body["recipe_version"])) ==
               ["approved_at", "approved_by", "status", "version_no"]

      assert body["batch"]["lot_code"] == "L1" and body["recipe_version"]["version_no"] == 1

      assert Enum.map(body["qc_samples"], & &1["sample_no"]) == [1, 2]
      [first, second] = body["qc_samples"]

      assert Enum.sort(Map.keys(first)) ==
               ["decided_at", "decided_by", "decision_note", "results", "sample_no", "status"]

      assert Enum.map(first["results"], & &1["line_no"]) == [1, 2]
      assert Enum.map(first["results"], & &1["parameter"]) == ["pH", "moisture"]
      assert hd(first["results"])["in_limits"] == true
      assert second["results"] == []

      assert Enum.map(body["deviations"], & &1["deviation_no"]) == [1, 2]
      [dev1, dev2] = body["deviations"]

      assert Enum.sort(Map.keys(dev1)) ==
               ["category", "description", "deviation_no", "signatures", "status"]

      assert Enum.map(dev1["signatures"], & &1["meaning"]) == ["Reviewed", "Approved"]
      assert Enum.sort(Map.keys(hd(dev1["signatures"]))) == ["meaning", "signed_at", "signer_id"]
      assert dev2["signatures"] == []
    end

    test "AC3 a batch with no sample and no deviation: both sections empty lists, 200", %{a: a} do
      body = ok!(report(a))
      assert body["qc_samples"] == [] and body["deviations"] == []
    end

    test "AC4 no write: audit and ledger counts unchanged, same document on a second call, no Idempotency-Key needed",
         %{a: a} do
      fill!(a)

      # the first call of a token may write its own sign-in audit row; the report itself writes none
      ok!(report(a))
      before = counts(a)
      first = ok!(report(a))
      second = ok!(report(a))
      assert first == second
      assert counts(a) == before
    end

    test "AC5 unknown, malformed, another company's batch: one 404 with the same body; nothing of company A named",
         %{a: a, b: b} do
      uniform = Map.delete(body_of(report(b, Ecto.UUID.generate())), "trace_id")

      for conn <- [
            report(b, a.batch),
            report(b, "not-a-uuid"),
            report(b, Ecto.UUID.generate()),
            report(b, a.order)
          ] do
        assert conn.status == 404, conn.resp_body
        assert Map.delete(body_of(conn), "trace_id") == uniform
        refute conn.resp_body =~ a.batch
      end

      assert ok!(report(b, b.batch))["batch"]["lot_code"] == "L1"
    end

    test "AC8 a foreign tenant id in the query is ignored", %{a: a, b: b} do
      plain = ok!(report(a))

      crafted =
        conn(
          :get,
          "#{@base}/batches/#{a.batch}/report?tenant_id=#{b.schema}&batch_id=#{b.batch}&prefix=#{b.schema}"
        )
        |> put_req_header("authorization", "Bearer " <> a.tok_a)
        |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

      assert ok!(crafted) == plain
    end

    test "AC8 STOREKEEPER, TENANT_AUDITOR and a token without the permission are 403; TENANT_ADMIN 200; 401 without a credential; unknown host refused",
         %{ctx: ctx, a: a} do
      for role <- ["STOREKEEPER", "TENANT_AUDITOR", "TASK_WORKER"] do
        token = S.token(ctx, :a, [role], sub: "r-#{role}")
        conn = report(a, nil, token)
        assert conn.status == 403, "#{role}: #{conn.status} #{conn.resp_body}"
      end

      assert report(a).status == 200
      assert call("/batches/#{a.batch}/report", nil).status == 401

      slug = ctx.a.tenant.slug

      admin = Letflow.ProcurementFixture.user!(%{schema: a.schema, slug: slug}, ["TENANT_ADMIN"])
      worker = Letflow.ProcurementFixture.user!(%{schema: a.schema, slug: slug}, ["TASK_WORKER"])

      assert call("/batches/#{a.batch}/report", admin.plaintext, [
               {"x-tenant-slug", "no-such-company-5076"}
             ]).status == 401

      conn =
        call("/batches/#{a.batch}/report", worker.plaintext, [{"x-tenant-slug", slug}])

      assert conn.status == 403, conn.resp_body
    end

    test "AC9 the managed types and their count are unchanged" do
      assert MesCore.manifest().manages_entity_types == [
               "mes_recipe",
               "mes_recipe_version",
               "mes_recipe_line",
               "mes_work_order",
               "mes_batch_record",
               "mes_deviation",
               "mes_signature",
               "mes_qc_sample",
               "mes_qc_result"
             ]
    end
  end

  test "AC6 source scan: batch_report.ex reads only through the tenant prefix" do
    code =
      "lib/letflow/modules/mes_core/batch_report.ex"
      |> File.read!()
      |> String.replace(~r/@moduledoc """.*?"""/s, "")
      |> String.split("\n")
      |> Enum.reject(&String.match?(&1, ~r/^\s*#/))
      |> Enum.join("\n")

    refute code =~ ~r/tenant_id|tenant_slug|schema_name/
    refute code =~ ~r/Repo\.query|Ecto\.Adapters\.SQL/
    refute code =~ ~r/String\.to_atom|String\.to_existing_atom/
    assert code =~ "def read(prefix, batch_id) when is_binary(prefix)"
    refute code =~ ~r/Repo\.(all|one|get)/
    assert code =~ "Recipes.rows(prefix,"
  end
end
