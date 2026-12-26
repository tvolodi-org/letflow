Code.require_file("../stock/count_freeze_fixture.exs", __DIR__)
Code.require_file("batch_fixture.exs", __DIR__)
Code.require_file("../procurement/procurement_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.BatchReportPrintRoutesTest do
  @moduledoc """
  REQ-934 part 2 (MES M8b2): `GET /batches/:batch_id/report/print` (`Letflow.Modules.MesCore.Router`, permission
  `MesBatchReportRead`) through the full pipeline with real tokens and two companies. P2..P5.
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
      Installs.install("mes_core", Ecto.UUID.generate(), prefix: x.schema, rationale: "REQ-934")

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

  defp print(c, q \\ "", id \\ nil, token \\ nil),
    do: call("/batches/#{id || c.batch}/report/print#{q}", token || c.tok_a)

  defp counts(c) do
    %{rows: [[audit]]} = Repo.query!(~s|SELECT count(*) FROM "#{c.schema}".audit_entries|)
    %{rows: [[entries]]} = Repo.query!(~s|SELECT count(*) FROM "#{c.schema}".ledger_entry|)
    %{rows: [[legs]]} = Repo.query!(~s|SELECT count(*) FROM "#{c.schema}".ledger_leg|)
    {audit, entries, legs}
  end

  defp ctype(conn), do: conn |> get_resp_header("content-type") |> hd()

  describe "print" do
    setup :world!

    test "P2 route: 200 application/pdf for ru, kk, en; docx 200; the headers of REQ-943", %{a: a} do
      for q <- ["", "?lang=ru", "?lang=kk", "?lang=en"] do
        conn = print(a, q)
        assert conn.status == 200, "#{q}: #{conn.status}"
        assert ctype(conn) =~ "application/pdf"
        assert String.starts_with?(conn.resp_body, "%PDF")
        assert get_resp_header(conn, "x-letflow-template-layout") == ["standard"]
        assert get_resp_header(conn, "x-letflow-own-template") == ["none"]
      end

      conn = print(a, "?format=docx")
      assert conn.status == 200
      assert ctype(conn) =~ "wordprocessingml"
      assert String.starts_with?(conn.resp_body, "PK")
      assert get_resp_header(conn, "x-letflow-template-layout") == ["standard"]
      assert get_resp_header(conn, "x-letflow-own-template") == ["none"]
    end

    test "P2 each language prints its own title; only the kk print carries the draft notice", %{
      a: a
    } do
      kk_notice = "Машиналық аударма, тексеруді қажет етеді"
      ru_notice = "Машинный перевод, требует проверки носителем языка"

      text = fn q ->
        conn = print(a, q <> "format=docx")
        assert conn.status == 200
        {:ok, files} = :zip.unzip(conn.resp_body, [:memory])
        {_, xml} = Enum.find(files, fn {n, _} -> to_string(n) == "word/document.xml" end)
        xml
      end

      kk = text.("?lang=kk&")
      ru = text.("?lang=ru&")
      en = text.("?lang=en&")
      none = text.("?")

      assert kk =~ "Партия бойынша есеп" and kk =~ kk_notice
      refute ru =~ kk_notice
      assert ru =~ "Отчёт о партии"
      assert en =~ "Batch report"
      refute en =~ kk_notice
      refute en =~ ru_notice
      assert none =~ "Отчёт о партии"
      refute kk =~ "Batch report"
    end

    test "P3 lang xx 422 invalid_lang; format xlsx 422 invalid_format", %{a: a} do
      c1 = print(a, "?lang=xx")
      assert c1.status == 422 and c1.resp_body =~ "invalid_lang"
      c2 = print(a, "?format=xlsx")
      assert c2.status == 422 and c2.resp_body =~ "invalid_format"
    end

    test "P3 a character the font lacks is 422 print_unsupported_character", %{a: a} do
      {:ok, _} =
        MesCore.raise_deviation(
          a.schema,
          a.order,
          %{"category" => "equipment", "description" => "bad 漢字 char"},
          opts()
        )

      conn = print(a)
      assert conn.status == 422, "#{conn.status}"
      assert Jason.decode!(conn.resp_body)["reason"] == "print_unsupported_character"
      refute conn.resp_body =~ "%PDF"
    end

    test "P4 unknown, malformed, other company batch: one 404 body", %{a: a, b: b} do
      uniform =
        Map.delete(Jason.decode!(print(b, "", Ecto.UUID.generate()).resp_body), "trace_id")

      for conn <- [print(b, "", a.batch), print(b, "", "not-a-uuid"), print(b, "", a.order)] do
        assert conn.status == 404
        assert Map.delete(Jason.decode!(conn.resp_body), "trace_id") == uniform
      end

      assert print(b, "", b.batch).status == 200
    end

    test "P4 permission matrix: STOREKEEPER, TENANT_AUDITOR, token 403; TENANT_ADMIN 200; 401; unknown host",
         %{ctx: ctx, a: a} do
      for role <- ["STOREKEEPER", "TENANT_AUDITOR", "TASK_WORKER"] do
        token = S.token(ctx, :a, [role], sub: "r-#{role}")
        assert print(a, "", nil, token).status == 403, role
      end

      assert print(a).status == 200
      assert call("/batches/#{a.batch}/report/print", nil).status == 401

      slug = ctx.a.tenant.slug
      admin = Letflow.ProcurementFixture.user!(%{schema: a.schema, slug: slug}, ["TENANT_ADMIN"])

      assert call("/batches/#{a.batch}/report/print", admin.plaintext, [
               {"x-tenant-slug", "no-such-company-5078"}
             ]).status == 401
    end

    test "P5 no write: audit and ledger counts unchanged", %{a: a} do
      # The first request of a token writes one audit row of its own (a measured 92 -> 93 on the first print
      # and on the first read alike), so a read of the JSON report is the warm-up and the snapshot follows it.
      assert call("/batches/#{a.batch}/report", a.tok_a).status == 200
      before = counts(a)
      assert print(a).status == 200
      assert counts(a) == before
      assert print(a, "?lang=kk&format=docx").status == 200
      assert counts(a) == before
    end
  end
end
