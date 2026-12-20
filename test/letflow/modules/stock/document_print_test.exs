Code.require_file("count_print_probe.exs", __DIR__)

defmodule Letflow.Modules.Stock.DocumentPrintTest do
  @moduledoc """
  REQ-737 / GH #3860 (T-4733): the three stock acts (transfer, hand over, return) print through the
  platform print engine `Letflow.Documents.FormPrint` and the shipped layout of the act
  (`priv/print_forms/stock_act_<kind>.json`). No database.

  The golden of the test is the text the CODE-BUILT layout printed before T-4733
  (`lib/letflow/modules/stock/document_print.ex`, gone since): it was captured from the PDF of that
  layout with the script of the task folder (`red-proof/dump_old.exs`, the capture in
  `red-proof/before.txt`) and is frozen here. Every item below must come out of the FormPrint layout
  (containment, not identity: the engine adds its platform-wide conventions, the numbered column
  headers "1. Party", the page footer and, in kk, the machine-draft notice; the owner confirms them).
  The items are: the title, the number label, the issued and the event time with the offset, both sides'
  organisation, place and responsible person, the stored decimal quantity of every line and the
  two signer rows.
  """

  use ExUnit.Case, async: true

  alias Letflow.Documents.FormPrint
  alias Letflow.Modules.Stock.CountPrintTest.PdfProbe
  alias Letflow.Modules.Stock.FormAct

  @org_a "00000000-0000-0000-0000-0000000000a1"
  @org_b "00000000-0000-0000-0000-0000000000a2"
  @loc_a "00000000-0000-0000-0000-0000000000b1"
  @loc_b "00000000-0000-0000-0000-0000000000b2"
  @emp_a "00000000-0000-0000-0000-0000000000c1"
  @emp_b "00000000-0000-0000-0000-0000000000c2"
  @item "00000000-0000-0000-0000-0000000000d1"
  @uom "00000000-0000-0000-0000-0000000000d2"

  # The golden: the head of the act and the rows of the sides, per language, as the code-built
  # layout printed them.
  @head %{
    ru: [
      "Номер: TR-2026-000007",
      "Выдан: 04-11-2026 10:00 (UTC+05:00)",
      "Время операции: 04-11-2026 10:00 (UTC+05:00)",
      "Подразделение",
      "Место хранения",
      "Материально ответственное лицо"
    ],
    kk: [
      "Нөмірі: TR-2026-000007",
      "Берілген уақыты: 04-11-2026 10:00 (UTC+05:00)",
      "Операция уақыты: 04-11-2026 10:00 (UTC+05:00)",
      "Бөлімше",
      "Сақтау орны",
      "Материалдық жауапты тұлға"
    ],
    en: [
      "Number: TR-2026-000007",
      "Issued at: 2026-11-04 10:00 (UTC+05:00)",
      "Event time: 2026-11-04 10:00 (UTC+05:00)",
      "Organisation unit",
      "Location",
      "Responsible"
    ]
  }

  # The title of each act in each language.
  @titles %{
    {"transfer", :ru} => "Акт перемещения",
    {"transfer", :kk} => "Орнын ауыстыру актісі",
    {"transfer", :en} => "Act of transfer",
    {"hand_over", :ru} => "Акт передачи",
    {"hand_over", :kk} => "Тапсыру актісі",
    {"hand_over", :en} => "Act of hand over",
    {"return", :ru} => "Акт возврата",
    {"return", :kk} => "Қайтару актісі",
    {"return", :en} => "Act of return"
  }

  # The two sides and the two signer rows of each act: the from and the to organisation, place and
  # responsible person, then the name and the personnel code of the two signers.
  @sides %{
    "transfer" => [
      "UA Alpha",
      "UB Beta",
      "LA ShelfA",
      "LB ShelfB",
      "Anna Alpha E-1",
      "Boris Beta E-2",
      "Anna Alpha",
      "E-1",
      "Boris Beta",
      "E-2"
    ],
    "hand_over" => [
      "UA Alpha",
      "UB Beta",
      "LA ShelfA",
      "LB ShelfB",
      "Anna Alpha E-1",
      "Boris Beta E-2",
      "Anna Alpha",
      "E-1",
      "Boris Beta",
      "E-2"
    ],
    "return" => [
      "UB Beta",
      "UA Alpha",
      "LB ShelfB",
      "LA ShelfA",
      "Boris Beta E-2",
      "Anna Alpha E-1",
      "Boris Beta",
      "E-2",
      "Anna Alpha",
      "E-1"
    ]
  }

  # The stored decimal quantity of a line, per language.
  @quantity %{ru: "0,000000001", kk: "0,000000001", en: "0.000000001"}

  defp header("return") do
    %{
      "from_org_unit_id" => @org_b,
      "org_unit_id" => @org_a,
      "from_location_id" => @loc_b,
      "to_location_id" => @loc_a,
      "from_responsible_id" => @emp_b,
      "to_responsible_id" => @emp_a
    }
  end

  defp header(_kind) do
    %{
      "org_unit_id" => @org_a,
      "to_org_unit_id" => @org_b,
      "from_location_id" => @loc_a,
      "to_location_id" => @loc_b,
      "from_responsible_id" => @emp_a,
      "to_responsible_id" => @emp_b
    }
  end

  defp issued(kind, lines \\ nil, extra \\ %{}) do
    lines =
      lines ||
        [
          %{
            "line_no" => 1,
            "catalog_item_id" => @item,
            "catalog_uom_id" => @uom,
            "quantity" => "0.000000001"
          }
        ]

    header = header(kind) |> Map.merge(extra) |> Map.put("event_time", "2026-11-04T05:00:00Z")

    %{
      number_label: "TR-2026-000007",
      version_no: 2,
      issued_at: "2026-11-04T05:00:00Z",
      content: %{"kind" => kind, "header" => header, "lines" => lines}
    }
  end

  defp names(extra \\ %{}) do
    Map.merge(
      %{
        timezone: "Asia/Almaty",
        offsets: %{issued_at: 18_000, event_time: 18_000},
        org_units: %{
          @org_a => %{code: "UA", name: "Alpha"},
          @org_b => %{code: "UB", name: "Beta"}
        },
        locations: %{
          @loc_a => %{code: "LA", name: "ShelfA"},
          @loc_b => %{code: "LB", name: "ShelfB"}
        },
        employees: %{
          @emp_a => %{full_name: "Anna Alpha", code: "E-1"},
          @emp_b => %{full_name: "Boris Beta", code: "E-2"}
        },
        items: %{@item => %{code: "I1", name: "Widget"}},
        uoms: %{@uom => %{code: "pcs", name: "Pieces"}},
        counterparties: %{"supplier" => %{name: "Supplier", tax_id: "123"}},
        lots: %{}
      },
      extra
    )
  end

  defp build(issued, names, kind, lang) do
    FormPrint.build(
      FormAct.form(kind),
      FormAct.data(issued, names, kind, lang),
      Atom.to_string(lang),
      :pdf
    )
  end

  describe "G1 the printed text is the text of the code-built layout" do
    for kind <- ~w(transfer hand_over return), lang <- [:ru, :kk, :en] do
      test "#{kind} #{lang}: title, head, both sides, quantity and the two signers" do
        kind = unquote(kind)
        lang = unquote(lang)

        assert {:ok, pdf} = build(issued(kind), names(), kind, lang)
        assert "%PDF-" <> _ = pdf
        text = PdfProbe.items(pdf)

        expected =
          [@titles[{kind, lang}] | @head[lang]] ++
            @sides[kind] ++ [@quantity[lang], "I1 Widget", "pcs — Pieces", "1"]

        for item <- expected do
          assert item in text, "#{kind} #{lang}: #{inspect(item)} is not in the print"
        end
      end
    end
  end

  test "G1b the note prints when the document has one, and stays out when it has none" do
    assert {:ok, pdf} =
             build(issued("transfer", nil, %{"note" => "Broken"}), names(), "transfer", :en)

    assert "Note: Broken" in PdfProbe.items(pdf)

    assert {:ok, pdf} = build(issued("transfer"), names(), "transfer", :en)
    refute Enum.any?(PdfProbe.items(pdf), &String.starts_with?(&1, "Note"))
  end

  test "G2 the three acts are shipped forms of the engine and the catalog holds every wording" do
    for kind <- FormAct.kinds() do
      form = FormAct.form(kind)
      assert form in FormPrint.forms()
      assert {:ok, layout} = FormPrint.layout(form)
      assert FormPrint.validate_layout(layout, FormPrint.catalog()) == :ok, form
      assert FormPrint.languages(layout, FormPrint.catalog(), %{}) == ["ru", "kk", "en"], form
    end
  end

  test "G3 every label of the three layouts has a ru, a kk and an en text" do
    catalog = FormPrint.catalog()

    for kind <- FormAct.kinds() do
      {:ok, layout} = FormPrint.layout(FormAct.form(kind))

      for block <- layout["blocks"], key <- labels_of(block) do
        for lang <- ~w(ru kk en) do
          text = FormPrint.catalog_text(catalog, key, lang)
          assert is_binary(text) and text != "", "#{key} #{lang}"
        end
      end
    end
  end

  test "G4 the act kinds are the three two-sided acts" do
    assert FormAct.kinds() == ~w(transfer hand_over return)
    assert FormAct.form("transfer") == "stock_act_transfer"
  end

  test "G5 the mapper is pure: no database, no clock, no process" do
    src = File.read!("lib/letflow/modules/stock/form_act.ex")
    refute src =~ "Repo"
    refute src =~ "Ledger"
    refute src =~ "attach_artefact"
  end

  defp labels_of(%{"type" => "table"} = b), do: Enum.map(b["columns"], & &1["label"])
  defp labels_of(%{"type" => "boxed_pairs", "cells" => cells}), do: Enum.map(cells, & &1["label"])
  defp labels_of(%{"label" => label}), do: [label]
  defp labels_of(_), do: []
