defmodule Letflow.Documents.FormTemplate.ResourceLimitsTest do
  @moduledoc """
  Security audit T-5436, findings 13 and 14: an uploaded docx may not buy CPU with namespace
  declarations and elements (`FormTemplate.Xml`), nor memory with a large repeated row
  (`FormTemplate.Filler`); `FormTemplate.Sanitizer` stays linear in the relationships.
  """
  use ExUnit.Case, async: true
  @moduletag :unit
  alias Letflow.Documents.{FormPrint, FormTemplate}
  alias FormTemplate.{Keys, Xml}
  alias Letflow.FormTemplateDocx, as: D

  defp document(body, root_attrs \\ ""),
    do: ~s(<w:document #{D.namespaces()} #{root_attrs}><w:body>#{body}</w:body></w:document>)

  defp upload(document, extra \\ %{}) do
    D.valid("z2")
    |> Map.put("word/document.xml", document)
    |> Map.merge(extra)
    |> D.zip()
  end

  defp declarations(n), do: Enum.map_join(1..n, " ", &~s(xmlns:n#{&1}="urn:x:#{&1}"))

  # Random text, so that the entry stays under the compression ratio limit of the upload.
  defp noise(bytes),
    do: bytes |> :crypto.strong_rand_bytes() |> Base.encode64() |> binary_part(0, bytes)

  # The first repeat of z2: its data key, and the placeholder and data column of one line name.
  defp repeat do
    {:ok, keys} = Keys.for_form("z2")
    {:ok, layout} = FormPrint.layout("z2")
    # Its first column is the row number, which the platform fills itself.
    [%{lines: [_, name | _]} | _] = keys.tables
    block = Enum.find(layout["blocks"], &(&1["type"] == "table"))
    {block["rows"], name, name |> String.split(".") |> List.last()}
  end

  defp table(static) do
    {_, name, _} = repeat()
    "<w:tbl><w:tr><w:tc>#{D.p(name)}</w:tc>#{static}</w:tr></w:tbl>"
  end

  defp fill(static, lines, value \\ "v") do
    {rows, _, column} = repeat()
    data = %{rows => for(_ <- 1..lines, do: %{column => value})}
    FormTemplate.fill("z2", upload(document(table(static))), data, "ru")
  end

  test "13: more namespace declarations than the limit are refused" do
    bytes = upload(document("<w:p/>", declarations(FormTemplate.limits().namespaces)))
    assert {:error, [%{code: :xml_unreadable}]} = FormTemplate.check("z2", bytes)
  end

  test "13: more elements than the limit are refused" do
    # Attributes vary the text enough to stay under the compression ratio limit, and little
    # enough to stay well under the compressed limit with any deflate implementation.
    body = Enum.map_join(1..400_001, &~s(<w:p w:i="#{:erlang.phash2(&1, 100)}"/>))
    bytes = upload(document(body))
    assert byte_size(bytes) < div(FormTemplate.limits().compressed * 3, 4)
    assert {:error, [%{code: :xml_unreadable}]} = Xml.parse(document(body))
    assert {:error, [%{code: :xml_unreadable}]} = FormTemplate.check("z2", bytes)
  end

  @tag timeout: 20_000
  test "13: the cost of an element does not grow with the inherited declarations" do
    xml = document(String.duplicate("<w:p/>", 150_000), declarations(4_000))
    assert {:ok, _} = Xml.parse(xml)
  end

  test "13: a declaration on a child is still checked" do
    for bad <- [
          ~s(<w:p xmlns:w="urn:other"/>),
          ~s(<w:p xmlns:z="http://purl.oclc.org/ooxml/wordprocessingml/main"/>),
          ~s(<w:p xmlns:z="http://schemas.openxmlformats.org/wordprocessingml/2006/main"/>),
          ~s(<z:p/>)
        ] do
      assert {:error, [%{code: :xml_unreadable}]} = Xml.parse(document(bad)), bad
    end

    assert {:ok, _} = Xml.parse(document(~s(<z:p xmlns:z="urn:z"><z:r/></z:p>)))
  end

  test "14: a repeated row with large static cells is refused before it is copied" do
    static = "<w:tc>#{"<w:p>" <> D.run(noise(100_000)) <> "</w:p>"}</w:tc>"
    assert {:error, [%{code: :too_large}]} = fill(static, 1_000)
  end

  test "14: a repeated row with very many nodes is refused" do
    assert {:error, [%{code: :too_large}]} = fill(String.duplicate("<w:tc/>", 600), 1_000)
  end

  test "14: line values count towards the budget" do
    # The platform cuts a line value at 500 bytes: 45 cells of it, on 1000 lines, pass 20 MB,
    # with fewer replacements and nodes than their bounds.
    {_, name, _} = repeat()
    cells = String.duplicate("<w:tc>#{D.p(name)}</w:tc>", 44)
    assert {:error, [%{code: :too_large}]} = fill(cells, 1_000, String.duplicate("a", 500))
  end

  test "14: an ordinary document of 1000 lines still fills" do
    static = String.duplicate("<w:tc><w:p>" <> D.run("cell") <> "</w:p></w:tc>", 8)
    assert {:ok, _} = fill(static, 1_000)
  end

  @tag timeout: 20_000
  test "13: very many relationships and a very long target are resolved in linear time" do
    # The random attribute keeps the entry under the compression ratio limit; it is dropped.
    rels =
      Enum.map_join(1..20_000, fn i ->
        D.relationship("r#{i}", "styles.xml", ~s(x="#{noise(32)}"))
      end)

    long = D.relationship("long", String.duplicate("a/", 200_000) <> "x")
    refs = Enum.map_join(1..20_000, fn _ -> ~s(<w:p r:id="r20000" w:x="#{noise(16)}"/>) end)

    bytes =
      upload(document(refs), %{"word/_rels/document.xml.rels" => D.rels(rels <> long)})

    assert {:ok, _} = FormTemplate.check("z2", bytes)
  end
end
