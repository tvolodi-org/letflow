defmodule Letflow.Documents.FormTemplate.Keys do
  @moduledoc """
  Closed placeholder vocabulary derived from the shipped FormPrint layouts.
  Group headings, signature captions, stamps and repeated catalog text are locked
  too: a company never has to type a legal word (0089 D1, tightening D2 in T-1981).
  Boxed fields, annex lines and signature tables use the same names as their
  plain counterparts; presentation does not change the legal vocabulary.
  Each block owns its names and every legal name records its catalog or literal
  source. Adjacent span leaves share the first column's heading name; totals
  require one data name for each summed or marked column (S2).
  """
  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.FormTemplate.Facts
  alias Letflow.Documents.ShippedTemplate
  alias Letflow.Modules.Catalog

  # The languages a name can be asked in by suffix (`name.kk`, `name.ru`).
  @suffixes ["kk", "ru"]

  @type t :: %__MODULE__{}

  defstruct legal: [],
            data: [],
            tables: [],
            signatures: [],
            extra: [],
            employee: [],
            older: [],
            sentences: [],
            blocks: [],
            sources: %{},
            logo: "tenant.logo"

  def for_form(form) do
    if ShippedTemplate.form?(form), do: {:ok, shipped_keys(form)}, else: layout_keys(form)
  end

  # A shipped Word template (T-5358) has no layout: its names are the ones its module's print
  # builder says it supplies (`:fields` print an empty line when unset, `:signatures` are
  # `sig.<key>.<part>`). It has no `legal.*` name: its wording is the file's own. `:sentences`
  # are the names that are a whole sentence, absent when the document does not carry it.
  defp shipped_keys(form) do
    names = Catalog.print_names(form)
    signatures = Map.get(names, :signatures, [])

    data =
      Map.get(names, :fields, []) ++
        for %{"key" => key, "parts" => parts} <- signatures,
            part <- parts,
            do: "sig.#{key}." <> part

    keys = %__MODULE__{
      data: data,
      signatures: signatures,
      sentences: Map.get(names, :sentences, [])
    }

    struct!(keys, Facts.for_form(form, data))
  end

  defp layout_keys(form) do
    with {:ok, layout} <- FormPrint.layout(form) do
      {keys, _seen} =
        Enum.reduce(FormPrint.all_blocks(layout), {%__MODULE__{}, %{}}, fn b, {before, seen} ->
          {after_keys, seen} = block(b, {before, seen})
          legal = after_keys.legal -- before.legal
          data = after_keys.data -- before.data
          sources = sources(b, legal, after_keys)

          {%{
             after_keys
             | blocks: before.blocks ++ [%{legal: legal, data: data}],
               sources: Map.merge(before.sources, sources)
           }, seen}
        end)

      {:ok, struct!(keys, Facts.for_form(form, keys.data))}
    end
  end

  @doc "The language suffixes every name is also offered with."
  @spec suffixes() :: [String.t()]
  def suffixes, do: @suffixes

  @doc "Every name the filler has a value for: the form's names, plain and per language."
  @spec known(t()) :: MapSet.t(String.t())
  def known(%__MODULE__{} = keys) do
    plain = keys.legal ++ keys.data ++ keys.extra ++ keys.older
    suffixed = for name <- plain, code <- @suffixes, do: name <> "." <> code
    MapSet.new([keys.logo | plain] ++ suffixed)
  end

  @doc """
  The languages the form supports: the languages its own catalog texts exist in
  (`FormPrint.languages/3`). `opts` carries the `:catalog` seam; `:error` when the form is not a
  shipped one.
  """
  @spec languages(String.t(), keyword(), map()) :: {:ok, [String.t()]} | :error
  def languages(form, opts, data) do
    if ShippedTemplate.form?(form),
      do: {:ok, ShippedTemplate.languages()},
      else: layout_languages(form, opts, data)
  end

  defp layout_languages(form, opts, data) do
    catalog = Keyword.get(opts, :catalog, FormPrint.catalog())

    case FormPrint.layout(form) do
      {:ok, layout} -> {:ok, FormPrint.languages(layout, catalog, data)}
      :error -> :error
    end
  end

  defp block(%{"type" => type, "label" => label}, {keys, seen})
       when type in ["text", "title", "proxy", "annex_line"] do
    n = Map.get(seen, label, 0) + 1
    suffix = label |> String.split(".", parts: 2) |> List.last()
    name = "legal." <> suffix <> if(n == 1, do: "", else: ".#{n}")
    {%{keys | legal: keys.legal ++ [name]}, Map.put(seen, label, n)}
  end

  defp block(%{"type" => "field", "key" => key}, {keys, seen}),
    do: {%{keys | legal: keys.legal ++ ["legal.label." <> key], data: keys.data ++ [key]}, seen}

  defp block(%{"type" => "page_break"}, acc), do: acc

  # The GRID block (T-4415): its columns are data, so it owns no placeholder name. A copy of a
  # template with a grid therefore carries the fixed parts of the form only; the grid itself is
  # rendered by the platform.
  defp block(%{"type" => "grid"}, acc), do: acc

  defp block(%{"type" => "boxed_pairs", "cells" => cells}, acc) do
    Enum.reduce(cells, acc, fn cell, acc -> block(Map.put(cell, "type", "field"), acc) end)
  end

  defp block(%{"type" => type, "key" => key, "parts" => parts} = b, {keys, seen})
       when type in ["signature", "signature_table"] do
    legal =
      ["legal.sig." <> key] ++
        Enum.map(parts, &("legal.cap.#{key}." <> &1)) ++
        if(b["stamp"], do: ["legal.stamp." <> key], else: [])

    {%{
       keys
       | legal: keys.legal ++ legal,
         data: keys.data ++ Enum.map(parts, &("sig.#{key}." <> &1)),
         signatures: keys.signatures ++ [b]
     }, seen}
  end

  defp block(%{"type" => "table", "columns" => cols, "rows" => rows} = b, {keys, seen}) do
    t = length(keys.tables) + 1
    lines = Enum.map(cols, &(rows <> "." <> &1["key"]))

    headings =
      cols
      |> Enum.with_index()
      |> Enum.chunk_by(fn {c, i} ->
        path = (c["groups"] || List.wrap(c["group"])) ++ [c["label"]]
        if c["span"] == true, do: {:leaf_span, path}, else: {:leaf, i}
      end)
      |> Enum.map(fn chunk ->
        {_, i} = hd(chunk)
        {"legal.col.#{t}.#{i + 1}", i}
      end)

    numbers = for n <- 1..length(cols), do: {"legal.colno.#{t}.#{n}", n - 1}

    groups =
      cols
      |> Enum.with_index()
      |> Enum.flat_map(fn {c, start} ->
        path = c["groups"] || List.wrap(c["group"])

        path
        |> Enum.with_index(1)
        |> Enum.map(fn {_, level} -> {Enum.take(path, level), start} end)
      end)
      |> Enum.uniq_by(&elem(&1, 0))
      |> Enum.with_index(1)
      |> Enum.map(fn {{path, start}, g} ->
        %{name: "legal.group.#{t}.#{g}", start: start, path: path}
      end)

    group_headings = Enum.map(groups, &{&1.name, &1.start})

    total = if b["totals"], do: "legal.total.#{t}", else: nil

    totals =
      if b["totals"],
        do:
          cols
          |> Enum.with_index()
          |> Enum.filter(fn {c, _} ->
            c["key"] in ((b["totals"]["sum"] || []) ++
                           (b["totals"]["mark"] || []) ++ (b["totals"]["sum_or_mark"] || []))
          end)
          |> Enum.map(fn {c, i} -> {"total.#{t}.#{c["key"]}", i} end),
        else: []

    legal =
      Enum.map(headings ++ numbers ++ group_headings, &elem(&1, 0)) ++
        if(total, do: [total], else: [])

    table = %{
      index: t,
      lines: lines,
      headings: headings ++ numbers ++ group_headings,
      groups: groups,
      total: total,
      totals: totals,
      columns: cols
    }

    {%{
       keys
       | legal: keys.legal ++ legal,
         data: keys.data ++ lines ++ Enum.map(totals, &elem(&1, 0)),
         tables: keys.tables ++ [table]
     }, seen}
  end

  defp sources(%{"type" => "page_break"}, _, _), do: %{}

  defp sources(%{"type" => "grid"}, _, _), do: %{}

  defp sources(%{"type" => "boxed_pairs", "cells" => cells}, names, _) do
    Map.new(Enum.zip(names, cells), fn {name, c} -> {name, {:catalog, c["label"]}} end)
  end

  defp sources(%{"type" => type} = b, names, _) when type in ["signature", "signature_table"] do
    refs = [b["label"]] ++ Enum.map(b["parts"], &("cap." <> &1)) ++ List.wrap(b["stamp"])
    Map.new(Enum.zip(names, refs), fn {name, ref} -> {name, {:catalog, ref}} end)
  end

  defp sources(%{"type" => "table"} = b, _, keys) do
    t = List.last(keys.tables)

    Map.new(t.headings, fn {name, i} ->
      col = Enum.at(t.columns, i)

      source =
        cond do
          String.starts_with?(name, "legal.colno.") ->
            {:text, to_string(col["no"] || i + 1)}

          String.starts_with?(name, "legal.group.") ->
            group = Enum.find(t.groups, &(&1.name == name))
            {:catalog, List.last(group.path)}

          col["label"] ->
            {:catalog, col["label"]}

          true ->
            {:text, ""}
        end

      {name, source}
    end)
    |> Map.merge(if(t.total, do: %{t.total => {:catalog, b["totals"]["label"]}}, else: %{}))
  end

  defp sources(b, [name], _), do: %{name => {:catalog, b["label"]}}
end
