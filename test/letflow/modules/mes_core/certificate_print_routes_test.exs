Code.require_file("../stock/count_freeze_fixture.exs", __DIR__)
Code.require_file("batch_fixture.exs", __DIR__)
Code.require_file("../procurement/procurement_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.CertificatePrintRoutesTest do
  @moduledoc """
  T-5505 (MES M11b, BP-MES-22): `GET /lots/:lot_id/certificate/print` of
  `Letflow.Modules.MesCore.Router`, permission `MesCertificateRead` (the permission of the read route,
  no new one), through the full pipeline with real tokens and two companies. Committed tenants,
  Sandbox `:auto`, `async: false`.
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

  defp lot!(schema, item, code) do
    {:ok, lot} = CatalogItems.create_lot(schema, %{"item_id" => item, "code" => code}, opts())
    lot["record_id"]
  end

  # One order and batch of lot code "L1" (MesBatchFixture) for `product`, and the lot "L1" of that item.
  defp company!(x, m) do
    {:ok, _} =
      Installs.install("mes_core", Ecto.UUID.generate(), prefix: x.schema, rationale: "T-5505")

    product =
      Cat.item!(x.schema, Fx.unique("P"), m.uom, %{"tracking_policy" => "lot"}).record_id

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

  defp call(path, token, headers \\ []) do
    conn = conn(:get, @base <> path)

    conn =
      if token, do: put_req_header(conn, "authorization", "Bearer " <> token), else: conn

    headers
    |> Enum.reduce(conn, fn {k, v}, c -> put_req_header(c, k, v) end)
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp print(c, q \\ "", lot \\ nil, token \\ nil),
    do: call("/lots/#{lot || c.lot}/certificate/print#{q}", token || c.tok_a)

  defp ctype(conn), do: conn |> get_resp_header("content-type") |> hd()

  defp docx_text(conn) do
    {:ok, files} = :zip.unzip(conn.resp_body, [:memory])
    {_, xml} = Enum.find(files, fn {n, _} -> to_string(n) == "word/document.xml" end)
    xml
  end

  # No record id of the data appears on the paper.
  defp refute_ids(text, c, body) do
    ids =
      Regex.scan(
        ~r/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/,
        Jason.encode!(body)
      )

    assert ids != [], "the data holds ids"
    for [id] <- ids, do: refute(text =~ id)
    refute text =~ c.product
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

  describe "certificate print" do
    setup :world!

    test "200 application/pdf for ru, kk, en; docx 200; the headers of REQ-943", %{a: a} do
      for q <- ["", "?lang=ru", "?lang=kk", "?lang=en"] do
        conn = print(a, q)
        assert conn.status == 200, "#{q}: #{conn.status} #{conn.resp_body}"
        assert ctype(conn) =~ "application/pdf"
        assert String.starts_with?(conn.resp_body, "%PDF")
        assert get_resp_header(conn, "x-letflow-template-layout") == ["standard"]
        assert get_resp_header(conn, "x-letflow-own-template") == ["none"]
      end

      conn = print(a, "?format=docx")
      assert conn.status == 200
      assert ctype(conn) =~ "wordprocessingml"
      assert String.starts_with?(conn.resp_body, "PK")
    end

    test "each language prints its own title; only the kk print carries the draft notice", %{a: a} do
      kk_notice = "Машиналық аударма, тексеруді қажет етеді"

      kk = docx_text(print(a, "?lang=kk&format=docx"))
      ru = docx_text(print(a, "?lang=ru&format=docx"))
      en = docx_text(print(a, "?lang=en&format=docx"))

      assert kk =~ "Сапа сертификаты" and kk =~ kk_notice
      assert ru =~ "Сертификат качества"
      refute ru =~ kk_notice
      assert en =~ "Certificate of quality"
      refute en =~ kk_notice
    end

    test "the print carries the content of the certificate: the lot, the batch, the results and the conclusion, in names and words; a lot with no batch leaves the empty sections out",
         %{a: a} do
      fill!(a)
      text = docx_text(print(a, "?lang=en&format=docx"))
      body = Jason.decode!(call("/lots/#{a.lot}/certificate", a.tok_a).resp_body)

      assert text =~ "Lot L1"
      assert text =~ "pH"
      assert text =~ "6.5 – 7.5"
      assert text =~ "Yes"
      assert text =~ "Released"
      # the inside papers are not on the certificate
      refute text =~ "mixer stopped"
      [batch | _] = body["batches"]
      refute text =~ batch["work_order_number"]
      refute_ids(text, a, body)

      empty = lot!(a.schema, a.product, "NOBATCH")
      conn = print(a, "?lang=en&format=docx", empty)
      assert conn.status == 200
      empty_text = docx_text(conn)
      assert empty_text =~ "NOBATCH"
      assert empty_text =~ "No decision has been made"
      refute empty_text =~ "Test results"
      refute empty_text =~ "QC results"
      refute empty_text =~ "Parameter"
      refute empty_text =~ "Product</w:t>"
    end

    test "no id, no code word and no server time on either paper, ru, kk and en", %{a: a} do
      fill!(a)
      body = Jason.decode!(call("/lots/#{a.lot}/certificate", a.tok_a).resp_body)
      report = Jason.decode!(call("/batches/#{a.batch}/report", a.tok_a).resp_body)

      for lang <- ~w(ru kk en),
          path <- [
            "/lots/#{a.lot}/certificate/print?format=docx&lang=#{lang}",
            "/batches/#{a.batch}/report/print?format=docx&lang=#{lang}"
          ] do
        conn = call(path, a.tok_a)
        assert conn.status == 200, "#{path}: #{conn.resp_body}"
        text = docx_text(conn)
        refute_ids(text, a, body)
        refute_ids(text, a, report)

        for word <- ~w(released equipment in_progress approved true false) do
          refute text =~ ">#{word}<", "#{path}: code word #{word}"
        end

        # a stored instant is never printed as stored
        refute text =~ ~r/\d{4}-\d{2}-\d{2}T\d{2}:\d{2}/, path
      end
    end

    test "the certificate names the only active company; with two the line stays empty", %{a: a} do
      # the fixture company has a legal entity of its own: retire it, so LE1 is the only active one
      {:ok, fixture_entities} =
        Letflow.Modules.ReadApi.list_active(a.schema, "org_legal_entity")

      for le <- fixture_entities do
        {:ok, _} = Letflow.Modules.Org.retire_legal_entity(a.schema, le["record_id"], opts())
      end

      {:ok, _} =
        Letflow.Modules.Org.create_legal_entity(
          a.schema,
          %{
            "code" => "LE1",
            "name" => "Acme Foods LLP",
            "name_kk" => "Акме Фудс ЖШС",
            "bin" => "123456789012"
          },
          opts()
        )

      kk = docx_text(print(a, "?lang=kk&format=docx"))
      en = docx_text(print(a, "?lang=en&format=docx"))
      assert kk =~ "Акме Фудс ЖШС" and kk =~ "123456789012"
      assert en =~ "Acme Foods LLP" and en =~ "123456789012"

      {:ok, _} =
        Letflow.Modules.Org.create_legal_entity(
          a.schema,
          %{"code" => "LE2", "name" => "Other LLP", "bin" => "210987654321"},
          opts()
        )

      two = docx_text(print(a, "?lang=en&format=docx"))
      refute two =~ "Acme Foods LLP"
      refute two =~ "123456789012"
      refute two =~ "Other LLP"
    end

    test "the refusals of the print: lang xx 422 invalid_lang, format xlsx 422 invalid_format, a character the font lacks 422 print_unsupported_character",
         %{a: a} do
      c1 = print(a, "?lang=xx")
      assert c1.status == 422 and c1.resp_body =~ "invalid_lang"
      c2 = print(a, "?format=xlsx")
      assert c2.status == 422 and c2.resp_body =~ "invalid_format"

      {:ok, s} = MesCore.draw_sample(a.schema, a.batch, %{}, opts())

      {:ok, _} =
        MesCore.add_result(
          a.schema,
          s["record_id"],
          %{"parameter" => "bad 漢字 char", "value" => "7"},
          opts()
        )

      c3 = print(a)
      assert c3.status == 422, "#{c3.status}"
      assert Jason.decode!(c3.resp_body)["reason"] == "print_unsupported_character"
      refute c3.resp_body =~ "%PDF"
    end

    test "unknown, malformed, other company and other type lot: one 404 body", %{a: a, b: b} do
      uniform =
        print(b, "", Ecto.UUID.generate()).resp_body
        |> Jason.decode!()
        |> Map.delete("trace_id")

      for conn <- [print(b, "", a.lot), print(b, "", "not-a-uuid"), print(b, "", a.batch)] do
        assert conn.status == 404, conn.resp_body
        assert Map.delete(Jason.decode!(conn.resp_body), "trace_id") == uniform
      end

      assert print(b).status == 200
    end

    test "permission matrix: STOREKEEPER, TENANT_AUDITOR, token 403; the holders and TENANT_ADMIN 200; 401; unknown host",
         %{ctx: ctx, a: a} do
      for role <- ["STOREKEEPER", "TENANT_AUDITOR", "MES_QC_ANALYST", "MES_OPERATOR"] do
        token = S.token(ctx, :a, [role], sub: "p-#{role}")
        assert print(a, "", nil, token).status == 403, role
      end

      for role <- ["TENANT_ADMIN", "MES_QA_RELEASER", "MES_SHIFT_LEAD"] do
        token = S.token(ctx, :a, [role], sub: "p-#{role}")
        assert print(a, "", nil, token).status == 200, role
      end

      assert call("/lots/#{a.lot}/certificate/print", nil).status == 401

      slug = ctx.a.tenant.slug
      admin = Letflow.ProcurementFixture.user!(%{schema: a.schema, slug: slug}, ["TENANT_ADMIN"])

      assert call("/lots/#{a.lot}/certificate/print", admin.plaintext, [
               {"x-tenant-slug", "no-such-company-5505"}
             ]).status == 401
    end

    test "no write: audit and ledger counts unchanged", %{a: a} do
      fill!(a)

      # The first request of a token writes one audit row of its own (the first print and the first
      # read alike), so a read of the JSON certificate is the warm-up and the snapshot follows it.
      assert call("/lots/#{a.lot}/certificate", a.tok_a).status == 200
      before = counts(a)
      assert print(a).status == 200
      assert counts(a) == before
      assert print(a, "?lang=kk&format=docx").status == 200
      assert counts(a) == before
    end
  end
end
