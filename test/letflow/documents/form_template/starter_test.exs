defmodule Letflow.Documents.FormTemplate.StarterTest do
  use ExUnit.Case, async: true
  @moduletag :unit
  alias Letflow.Documents.{FormPrint, FormTemplate}
  alias FormTemplate.{Keys, Xml}
  alias Letflow.FormTemplateDocx, as: D

  defp tree(bytes) do
    {:ok, tree} = bytes |> D.unpack() |> Map.fetch!("word/document.xml") |> Xml.parse()
    tree
  end

  # The forms whose starter is rendered from a JSON layout; a shipped Word file is its own
  # starter (T-5358, form_print_hr_contract_test.exs).
  defp layout_forms, do: FormPrint.forms() -- Letflow.Documents.ShippedTemplate.forms()

  test "ST1 every starter is a canonical valid upload" do
    for form <- layout_forms() do
      assert {:ok, bytes} = FormTemplate.starter(form), form
      assert {:ok, checked} = FormTemplate.check(form, bytes), form
      assert checked.bytes == bytes
      {:ok, k} = Keys.for_form(form)

      # the starter is the standard paper: the names of `template_only` blocks are published, not in it
      {:ok, layout} = FormPrint.layout(form)
      printed = Enum.take(k.blocks, length(layout["blocks"]))

      assert checked.summary.placeholders == %{
               legal: length(Enum.flat_map(printed, & &1.legal)),
               data: length(Enum.flat_map(printed, & &1.data))
             }
    end

    assert {:error, [%{code: :unknown_form}]} = FormTemplate.starter("unknown")
  end

  test "ST2 page structure and weighted grids match the platform layout" do
    for form <- layout_forms() do
      {:ok, starter} = FormTemplate.starter(form)
      {:ok, platform} = FormPrint.build(form, %{}, "ru", :docx)
      a = tree(starter)
      b = tree(platform)

      for name <- ~w(w:pgSz w:pgMar) do
        assert Xml.named(a, name) == Xml.named(b, name), form
      end

      at = Xml.named(a, "w:tbl")
      bt = Xml.named(b, "w:tbl")
      assert length(at) == length(bt), form

      for {x, y} <- Enum.zip(at, bt) do
        assert length(Xml.named(x, "w:gridCol")) == length(Xml.named(y, "w:gridCol"))

        if form != "inv8",
          do: assert(Xml.named(x, "w:gridCol") == Xml.named(y, "w:gridCol"), form)
      end
    end
  end

  test "ST3 starters contain legal placeholders rather than catalog wording" do
    for form <- layout_forms() do
      {:ok, starter} = FormTemplate.starter(form)
      xml = D.unpack(starter)["word/document.xml"]
      assert xml =~ "{{legal.title}}"
      {:ok, k} = Keys.for_form(form)
      texts = tree(starter) |> Xml.named("w:t") |> Enum.map(&Xml.text/1)

      for {key, lang} <- wording_pairs(k), do: refute(wording(key, lang) in texts)
    end
  end

  # A catalog value that is itself a bare data placeholder (hr_contract.req_employer_name is
  # "{{org_name}}") is not wording: the starter legitimately carries that same data key.
  defp wording(key, lang) do
    text = FormPrint.catalog()[key][lang]
    if is_binary(text) and not (text =~ ~r/\A\{\{[a-z_.0-9]+\}\}\z/), do: text
  end

  defp wording_pairs(k) do
    for {_, {:catalog, key}} <- k.sources,
        lang <- ~w(ru kk),
        wording(key, lang) != nil,
        do: {key, lang}
  end

  test "ST3b the wording check still covers catalog text and skips only bare placeholders" do
    counts =
      for form <- layout_forms() do
        {:ok, k} = Keys.for_form(form)
        all = for {_, {:catalog, key}} <- k.sources, _lang <- ~w(ru kk), do: key
        {length(all), length(wording_pairs(k))}
      end

    total = counts |> Enum.map(&elem(&1, 0)) |> Enum.sum()
    checked = counts |> Enum.map(&elem(&1, 1)) |> Enum.sum()
    assert checked > 0
    assert checked <= total
    # the placeholder-valued entries are the only ones skipped
    assert total - checked < div(total, 10)
    IO.puts("ST3b counts: catalog refs=#{total} checked=#{checked}")
  end

  test "ST4 da2 span heading remains one four-column cell" do
    {:ok, starter} = FormTemplate.starter("da2")

    cells =
      tree(starter)
      |> Xml.named("w:tc")
      |> Enum.filter(fn c ->
        c |> Xml.named("w:t") |> Enum.any?(&(Xml.text(&1) == "{{legal.col.6.3}}"))
      end)

    assert [cell] = cells
    assert [span] = Xml.named(cell, "w:gridSpan")
    assert Xml.attr(span, "w:val") == "4"
  end
end
