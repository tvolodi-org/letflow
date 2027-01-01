defmodule Letflow.Documents.FormTemplate.Fields do
  @moduledoc """
  The list of names a company may type into its copy of an official form template
  (BP-PLATFORM-41, T-4258): the field picker of the print-template editor. Each name comes with
  its `.kk` and `.ru` forms (owner direction of 27 Dec 2026).

  Pure and tenant-free: the NAMES come only from `Keys.for_form/1`, the same source the upload
  warns by, so the list cannot drift. The captions are platform text (the shipped layout and
  message catalog), never tenant data. `tenant.logo` is left out: the filler always prints it
  blank, so listing it would promise a logo that never prints.
  """
  alias Letflow.Documents.CompanyFacts
  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.FormTemplate.Keys
  alias Letflow.Documents.ShippedTemplate

  @company ["org_name", "org_bin"]

  @doc "The picker groups of a shipped form, or `:error` for an unknown form."
  @spec catalog(term()) :: {:ok, map()} | :error
  def catalog(form) do
    with {:ok, keys} <- Keys.for_form(form),
         {:ok, layout} <- layout(form) do
      messages = FormPrint.catalog()

      # A shipped Word template has no layout blocks to take a label from: its data names are
      # captioned by the catalog, like the facts beside a layout.
      named = if ShippedTemplate.form?(form), do: keys.data ++ keys.extra, else: keys.extra

      captions =
        Map.merge(
          captions(layout, keys),
          Map.new(named, &{&1, caption_of("template_name." <> &1, messages)})
        )

      data = Enum.reject(keys.data, &(&1 == keys.logo))
      listed = data ++ keys.extra
      company = Enum.filter(listed, &(&1 in @company or &1 in CompanyFacts.names()))
      employee = Enum.filter(keys.employee, &(&1 in listed))

      groups =
        [
          group(:company, nil, company, captions),
          group(:employee, nil, employee, captions),
          group(:document, nil, document_names(listed, company ++ employee, keys), captions),
          group(:signature, nil, Enum.filter(data, &String.starts_with?(&1, "sig.")), captions)
        ] ++
          Enum.map(keys.tables, fn t ->
            group(:table, t.index, Enum.filter(data, &(&1 in t.lines)), captions)
          end) ++
          Enum.map(keys.tables, fn t ->
            names = Enum.filter(data, &(&1 in Enum.map(t.totals, fn {n, _} -> n end)))
            group(:total, t.index, names, captions)
          end) ++
          [legal_group(keys, messages)]

      {:ok, %{form: form, groups: Enum.reject(groups, &(&1.entries == []))}}
    end
  end

  defp layout(form) do
    if ShippedTemplate.form?(form),
      do: {:ok, %{"blocks" => []}},
      else: FormPrint.layout(form)
  end

  # The names of the form that no other group holds.
  defp document_names(listed, grouped, keys) do
    table_names =
      Enum.flat_map(keys.tables, fn t -> t.lines ++ Enum.map(t.totals, &elem(&1, 0)) end)

    Enum.reject(listed, fn n ->
      n in grouped or n in table_names or String.starts_with?(n, "sig.")
    end)
  end

  defp group(kind, table, names, captions) do
    %{
      group: kind,
      table: table,
      entries: Enum.map(names, &entry(&1, Map.get(captions, &1)))
    }
  end

  defp legal_group(keys, messages) do
    %{
      group: :legal,
      table: nil,
      entries:
        Enum.map(keys.legal, &entry(&1, legal_caption(Map.get(keys.sources, &1), messages)))
    }
  end

  defp entry(name, caption) do
    %{
      name: name,
      placeholder: placeholder(name),
      localized: Enum.map(Keys.suffixes(), &placeholder(name <> "." <> &1)),
      caption: caption
    }
  end

  defp placeholder(name), do: "{{" <> name <> "}}"

  defp legal_caption({:catalog, id}, messages), do: caption_of(id, messages)
  defp legal_caption({:text, s}, _) when is_binary(s), do: %{ru: s, kk: s}
  defp legal_caption(_, _), do: nil

  defp caption_of(id, messages) do
    case Map.get(messages, id) do
      %{"ru" => ru, "kk" => kk} = text when is_binary(ru) and is_binary(kk) ->
        case text["en"] do
          en when is_binary(en) -> %{ru: ru, kk: kk, en: en}
          _ -> %{ru: ru, kk: kk}
        end

      _ ->
        nil
    end
  end

  # name => caption of the data names, from the block labels of the layout.
  defp captions(layout, keys) do
    messages = FormPrint.catalog()
    cap = &caption_of(&1, messages)

    layout
    |> FormPrint.all_blocks()
    |> Enum.reduce(%{}, fn b, acc -> block_captions(b, acc, cap) end)
    |> Map.merge(table_captions(layout, keys, cap))
  end

  defp block_captions(%{"type" => "field", "key" => k, "label" => l}, acc, cap),
    do: Map.put(acc, k, cap.(l))

  defp block_captions(%{"type" => "boxed_pairs", "cells" => cells}, acc, cap),
    do:
      Enum.reduce(cells, acc, fn c, a ->
        if c["key"], do: Map.put(a, c["key"], cap.(c["label"])), else: a
      end)

  defp block_captions(%{"type" => t, "key" => k, "parts" => parts, "label" => l}, acc, cap)
       when t in ["signature", "signature_table"],
       do: Enum.reduce(parts, acc, fn p, a -> Map.put(a, "sig.#{k}." <> p, cap.(l)) end)

  defp block_captions(_, acc, _), do: acc

  defp table_captions(layout, keys, cap) do
    tables = Enum.filter(FormPrint.all_blocks(layout), &(&1["type"] == "table"))

    keys.tables
    |> Enum.zip(tables)
    |> Enum.flat_map(fn {t, b} ->
      Enum.flat_map(b["columns"], fn c ->
        label = c["label"] && cap.(c["label"])
        [{b["rows"] <> "." <> c["key"], label}, {"total.#{t.index}.#{c["key"]}", label}]
      end)
    end)
    |> Map.new()
  end
end
