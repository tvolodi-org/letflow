Code.require_file("documents_fixture.exs", __DIR__)
Code.require_file("counts_fixture.exs", __DIR__)
Code.require_file("../stock/count_print_probe.exs", __DIR__)

defmodule Letflow.Modules.Assets.FormTemplatePrintRouterTest do
  @moduledoc """
  T-1985 (0089 S3), design tests A1-A4: `GET /cards/:id/print?form=da2` prints from the company's
  active template, and falls back to the standard layout on an outdated one, through the full
  `Letflow.Router`. REQ-943: every official form answers the two headers of the layout it carries
  and of the state of the company's own copy, and a copy that no longer passes the check prints the
  standard layout and says so. `async: false`.
  """

  use Letflow.DataCase, async: false

  import Letflow.DocumentSqlFixture, only: [exec!: 2, table: 2]

  alias Letflow.AssetsCountsFixture, as: F
  alias Letflow.AssetsDocsFixture, as: D
  alias Letflow.CompanyTemplateFixture, as: C
  alias Letflow.PdfConverterStandIn, as: StandIn
  alias Letflow.Documents.PrintHeaders

  @moduletag timeout: 300_000

  @fallback "document.official_form_template_fallback"

  setup do
    D.setup!([:a])
    |> then(&{:ok, &1})
  end

  defp card!(ctx) do
    card =
      D.card!(ctx.schema, "fixed", ctx.ma.unit, %{
        "currency" => "KZT",
        "acquisition_date" => "2026-03-01",
        "acquisition_cost" => "1200000.000000000",
        "accumulated_depreciation" => "49360.500000000",
        "book_value" => "1150639.500000000"
      })

    ctx = %{ctx | ma: %{ctx.ma | fixed: card}}
    D.commission!(ctx)
    card
  end

  defp print(ctx, id, q), do: D.request(:get, "/cards/#{id}/print?#{q}", ctx.tok_a)

  defp print_doc(ctx, id, q), do: D.request(:get, "/documents/#{id}/print?#{q}", ctx.tok_a)

  defp print_count(ctx, id, q), do: D.request(:get, "/counts/#{id}/print/sheet?#{q}", ctx.tok_a)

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

  # T-5472: with the converter on, the PDF of a form with an own template is the converted copy.
  test "P1 converter on: the card form and the act of an own template answer PDF or a code",
       ctx do
    C.active!(ctx.schema, "da2", "ru")
    card = card!(ctx)

    StandIn.switch_on!(StandIn.serve!(:pdf))
    pdf = print(ctx, card, "form=da2&format=pdf&lang=ru")
    assert pdf.status == 200, pdf.resp_body
    assert pdf.resp_body == StandIn.pdf()
    assert_received {:converted, _}

    ctx = %{ctx | ma: %{ctx.ma | fixed: card}}
    doc = D.issue!(ctx, D.writeoff_body(ctx.ma, %{}))
    C.active!(ctx.schema, "asset_act_writeoff", "ru")

    act = print_doc(ctx, doc["id"], "lang=ru")
    assert act.status == 200, act.resp_body
    assert act.resp_body == StandIn.pdf()

    StandIn.switch_on!(StandIn.serve!(:html))

    for failed <- [
          print(ctx, card, "form=da2&format=pdf&lang=ru"),
          print_doc(ctx, doc["id"], "lang=ru")
        ] do
      assert failed.status == 422, failed.resp_body
      assert Jason.decode!(failed.resp_body)["reason"] == "pdf_not_possible"
    end
  end

  test "A1 an active da2 template is printed and the headers say so", ctx do
    C.active!(ctx.schema, "da2", "ru")
    conn = print(ctx, card!(ctx), "form=da2&format=docx&lang=ru")
    assert conn.status == 200, conn.resp_body
    {:ok, files} = :zip.unzip(conn.resp_body, [:memory])
    {_, xml} = Enum.find(files, fn {n, _} -> n == ~c"word/document.xml" end)
    assert xml =~ C.marker()
    assert header(conn, PrintHeaders.layout_header()) == "own"
    assert header(conn, PrintHeaders.own_header()) == "usable"
  end

  test "A6 an own da2 template refuses the PDF of its language and answers Word", ctx do
    C.active!(ctx.schema, "da2", "ru")
    card = card!(ctx)

    refused = print(ctx, card, "form=da2&format=pdf&lang=ru")
    assert refused.status == 422, refused.resp_body
    assert Jason.decode!(refused.resp_body)["reason"] == "pdf_own_template"

    word = print(ctx, card, "form=da2&format=docx&lang=ru")
    assert word.status == 200, word.resp_body
    assert header(word, PrintHeaders.layout_header()) == "own"

    kk = print(ctx, card, "form=da2&format=pdf&lang=kk")
    assert kk.status == 200, kk.resp_body
  end

  test "A7 the plain act of a write-off: the PDF is refused and `format=docx` answers Word",
       ctx do
    card = card!(ctx)
    ctx = %{ctx | ma: %{ctx.ma | fixed: card}}
    doc = D.issue!(ctx, D.writeoff_body(ctx.ma, %{}))
    C.active!(ctx.schema, "asset_act_writeoff", "ru")

    refused = print_doc(ctx, doc["id"], "lang=ru")
    assert refused.status == 422, refused.resp_body
    assert Jason.decode!(refused.resp_body)["reason"] == "pdf_own_template"

    word = print_doc(ctx, doc["id"], "lang=ru&format=docx")
    assert word.status == 200, word.resp_body
    {:ok, files} = :zip.unzip(word.resp_body, [:memory])
    {_, xml} = Enum.find(files, fn {n, _} -> n == ~c"word/document.xml" end)
    assert xml =~ C.marker()
  end

  test "A2 an outdated da2 template answers the standard bytes and the fallback headers; the audit keeps one row a day",
       ctx do
    card = card!(ctx)
    standard = print(ctx, card, "form=da2&format=docx&lang=kk")
    assert standard.status == 200, standard.resp_body
    assert header(standard, PrintHeaders.layout_header()) == "standard"
    assert header(standard, PrintHeaders.own_header()) == "none"
    assert fallback_rows(ctx) == []

    C.outdated!(ctx.schema, ctx.a.tenant_id, "da2", "default")
    conn = print(ctx, card, "form=da2&format=docx&lang=kk")
    assert conn.status == 200, conn.resp_body
    assert conn.resp_body == standard.resp_body
    assert header(conn, PrintHeaders.layout_header()) == "standard-fallback"
    assert header(conn, PrintHeaders.own_header()) == "outdated"

    assert [{actor, _template}] = fallback_rows(ctx)
    assert actor == conn.assigns.auth_context.user_id

    # a second print on the same day adds no row
    again = print(ctx, card, "form=da2&format=docx&lang=kk")
    assert again.status == 200, again.resp_body
    assert [{_actor, _template}] = fallback_rows(ctx)

    # the PDF still prints; the copy is outdated but its bytes are never used
    pdf = print(ctx, card, "form=da2&format=pdf&lang=kk")
    assert pdf.status == 200, pdf.resp_body
    assert header(pdf, PrintHeaders.layout_header()) == "standard"
    assert header(pdf, PrintHeaders.own_header()) == "outdated"
  end

  test "A5 T-5344 name.kk and name.ru of a catalogue word differ on the assets route", ctx do
    card = card!(ctx)
    ctx = %{ctx | ma: %{ctx.ma | fixed: card}}
    doc = D.issue!(ctx, D.writeoff_body(ctx.ma, %{}))

    C.active_body!(
      ctx.schema,
      "da3",
      "default",
      "<w:p>" <> Letflow.FormTemplateDocx.run("kk={{reason.kk}};ru={{reason.ru}}") <> "</w:p>"
    )

    conn = print_doc(ctx, doc["id"], "form=da3&format=docx&lang=ru")
    assert conn.status == 200, conn.resp_body
    {:ok, files} = :zip.unzip(conn.resp_body, [:memory])
    {_, xml} = Enum.find(files, fn {n, _} -> n == ~c"word/document.xml" end)
    assert [_, kk, ru] = Regex.run(~r/kk=([^;<]*);ru=([^<]*)/u, xml)
    assert kk != "" and ru != "" and kk != ru
  end

  test "A3 a tenant with no own copy: the standard layout and no copy", ctx do
    card = card!(ctx)
    conn = print(ctx, card, "form=da2&format=docx&lang=ru")
    assert conn.status == 200, conn.resp_body
    assert header(conn, PrintHeaders.layout_header()) == "standard"
    assert header(conn, PrintHeaders.own_header()) == "none"

    pdf = print(ctx, card, "form=da2&format=pdf&lang=ru")
    assert pdf.status == 200, pdf.resp_body
    assert header(pdf, PrintHeaders.layout_header()) == "standard"
    assert header(pdf, PrintHeaders.own_header()) == "none"
    assert fallback_rows(ctx) == []
  end

  test "A4 the da1 document print and the inv8 count sheet carry the headers", ctx do
    doc = D.issue!(ctx)
    conn = print_doc(ctx, doc["id"], "form=da1&format=docx&lang=ru")
    assert conn.status == 200, conn.resp_body
    assert header(conn, PrintHeaders.layout_header()) == "standard"
    assert header(conn, PrintHeaders.own_header()) == "none"

    ctx = Map.put(ctx, :sw, F.sheet_world!(ctx.schema, ctx.ma))
    F.enable!(ctx.schema)
    id = F.world7!(ctx).id
    sheet = print_count(ctx, id, "form=inv8&format=docx&lang=ru")
    assert sheet.status == 200, sheet.resp_body
    assert header(sheet, PrintHeaders.layout_header()) == "standard"
    assert header(sheet, PrintHeaders.own_header()) == "none"
  end
end
