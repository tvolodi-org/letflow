defmodule Letflow.Documents.FormTemplate.Filler do
  @moduledoc """
  Fills only the tree returned by the full S1 verification, never reparsing input.
  Values become text children; Package.write/1 escapes them once through Saxy,
  rather than also using Docx.escape/1 (0089 D2 would double-escape).
  Empty fields/signatures use Pdf.blank/0; empty table/total cells stay empty to
  match the platform DOCX, a second deliberate deviation from 0089 D2.

  The template is the company's own (owner direction of 27 Dec 2026): a name may stand any
  number of times, in the body, a header or a footer; a name the form does not know prints
  blank. The company's own constants (`opts[:constants]`, `TemplateConstants.for_print/1`) win
  over the system value of their name where their cell is set (T-5365).
  Every name is also offered as `name.kk` and `name.ru`, the value in that language:
  the platform's wording comes from the catalog, and the data from `opts[:localize]`, a
  function `lang -> data` of the same source that built `data` (without it, `data` serves
  every language). A table row holding line names of a repeat is copied once per line.
  """
  alias Letflow.Documents.{FormPrint, FormTemplate, ShippedTemplate}
  alias Letflow.Documents.FormTemplate.{Check, Keys, Package, Xml}
  @placeholder ~r/\{\{([a-z0-9_.]{1,64})\}\}/
  # The bound of one filled document, in placeholders replaced (repeat rows counted per line):
  # a safety bound of the output, like the size limits of the upload. The size of the output
  # itself is bounded by `filled_bytes` and `filled_nodes` of `FormTemplate.limits/0`: a repeated
  # row is copied whole, static cells and all, once per line.
  @max_replacements 50_000

  def fill(form, parts, keys, data, lang, opts) do
    layout = if ShippedTemplate.form?(form), do: nil, else: elem(FormPrint.layout(form), 1)
    catalog = Keyword.get(opts, :catalog, FormPrint.catalog())
    base = values(layout, keys, data, lang, catalog)
    used = parts |> Check.names() |> MapSet.new(&elem(&1, 0))

    localized =
      for code <- Keys.suffixes(),
          Enum.any?(used, &String.ends_with?(&1, "." <> code)) do
        localize = Keyword.get(opts, :localize)
        own = if localize, do: localize.(code), else: data
        # The values the data holds in this language only (`CompanyFacts`): a language without
        # its own value keeps the single one.
        own = Map.merge(own, get_in(own, ["localized", code]) || %{})
        {code, values(layout, keys, own, code, catalog)}
      end

    all =
      Enum.reduce(localized, base.all, fn {code, v}, acc ->
        Map.merge(suffixed(v.all, code), acc)
      end)
      |> with_constants(Keyword.get(opts, :constants, %{}), lang)

    rows =
      Enum.reduce(localized, base.rows, fn {code, v}, acc ->
        Map.merge(acc, v.rows, fn _key, mine, theirs ->
          merge_lines(mine, Enum.map(theirs, &suffixed(&1, code)))
        end)
      end)

    line_names =
      for t <- keys.tables, name <- t.lines, suffix <- [""] ++ Keys.suffixes(), into: %{} do
        {if(suffix == "", do: name, else: name <> "." <> suffix), rows_key(name)}
      end

    filled = Enum.filter(Map.keys(parts), &Check.filled_part?/1)

    # The second bound runs only after the first, which bounds the work of measuring.
    if Enum.sum(Enum.map(filled, &cost(parts[&1], line_names, rows))) > @max_replacements or
         too_big?(Enum.map(filled, &parts[&1]), line_names, rows, all) do
      FormTemplate.error(:too_large)
    else
      judged = judged(form, keys, all)

      parts =
        Enum.reduce(filled, parts, fn name, acc ->
          Map.update!(
            acc,
            name,
            &(&1 |> prune(judged, line_names) |> expand(line_names, rows, all))
          )
        end)

      tree = Map.fetch!(parts, "word/document.xml")

      tree =
        Enum.reduce(notices(base, localized, used), tree, fn text, acc -> notice(acc, text) end)

      Package.write(Map.put(parts, "word/document.xml", tree))
    end
  end

  # The company's constants (T-5365) replace the system value of their name, only where a cell is
  # set: `{{x}}` takes the plain value, then the value in the print's language; `{{x.kk}}` takes
  # the Kazakh cell, then the plain value. A name no constant sets keeps the system value.
  defp with_constants(all, constants, lang) do
    Enum.reduce(constants, all, fn {name, cells}, acc ->
      acc = put_set(acc, name, cells["value"] || cells["value_" <> lang])

      Enum.reduce(Keys.suffixes(), acc, fn code, acc ->
        put_set(acc, name <> "." <> code, cells["value_" <> code] || cells["value"])
      end)
    end)
  end

  defp put_set(values, _name, nil), do: values
  defp put_set(values, name, value), do: Map.put(values, name, value)

  # A shipped Word template (T-5358) has no layout: its fields and signatures come from the data
  # of the module, and it carries its own wording, so no draft notice.
  defp values(nil, keys, data, _lang, _catalog) do
    fields =
      Map.new(keys.data, fn name ->
        {name, blank_line(FormPrint.field_value(data, data_key(name)))}
      end)

    all = fields |> Map.merge(extra(keys, data)) |> Map.put(keys.logo, "")
    %{all: all, rows: %{}, notice: nil}
  end

  # The values of one language: every single name, and the lines of each repeat.
  defp values(layout, keys, data, lang, catalog) do
    values = FormPrint.template_data(layout, data, lang, catalog)

    legal =
      Map.new(keys.sources, fn {name, source} ->
        {name,
         case source do
           {:text, s} ->
             s

           # The wording of a clause names the facts of the one document it is printed for
           # (`{{position}}`), so the copy states the same facts in the same places as the
           # platform's print (REQ-960 slice 1): the same function fills them.
           {:catalog, key} ->
             FormPrint.fill_placeholders(FormPrint.catalog_text(catalog, key, lang), data)
         end}
      end)
      # A block the data leaves out carries no wording in the copy either: a clause that states a
      # term or a probation prints only for a contract that carries the fact (REQ-960 slice 1).
      |> Map.merge(Map.new(hidden_legal(layout, keys, data), &{&1, ""}))

    fields = Map.new(values.fields, fn {k, v} -> {k, blank_line(v)} end)

    all = legal |> Map.merge(fields) |> Map.merge(extra(keys, data)) |> Map.put(keys.logo, "")

    {all, rows} =
      Enum.zip(keys.tables, values.tables)
      |> Enum.reduce({all, %{}}, fn {t, v}, {all, rows} ->
        all =
          Enum.reduce(t.totals, all, fn {name, i}, a ->
            Map.put(a, name, v.total[Enum.at(t.columns, i)["key"]])
          end)

        lines =
          for row <- v.rows do
            Map.new(Enum.zip(t.lines, t.columns), fn {name, c} -> {name, row[c["key"]]} end)
          end

        # Two tables of a layout may split the columns of the same rows (ДА-1, ДА-2).
        rows =
          Map.update(rows, rows_key(hd(t.lines)), lines, &merge_lines(&1, lines))

        {all, rows}
      end)

    %{all: all, rows: rows, notice: values.notice}
  end

  defp blank_line(""), do: FormPrint.Pdf.blank()
  defp blank_line(value), do: value

  # The facts beside the layout (`FormTemplate.Facts`): empty when the data holds none.
  defp extra(keys, data) do
    Map.new(keys.extra ++ keys.older, fn name ->
      value = data[name]
      {name, if(is_binary(value), do: value, else: "")}
    end)
  end

  # `sig.employer.name` is the value of `employer`, `sig.employer.position` of
  # `employer_position`, as in a layout's signature block.
  defp data_key("sig." <> rest) do
    case String.split(rest, ".") do
      [key, "name"] -> key
      [key, part] -> Enum.join([key, part], "_")
    end
  end

  defp data_key(name), do: name

  # -- the empty paragraph rule (T-5358, design "templates for all documents") ----------------

  # A paragraph that holds only names, all of them empty (`judged/3`), is left out; one with any
  # text of its own stays, as do a paragraph with a picture, a break or a section. A cell, header,
  # footer and text box keep their last paragraph. A repeated row is judged per line, in `expand`,
  # so it is left alone here (`line_names`).
  # What the empty paragraph rule reads. The blank of an unset field is a line to fill in by hand,
  # so it is not empty. In a shipped Word file (T-5358) a whole-sentence name (`keys.sentences`)
  # that the document does not carry has no such line: it counts as empty. The other forms keep
  # their logo line; only an absent sentence or a "" value goes.
  defp judged(form, keys, values) do
    cond do
      ShippedTemplate.form?(form) -> absent_sentences(keys.sentences, values)
      keys -> Map.put(values, keys.logo, keys.logo)
      true -> values
    end
  end

  defp absent_sentences(sentences, values) do
    blank = FormPrint.Pdf.blank()

    sentences
    |> Enum.flat_map(fn name -> [name | Enum.map(Keys.suffixes(), &(name <> "." <> &1))] end)
    |> Enum.reduce(values, fn name, acc ->
      if acc[name] == blank, do: Map.put(acc, name, ""), else: acc
    end)
  end

  defp prune({"w:tr", _, _} = row, values, line_names) do
    if row_repeats(row, line_names) == [],
      do: prune_children(row, values, line_names),
      else: row
  end

  defp prune({_, _, _} = node, values, line_names), do: prune_children(node, values, line_names)
  defp prune(text, _values, _line_names), do: text

  defp prune_children({name, attrs, children}, values, line_names) do
    flagged =
      Enum.map(children, fn
        {"w:p", _, _} = p -> {p, empty_paragraph?(p, values)}
        other -> {other, false}
      end)

    kept = for {child, false} <- flagged, do: child
    dropped = for {child, true} <- flagged, do: child

    kept =
      if dropped != [] and name in ["w:tc", "w:hdr", "w:ftr", "w:txbxContent", "w:body"] and
           not ends_with_paragraph?(kept),
         do: restore_last(flagged),
         else: kept

    {name, attrs, Enum.map(kept, &prune(&1, values, line_names))}
  end

  # The children without the empty paragraphs, the last of those kept at its own place.
  defp restore_last(flagged) do
    {_, last} =
      flagged
      |> Enum.with_index()
      |> Enum.filter(fn {{_, empty?}, _} -> empty? end)
      |> List.last()

    for {{child, empty?}, i} <- Enum.with_index(flagged), not empty? or i == last, do: child
  end

  # `w:sectPr` of the body and `w:tcPr` are not blocks; a block is a paragraph or a table.
  defp ends_with_paragraph?(children) do
    children
    |> Enum.filter(&(is_tuple(&1) and elem(&1, 0) in ["w:p", "w:tbl"]))
    |> List.last()
    |> case do
      {"w:p", _, _} -> true
      _ -> false
    end
  end

  @keeps ~w(w:drawing w:pict w:object w:br w:sectPr w:sym w:fldChar w:fldSimple w:instrText
            w:footnoteReference w:endnoteReference mc:AlternateContent)

  defp empty_paragraph?(paragraph, values) do
    nodes = Xml.nodes(paragraph)
    text = nodes |> Enum.filter(&(elem(&1, 0) == "w:t")) |> Enum.map_join(&Xml.text/1)
    names = @placeholder |> Regex.scan(text) |> Enum.map(&List.last/1)

    names != [] and String.trim(Regex.replace(@placeholder, text, "")) == "" and
      not Enum.any?(nodes, &(elem(&1, 0) in @keeps)) and
      Enum.all?(names, &(Map.get(values, &1) in [nil, ""]))
  end

  defp rows_key(line_name), do: line_name |> String.split(".") |> hd()

  # Line `i` of `b` joins line `i` of `a`; the lines of `a` all stay when `b` is shorter.
  defp merge_lines([], _), do: []
  defp merge_lines(a, []), do: a
  defp merge_lines([x | a], [y | b]), do: [Map.merge(x, y) | merge_lines(a, b)]

  defp suffixed(map, code), do: Map.new(map, fn {k, v} -> {k <> "." <> code, v} end)

  # The draft notice of the print language, and the Kazakh one when the template prints the
  # platform's Kazakh wording in a print of another language: a draft wording never prints
  # without its notice (0089 D2).
  defp notices(base, localized, used) do
    kk =
      if Enum.any?(used, &(String.starts_with?(&1, "legal.") and String.ends_with?(&1, ".kk"))),
        do: for({"kk", v} <- localized, do: v.notice),
        else: []

    Enum.uniq(Enum.reject([base.notice | kk], &is_nil/1))
  end

  # The names of the placeholders of the row's own cells (a nested table is its own rows).
  defp row_repeats(row, line_names) do
    row
    |> own_texts()
    |> Enum.flat_map(&Regex.scan(@placeholder, &1))
    |> Enum.flat_map(fn [_, name] -> List.wrap(Map.get(line_names, name)) end)
    |> Enum.uniq()
  end

  defp own_texts({"w:t", _, _} = node), do: [Xml.text(node)]
  defp own_texts({"w:tbl", _, _}), do: []
  defp own_texts({_, _, children}), do: Enum.flat_map(children, &own_texts/1)
  defp own_texts(_text), do: []

  defp line_count(repeats, rows),
    do: repeats |> Enum.map(&length(Map.get(rows, &1, []))) |> Enum.max()

  defp count(tree) do
    tree
    |> Xml.named("w:t")
    |> Enum.reduce(0, fn t, acc -> acc + length(Regex.scan(@placeholder, Xml.text(t))) end)
  end

  defp cost({"w:tr", _, children} = row, line_names, rows) do
    case row_repeats(row, line_names) do
      [] -> Enum.sum(Enum.map(children, &cost(&1, line_names, rows)))
      repeats -> count(row) * line_count(repeats, rows)
    end
  end

  defp cost({"w:t", _, _} = node, _, _), do: length(Regex.scan(@placeholder, Xml.text(node)))

  defp cost({_, _, children}, line_names, rows),
    do: Enum.sum(Enum.map(children, &cost(&1, line_names, rows)))

  defp cost(_text, _, _), do: 0

  # Whether the filled parts would pass the output budget, measured before anything is copied:
  # nodes, and the approximate XML bytes (names, attributes, static text and filled values).
  defp too_big?(trees, line_names, rows, all) do
    limits = FormTemplate.limits()

    Enum.reduce_while(trees, {0, 0}, fn tree, acc ->
      {nodes, bytes} = total = add(acc, size(tree, line_names, rows, all))

      if nodes > limits.filled_nodes or bytes > limits.filled_bytes,
        do: {:halt, :too_big},
        else: {:cont, total}
    end) == :too_big
  end

  defp size({"w:tr", _, children} = row, line_names, rows, all) do
    case row_repeats(row, line_names) do
      [] ->
        add(element_size(row), sum_sizes(children, line_names, rows, all))

      repeats ->
        {nodes, bytes} = static_size(row)
        names = row |> Xml.named("w:t") |> Enum.flat_map(&placeholders/1)
        count = line_count(repeats, rows)

        filled =
          for key <- repeats, line <- Map.get(rows, key, []), name <- names, reduce: 0 do
            acc -> acc + byte_size(Map.get(line, name) || "")
          end

        {nodes * count, bytes * count + filled + count * values_size(names, all)}
    end
  end

  defp size({"w:t", _, _} = node, _, _, all),
    do: add(static_size(node), {0, values_size(placeholders(node), all)})

  defp size({_, _, children} = node, line_names, rows, all),
    do: add(element_size(node), sum_sizes(children, line_names, rows, all))

  defp size(text, _, _, _), do: static_size(text)

  defp sum_sizes(children, line_names, rows, all),
    do: Enum.reduce(children, {0, 0}, &add(size(&1, line_names, rows, all), &2))

  defp static_size({_, _, children} = node),
    do: Enum.reduce(children, element_size(node), &add(static_size(&1), &2))

  defp static_size(text), do: {0, byte_size(text)}

  defp element_size({name, attrs, _}) do
    attributes = Enum.reduce(attrs, 0, fn {k, v}, n -> n + byte_size(k) + byte_size(v) + 4 end)
    {1, 2 * byte_size(name) + 5 + attributes}
  end

  defp add({a, b}, {c, d}), do: {a + c, b + d}

  defp placeholders(node),
    do: @placeholder |> Regex.scan(Xml.text(node)) |> Enum.map(fn [_, name] -> name end)

  defp values_size(names, values),
    do: Enum.reduce(names, 0, &(&2 + byte_size(Map.get(values, &1) || "")))

  defp expand({n, a, children}, line_names, rows, all) do
    children =
      Enum.flat_map(children, fn
        {"w:tr", _, _} = row ->
          case row_repeats(row, line_names) do
            [] ->
              [expand(row, line_names, rows, all)]

            repeats ->
              for i <- 0..(line_count(repeats, rows) - 1)//1 do
                line =
                  Enum.reduce(repeats, %{}, fn key, acc ->
                    Map.merge(acc, Enum.at(Map.get(rows, key, []), i) || %{})
                  end)

                values = Map.merge(all, line)
                row |> prune_children(judged(nil, nil, values), %{}) |> substitute(values)
              end
          end

        child when is_tuple(child) ->
          [expand(child, line_names, rows, all)]

        text ->
          [text]
      end)

    replace({n, a, children}, all)
  end

  defp substitute(tree, values), do: Xml.map(tree, &replace(&1, values))

  # A name with no value here (unknown to the form, or a line name outside its repeat) is blank.
  defp replace({"w:t", attrs, _children} = node, values) do
    text = Xml.text(node)

    if Regex.match?(@placeholder, text) do
      filled =
        Regex.replace(@placeholder, text, fn _, name -> Map.get(values, name) || "" end)

      {"w:t", List.keystore(attrs, "xml:space", 0, {"xml:space", "preserve"}), [filled]}
    else
      node
    end
  end

  defp replace(node, _), do: node

  # The legal names of the TEXT blocks the data leaves out: a text block with `hide_if` is left out, label
  # and all, when the data holds `true` under that key (a clause of the labour contract that
  # states a term or a probation, REQ-960 slice 1). The copy of the form carries every block, so
  # the wording of a block that is left out is filled with an empty text.
  defp hidden_legal(layout, keys, data) do
    layout["blocks"]
    |> Enum.zip(keys.blocks)
    |> Enum.flat_map(fn {block, names} ->
      if block["type"] == "text" and is_binary(block["hide_if"]) and
           data[block["hide_if"]] == true,
         do: names.legal,
         else: []
    end)
    |> MapSet.new()
  end

  defp notice(tree, text) do
    p = {"w:p", [], [{"w:r", [], [{"w:rPr", [], [{"w:i", [], []}]}, {"w:t", [], [text]}]}]}

    Xml.map(tree, fn
      {"w:body", a, children} ->
        {before, section} =
          Enum.split_while(children, fn c -> not (is_tuple(c) and elem(c, 0) == "w:sectPr") end)

        {"w:body", a, before ++ [p] ++ section}

      node ->
        node
    end)
  end
end
