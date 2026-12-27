defmodule Letflow.Documents.FormTemplate.CheckTest do
  @moduledoc """
  A company's own template accepts any content (owner direction of 27 Dec 2026, decision 0089 D3
  amended): nothing about its names refuses the upload; unknown names and marks the filler cannot
  replace are warnings.
  """
  use ExUnit.Case, async: true
  @moduletag :unit
  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.FormTemplate, as: F
  alias Letflow.FormTemplateDocx, as: D

  defp body(xml), do: D.valid("z2") |> D.body(xml) |> D.zip()

  # A template whose body is `xml` alone: none of the form's names.
  defp bare(form, xml) do
    pkg = D.valid(form)
    doc = ~s(<w:document #{D.namespaces()}><w:body>#{xml}</w:body></w:document>)
    D.zip(Map.put(pkg, "word/document.xml", doc))
  end

  defp warnings(bytes, form \\ "z2") do
    assert {:ok, out} = F.check(form, bytes)
    out.summary.warnings
  end

  test "every shipped form accepts a template with no placeholder at all" do
    for form <- FormPrint.forms() do
      assert warnings(bare(form, "<w:p>" <> D.run("made up text") <> "</w:p>"), form) == [],
             form
    end
  end

  test "names may repeat, move and be missing: no refusal and no warning" do
    for form <- ["z2", "hr_contract", "da1"] do
      {:ok, keys} = F.Keys.for_form(form)
      name = hd(keys.data)

      xml =
        "<w:tbl><w:tr><w:tc>#{D.p(name <> ".kk")}#{D.p(name)}</w:tc>" <>
          "<w:tc>#{D.p(name <> ".ru")}#{D.p(name)}#{D.p("tenant.logo")}</w:tc></w:tr></w:tbl>"

      assert warnings(bare(form, xml), form) == [], form
    end
  end

  test "an unknown name is a warning, listed once" do
    xml = D.p("private_marker") <> D.p("private_marker") <> D.p("org_name.en")

    assert warnings(body(xml)) == [
             %{code: "unknown_name", name: "private_marker", place: %{part: :document}},
             %{code: "unknown_name", name: "org_name.en", place: %{part: :document}}
           ]
  end

  test "a mark the filler cannot replace is a warning, never a refusal" do
    for runs <- [
          D.run("{{ legal.title }}"),
          D.run("{{Legal.Title}}"),
          D.run("{{" <> String.duplicate("a", 65) <> "}}"),
          "<w:r><w:t>{{org_</w:t><w:tab/><w:t>bin}}</w:t></w:r>"
        ] do
      assert [%{code: "placeholder_not_filled", name: nil}] =
               warnings(body("<w:p>#{runs}</w:p>"))
    end
  end

  test "headers, footers and text boxes take placeholders" do
    header = ~s(<w:hdr #{D.namespaces()}><w:p>#{D.run("{{org_")}#{D.run("name}}")}</w:p></w:hdr>)
    footer = ~s(<w:ftr #{D.namespaces()}><w:p>#{D.run("{{nope}}")}</w:p></w:ftr>)

    pkg =
      D.valid("z2")
      |> Map.put("word/header1.xml", header)
      |> Map.put("word/footer1.xml", footer)
      |> D.body("<w:p><w:r><w:txbxContent>#{D.p("org_bin")}</w:txbxContent></w:r></w:p>")

    assert warnings(D.zip(pkg)) == [
             %{code: "unknown_name", name: "nope", place: %{part: :footer}}
           ]
  end

  test "warnings are capped, and so is the number of placeholders" do
    xml = Enum.map_join(1..150, &D.p("private_marker#{&1}"))
    assert length(warnings(body(xml))) == 100

    assert {:error, [%{code: :too_large}]} =
             F.check("z2", body("<w:p>" <> D.run(String.duplicate("{{a}}", 5_001)) <> "</w:p>"))
  end

  test "the file-safety rules still refuse" do
    assert {:error, [%{code: :tracked_change}]} =
             F.check("z2", D.valid("z2") |> D.refused() |> D.zip())
  end
end
