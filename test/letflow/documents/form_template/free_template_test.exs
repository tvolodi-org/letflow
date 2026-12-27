defmodule Letflow.Documents.FormTemplate.FreeTemplateTest do
  @moduledoc """
  A company's own template, written freely (owner direction of 27 Dec 2026): names repeat, stand
  in table cells, headers and footers, unknown names print blank, and every name is also offered
  as `name.kk` and `name.ru`. All text here is made up.
  """
  use ExUnit.Case, async: true
  @moduletag :unit
  alias Letflow.Documents.{FormPrint, FormTemplate}
  alias FormTemplate.{Keys, Xml}
  alias Letflow.FormTemplateDocx, as: D

  defp template(body, extra \\ %{}) do
    D.valid("z2")
    |> Map.put(
      "word/document.xml",
      ~s(<w:document #{D.namespaces()}><w:body>#{body}</w:body></w:document>)
    )
    |> Map.merge(extra)
    |> D.zip()
  end

  defp part_texts(bytes, part) do
    {:ok, tree} = bytes |> D.unpack() |> Map.fetch!(part) |> Xml.parse()

    tree
    |> Xml.named("w:p")
    |> Enum.map(fn p -> p |> Xml.named("w:t") |> Enum.map_join(&Xml.text/1) end)
  end

  defp texts(bytes), do: part_texts(bytes, "word/document.xml")

  defp row(cells),
    do: "<w:tr>" <> Enum.map_join(cells, &("<w:tc>" <> D.p(&1) <> "</w:tc>")) <> "</w:tr>"

  test "a two-column table: each language in its column, unknown names blank, repeats filled" do
    bytes =
      template(
        "<w:tbl>" <>
          row(["number.kk", "number.ru"]) <>
          row(["number", "number"]) <> row(["nope", "legal.title.ru"]) <> "</w:tbl>"
      )

    localize = fn lang -> %{"number" => "N-" <> lang} end

    assert {:ok, out} =
             FormTemplate.fill("z2", bytes, %{"number" => "N-1"}, "ru", localize: localize)

    ru_title = FormPrint.catalog_text(FormPrint.catalog(), "z2.title", "ru")
    assert ["N-kk", "N-ru", "N-1", "N-1", "", ^ru_title | _] = texts(out)

    # Without a source per language the same data serves every language.
    assert {:ok, out} = FormTemplate.fill("z2", bytes, %{"number" => "N-1"}, "ru")
    assert ["N-1", "N-1", "N-1", "N-1" | _] = texts(out)
  end

  test "headers and footers are filled" do
    part = fn tag, name -> "<w:#{tag} #{D.namespaces()}>#{D.p(name)}</w:#{tag}>" end

    bytes =
      template(D.p("number"), %{
        "word/header1.xml" => part.("hdr", "number"),
        "word/footer1.xml" => part.("ftr", "org_name.kk")
      })

    assert {:ok, out} =
             FormTemplate.fill("z2", bytes, %{"number" => "N-1", "org_name" => "Org"}, "ru")

    assert part_texts(out, "word/header1.xml") == ["N-1"]
    assert part_texts(out, "word/footer1.xml") == ["Org"]
  end

  test "a row with line names repeats once per line, in any order; other forms likewise" do
    for form <- ["z2", "z1", "da1"] do
      {:ok, keys} = Keys.for_form(form)
      {:ok, layout} = FormPrint.layout(form)
      [table | _] = keys.tables
      [first, second | _] = table.lines
      block = Enum.find(layout["blocks"], &(&1["type"] == "table"))
      column = first |> String.split(".") |> List.last()

      rows = for n <- 1..3, do: %{column => "line#{n}"}

      bytes = template("<w:tbl>" <> row([second, first <> ".kk", first, "nope"]) <> "</w:tbl>")
      assert {:ok, out} = FormTemplate.fill(form, bytes, %{block["rows"] => rows}, "ru")

      assert texts(out) |> Enum.filter(&String.starts_with?(&1, "line")) ==
               Enum.flat_map(1..3, &["line#{&1}", "line#{&1}"]),
             form

      # No lines: the row is left out; a line name outside a row of a table is blank.
      assert {:ok, out} = FormTemplate.fill(form, bytes, %{}, "ru")
      refute Enum.any?(texts(out), &String.contains?(&1, "{{"))

      assert {:ok, out} =
               FormTemplate.fill(form, template(D.p(first)), %{block["rows"] => rows}, "ru")

      assert [""] = Enum.take(texts(out), 1)
    end
  end

  test "a second read with fewer lines keeps every plain line" do
    {:ok, keys} = Keys.for_form("z2")
    {:ok, layout} = FormPrint.layout("z2")
    [table | _] = keys.tables
    [first | _] = table.lines
    block = Enum.find(layout["blocks"], &(&1["type"] == "table"))
    column = first |> String.split(".") |> List.last()
    rows = fn n -> %{block["rows"] => for(i <- 1..n, do: %{column => "line#{i}"})} end

    bytes = template("<w:tbl>" <> row([first, first <> ".kk"]) <> "</w:tbl>")

    assert {:ok, out} =
             FormTemplate.fill("z2", bytes, rows.(3), "ru", localize: fn _ -> rows.(1) end)

    assert ["line1", "line1", "line2", "", "line3", ""] = texts(out) |> Enum.take(6)
  end

  test "every name of every form, and its two languages, fits a placeholder" do
    for form <- FormPrint.forms() do
      {:ok, keys} = Keys.for_form(form)
      assert Enum.all?(Keys.known(keys), &(byte_size(&1) <= FormTemplate.limits().name)), form
    end
  end
end