end

defmodule Letflow.Modules.Stock.UnknownUnitTest do
  @moduledoc "T-3579: a record id that cannot be resolved never reaches a stock print or export."

  use ExUnit.Case, async: true

  alias Letflow.Documents.FormPrint
  alias Letflow.Modules.Stock.CountPaperwork
  alias Letflow.Modules.Stock.CountPrint
  alias Letflow.Modules.Stock.CountWorksheet
  alias Letflow.Modules.Stock.FormCountInv10
  alias Letflow.Modules.Stock.StockCardSource

  @uuid ~r/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i
  @known "aaaaaaaa-0000-0000-0000-000000000001"
  @unknown "bbbbbbbb-0000-0000-0000-000000000002"
  @gone "cccccccc-0000-0000-0000-000000000003"
  @texts %{ru: "неизвестная единица", kk: "белгісіз өлшем бірлігі", en: "unknown unit"}

  defp count_lines do
    for {unit, n} <- [{@known, 1}, {@unknown, 2}] do
      %{
        "line_no" => n,
        "kind" => "book",
        "location_id" => @gone,
        "catalog_item_id" => @gone,
        "unit_ref" => unit,
        "book_quantity" => "1",
        "counted_quantity" => "1"
      }
    end
  end

  defp count_names, do: %{units: %{@known => %{code: "шт", name: "штука"}}}

  defp issued(content),
    do: %{number_label: "CS-1", version_no: 1, content: content, order_content: %{}}

  defp xlsx_text(binary) do
    {:ok, files} = :zip.unzip(binary, [:memory])

    for {name, xml} <- files, to_string(name) =~ ~r/sharedStrings|worksheets/, into: "", do: xml
  end

  test "count sheet workbook: a known unit is code and name, an unknown one words, no id" do
    for lang <- [nil, :ru, :kk, :en] do
      doc = issued(%{"lines" => count_lines()})
      {:ok, bin} = CountPaperwork.build(:sheet, doc, count_names(), lang)
      text = xlsx_text(bin)
      assert text =~ "шт штука"
      assert text =~ @texts[lang || :en]
      refute text =~ @uuid
    end
  end

  test "count PDF and worksheet projections hold no id" do
    for lang <- [:ru, :kk, :en] do
      content = %{"lines" => count_lines()}
      {_, print} = CountPrint.layout(:sheet, issued(content), count_names(), lang)

      input = %{status: "ordered", order: %{}, lines: count_lines(), names: count_names()}
      input = Map.merge(input, %{content: content, as_of: nil})
      {_, worksheet} = CountWorksheet.layout(input, lang, false)

      for projection <- [print, worksheet] do
        shown = inspect(projection, limit: :infinity, printable_limit: :infinity)
        assert shown =~ "шт штука"
        assert shown =~ @texts[lang]
        refute shown =~ @uuid
      end
    end
  end

  test "official form and stock card unit: unknown words for an unknown id, a plain code stays" do
    d = FormCountInv10.data(issued(%{"lines" => count_lines()}), count_names())
    assert Enum.map(d["lines"], & &1["unit"]) == ["шт штука", "неизвестная единица"]
    refute inspect(d, limit: :infinity) =~ @uuid
    assert StockCardSource.unit_name("unused_prefix", "kg") == "kg"
  end

  test "official count form: the unknown unit words follow the selected language" do
    for lang <- [:ru, :kk, :en] do
      names = Map.put(count_names(), :lang, lang)
      d = FormCountInv10.data(issued(%{"lines" => count_lines()}), names)
      assert List.last(d["lines"])["unit"] == @texts[lang]
      refute inspect(d, limit: :infinity) =~ @uuid
    end
  end

  test "stock card and sheet unit: an unresolvable id prints the words of the language, no id" do
    for lang <- [:ru, :kk, :en] do
      assert StockCardSource.unit_name("no_such_prefix", @unknown, lang) == @texts[lang]
    end

    assert StockCardSource.unit_name("no_such_prefix", @unknown) == @texts.ru
  end
end
