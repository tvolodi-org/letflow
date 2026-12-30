Code.require_file("two_side_fixture.exs", __DIR__)
Code.require_file("count_print_probe.exs", __DIR__)

defmodule Letflow.Modules.Stock.FormTemplatePrintRouterTest do
  @moduledoc """
  T-1985 (0089 S3), design tests R1-R6: `GET /documents/:id/print?form=z2` prints from the company's
  active template through the full `Letflow.Router` (real tokens, committed tenants). REQ-943: an
  official form answers the two headers of the layout it carries and of the state of the company's
  own copy, and a copy that no longer passes the check prints the standard layout and says so.
  `async: false`.
  """

  use Letflow.DataCase, async: false

  import Letflow.DocumentSqlFixture, only: [exec!: 2, table: 2]

  alias Letflow.CompanyTemplateFixture, as: C
  alias Letflow.PdfConverterStandIn, as: StandIn
  alias Letflow.Documents.PrintHeaders
  alias Letflow.Identity.TenantTimezone
  alias Letflow.Modules.Stock.CountPaperworkSource
  alias Letflow.Modules.Stock.CountPrintTest.PdfProbe
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockPostingFixture, as: P
  alias Letflow.StockTwoSideFixture, as: T

  @fallback "document.official_form_template_fallback"

  setup do
    ctx = P.setup!([:a, :b])
    Map.merge(ctx, P.tenant_b!(ctx))
  end

  defp print(ctx, id, q, tok \\ nil),
    do: D.request(:get, "/documents/#{id}/print?#{q}", tok || ctx.tok_a)

  defp get(ctx, path, tok \\ nil), do: D.request(:get, path, tok || ctx.tok_a)

  defp header(conn, name), do: conn |> Plug.Conn.get_resp_header(name) |> List.first()

  # The fallback rows of the tenant: the actor of the print and the copy it fell back from.
  defp fallback_rows(ctx) do
    %{rows: rows} =
      exec!(
        "SELECT actor_id::text, resource_id FROM #{table(ctx.schema, "audit_entries")} WHERE action = $1 ORDER BY timestamp, id",
        [@fallback]
      )

    Enum.map(rows, fn [actor, id] -> {actor, id} end)
  end

  defp issued(ctx, side \\ :a) do
    {tctx, m} = if side == :a, do: {ctx, ctx.ma}, else: {%{ctx | tok_a: ctx.tok_b}, ctx.mb}

    body =
      m
      |> D.body(nil, %{
        "kind" => "issue",
        "lines" => [%{"catalog_item_id" => m.item, "catalog_uom_id" => m.uom, "quantity" => "4"}]
      })
      |> Map.delete("counterparty_id")

    P.issue!(tctx, body)
  end

  defp docx_text(conn) do
    {:ok, files} = :zip.unzip(conn.resp_body, [:memory])
    {_, xml} = Enum.find(files, fn {n, _} -> n == ~c"word/document.xml" end)
    xml |> String.replace("</w:p>", "\n") |> String.replace(~r/<[^>]+>/, "")
  end

  # T-5472: with the converter on, the PDF of a form with an own template is the converted copy.
  test "P1 converter on: the official form and the plain act of an own template answer PDF",
       ctx do
    StandIn.switch_on!(StandIn.serve!(:pdf))
    C.active!(ctx.schema, "z2", "ru")
    id = issued(ctx)["id"]

    pdf = print(ctx, id, "form=z2&format=pdf&lang=ru")
    assert pdf.status == 200, pdf.resp_body
    assert pdf.resp_body == StandIn.pdf()
    assert header(pdf, PrintHeaders.own_header()) == "usable"
    assert_received {:converted, _}

    StandIn.switch_on!(StandIn.serve!(:refuses))
    failed = print(ctx, id, "form=z2&format=pdf&lang=ru")
    assert failed.status == 422, failed.resp_body
    assert Jason.decode!(failed.resp_body)["reason"] == "pdf_unavailable"
    assert print(ctx, id, "form=z2&format=docx&lang=ru").status == 200
  end

  test "R1 an active template is printed and filled with the document's data", ctx do
    C.active!(ctx.schema, "z2", "ru")
    conn = print(ctx, issued(ctx)["id"], "form=z2&format=docx&lang=ru")
    assert conn.status == 200, conn.resp_body
    text = docx_text(conn)
    assert text =~ C.marker()
    {:ok, item} = Letflow.Modules.CatalogItems.lookup(ctx.schema, ctx.ma.item)
    assert text =~ item["name"]
    assert header(conn, PrintHeaders.layout_header()) == "own"
    assert header(conn, PrintHeaders.own_header()) == "usable"
  end

  test "R7 T-5344 name.kk and name.ru of a catalogue word differ on the stock route", ctx do
    body =
      ctx.ma
      |> D.body(nil, %{
        "kind" => "write_off",
        "reason_code" => "damaged",
        "lines" => [
          %{"catalog_item_id" => ctx.ma.item, "catalog_uom_id" => ctx.ma.uom, "quantity" => "1"}
        ]
      })
      |> Map.delete("counterparty_id")

    doc = P.issue!(ctx, body)

    C.active_body!(
      ctx.schema,
      "z6",
      "default",
      "<w:tbl><w:tr><w:tc><w:p>" <>
        Letflow.FormTemplateDocx.run("kk={{lines.reason.kk}};ru={{lines.reason.ru}}") <>
        "</w:p></w:tc></w:tr></w:tbl>"
    )

    conn = print(ctx, doc["id"], "form=z6&format=docx&lang=ru")
    assert conn.status == 200, conn.resp_body
    assert docx_text(conn) =~ "kk=Зақымдалған;ru=Повреждено"
  end

  test "R2 an own template refuses the PDF, answers Word, and leaves the other language a PDF",
       ctx do
    C.active!(ctx.schema, "z2", "ru")
    id = issued(ctx)["id"]

    refused = print(ctx, id, "form=z2&format=pdf&lang=ru")
    assert refused.status == 422, refused.resp_body
    assert Jason.decode!(refused.resp_body)["reason"] == "pdf_own_template"

    word = print(ctx, id, "form=z2&format=docx&lang=ru")
    assert word.status == 200, word.resp_body
    assert docx_text(word) =~ C.marker()

    kk = print(ctx, id, "form=z2&format=pdf&lang=kk")
    assert kk.status == 200, kk.resp_body
    assert header(kk, PrintHeaders.own_header()) == "none"
    refute Enum.join(PdfProbe.items(kk.resp_body), "\n") =~ C.marker()
  end

  test "R8 the plain act of a transfer: the PDF is refused and `format=docx` answers Word", ctx do
    ctx = Map.put(ctx, :m2, T.b2!(ctx))

    body =
      T.body("transfer", ctx.ma, ctx.ma, ctx.m2, %{
        "lines" => [
          %{"catalog_item_id" => ctx.ma.item, "catalog_uom_id" => ctx.ma.uom, "quantity" => "4"}
        ]
      })

    id = T.issue!(ctx, body)["id"]
    before = print(ctx, id, "lang=ru")
    assert before.status == 200, before.resp_body

    C.active!(ctx.schema, "stock_act_transfer", "ru")
    refused = print(ctx, id, "lang=ru")
    assert refused.status == 422, refused.resp_body
    assert Jason.decode!(refused.resp_body)["reason"] == "pdf_own_template"

    word = print(ctx, id, "lang=ru&format=docx")
    assert word.status == 200, word.resp_body
    assert docx_text(word) =~ C.marker()
    assert [disposition] = Plug.Conn.get_resp_header(word, "content-disposition")
    assert disposition =~ ".docx"
  end

  test "R3 an outdated active template answers the standard bytes and the fallback headers; the audit keeps one row a day",
       ctx do
    id = issued(ctx)["id"]
    no_copy = print(ctx, id, "form=z2&format=docx&lang=ru")
    assert no_copy.status == 200, no_copy.resp_body
    assert header(no_copy, PrintHeaders.layout_header()) == "standard"
    assert header(no_copy, PrintHeaders.own_header()) == "none"
    assert fallback_rows(ctx) == []

    C.outdated!(ctx.schema, ctx.a.tenant_id, "z2", "ru")
    conn = print(ctx, id, "form=z2&format=docx&lang=ru")
    assert conn.status == 200, conn.resp_body
    assert conn.resp_body == no_copy.resp_body
    refute docx_text(conn) =~ C.marker()
    assert header(conn, PrintHeaders.layout_header()) == "standard-fallback"
    assert header(conn, PrintHeaders.own_header()) == "outdated"

    assert [{actor, _template}] = fallback_rows(ctx)
    assert actor == conn.assigns.auth_context.user_id

    # a second print on the same day adds no row
    again = print(ctx, id, "form=z2&format=docx&lang=ru")
    assert again.status == 200, again.resp_body
    assert [{_actor, _template}] = fallback_rows(ctx)

    # the PDF still prints; the copy is outdated but its bytes are never used
    pdf = print(ctx, id, "form=z2&format=pdf&lang=ru")
    assert pdf.status == 200, pdf.resp_body
    assert header(pdf, PrintHeaders.layout_header()) == "standard"
    assert header(pdf, PrintHeaders.own_header()) == "outdated"
  end

  test "R4 another tenant's template is not used", ctx do
    C.active!(ctx.schema, "z2", "ru")
    id = issued(ctx, :b)["id"]
    conn = print(ctx, id, "form=z2&format=docx&lang=ru", ctx.tok_b)
    assert conn.status == 200, conn.resp_body
    refute docx_text(conn) =~ C.marker()
  end

  test "R5 a tenant with no own copy: the standard layout and no copy", ctx do
    conn = print(ctx, issued(ctx)["id"], "form=z2&format=docx&lang=ru")
    assert conn.status == 200, conn.resp_body
    assert header(conn, PrintHeaders.layout_header()) == "standard"
    assert header(conn, PrintHeaders.own_header()) == "none"

    pdf = print(ctx, issued(ctx)["id"], "form=z2&format=pdf&lang=ru")
    assert pdf.status == 200, pdf.resp_body
    assert header(pdf, PrintHeaders.layout_header()) == "standard"
    assert header(pdf, PrintHeaders.own_header()) == "none"
    assert fallback_rows(ctx) == []
  end

  test "R6 the stock card and the stock sheet of an outdated copy answer the standard bytes and the fallback headers",
       ctx do
    receipt = P.issue!(ctx)
    P.post_and_complete!(ctx, receipt["id"])

    C.outdated!(ctx.schema, ctx.a.tenant_id, "z3", "ru")
    C.outdated!(ctx.schema, ctx.a.tenant_id, "z7", "ru")

    card =
      get(
        ctx,
        "/stock-card/print?sku=#{ctx.ma.item}&location=#{ctx.ma.location}&format=docx&lang=ru"
      )

    assert card.status == 200, card.resp_body
    assert header(card, PrintHeaders.layout_header()) == "standard-fallback"
    assert header(card, PrintHeaders.own_header()) == "outdated"

    {:ok, today} = TenantTimezone.today(CountPaperworkSource.zone(ctx.a.tenant_id))

    sheet =
      get(
        ctx,
        "/stock-sheet/print?location=#{ctx.ma.location}&from=#{Date.add(today, -2)}&to=#{today}&format=docx&lang=ru"
      )

    assert sheet.status == 200, sheet.resp_body
    assert header(sheet, PrintHeaders.layout_header()) == "standard-fallback"
    assert header(sheet, PrintHeaders.own_header()) == "outdated"
  end
end
