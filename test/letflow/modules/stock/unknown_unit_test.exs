defmodule Letflow.Modules.Stock.UnknownUnitTest do
  @moduledoc "T-3579: a record id that cannot be resolved never reaches a stock print or export."

  use ExUnit.Case, async: true

  alias Letflow.Modules.Stock.CountPaperwork
  alias Letflow.Modules.Stock.CountPrint
  alias Letflow.Modules.Stock.CountWorksheet
  alias Letflow.Modules.Stock.DocumentPrint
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

  test "document act: every unresolved id prints the unknown text of its kind" do
    header = %{
      "org_unit_id" => @gone,
      "to_org_unit_id" => @gone,
      "from_location_id" => @gone,
      "from_responsible_id" => @gone
    }

    lines =
      for unit <- [@known, @unknown] do
        %{"catalog_item_id" => @gone, "catalog_uom_id" => unit, "catalog_lot_id" => @gone}
      end

    doc = %{content: %{"kind" => "transfer", "header" => header, "lines" => lines}}
    names = %{uoms: count_names().units}
    labels = DocumentPrint.labels()

    for lang <- [:ru, :kk, :en] do
      {_, p} = DocumentPrint.layout(doc, names, lang)
      assert [%{"unit" => "шт — штука"}, %{"unit" => unknown} = line] = p["lines"]
      assert unknown == @texts[lang]
      assert line["item"] == labels.unknown_item[lang]
      assert line["lot"] == labels.unknown_lot[lang]

      [org, place, person] = p["sides"]
      assert org["from"] == labels.unknown_org_unit[lang]
      assert place["from"] == labels.unknown_location[lang]
      assert place["to"] == ""
      assert person["from"] == labels.unknown_employee[lang]
      assert [%{"full_name" => signer}, %{"full_name" => ""}] = p["signers"]
      assert signer == labels.unknown_employee[lang]
      refute inspect(p, limit: :infinity) =~ @uuid
    end

    content = %{"kind" => "receipt", "header" => %{"counterparty_id" => @gone}}
    {_, p} = DocumentPrint.layout(%{content: content}, %{}, :en)
    assert p["doc"]["counterparty"] == "unknown supplier"
  end
end
