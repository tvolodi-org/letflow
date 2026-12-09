defmodule Letflow.Documents.FormTemplate.Fields do
  @moduledoc """
  The list of names a company may type into its copy of an official form template
  (BP-PLATFORM-41, T-4258): the field picker of the print-template editor.

  Pure and tenant-free: the NAMES come only from `Keys.for_form/1`, the same source
  `Check.run/2` uses, so the list cannot drift from what the upload accepts. The captions are
  platform text (the shipped layout and message catalog), never tenant data. `tenant.logo` is
  left out: the filler always prints it blank, so listing it would promise a logo that never
  prints. The vocabulary itself is not widened here.
  """
  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.FormTemplate.Keys

  @company ["org_name", "org_bin"]

  @doc "The picker groups of a shipped form, or `:error` for an unknown form."
  @spec catalog(term()) :: {:ok, map()} | :error
  def catalog(form) do
    with {:ok, keys} <- Keys.for_form(form),
         {:ok, layout} <- FormPrint.layout(form) do
      captions = captions(layout, keys)
      messages = FormPrint.catalog()

      data = Enum.reject(keys.data, &(&1 == keys.logo))

      groups =
        [
          group(:company, nil, Enum.filter(data, &(&1 in @company)), :at_least_once, captions)
        ] ++
          [group(:document, nil, document_names(data, keys), :at_least_once, captions)] ++
          Enum.map(keys.tables, fn t ->
            group(:table, t.index, Enum.filter(data, &(&1 in t.lines)), :at_least_once, captions)
          end) ++
          Enum.map(keys.tables, fn t ->
            names = Enum.filter(data, &(&1 in Enum.map(t.totals, fn {n, _} -> n end)))
            group(:total, t.index, names, :at_least_once, captions)
          end) ++
          [
            group(
              :signature,
              nil,
              Enum.filter(data, &String.starts_with?(&1, "sig.")),
              :at_least_once,
              captions
            ),
            legal_group(keys, messages)
          ]

      {:ok, %{form: form, groups: Enum.reject(groups, &(&1.entries == []))}}
    end
  end

  defp document_names(data, keys) do
    table_names =
      Enum.flat_map(keys.tables, fn t -> t.lines ++ Enum.map(t.totals, &elem(&1, 0)) end)

    Enum.reject(data, fn n ->
      n in @company or n in table_names or String.starts_with?(n, "sig.")
    end)
  end

  defp group(kind, table, names, required, captions) do
    %{
      group: kind,
      table: table,
      entries:
        Enum.map(names, fn n ->
          %{
            name: n,
            placeholder: "{{" <> n <> "}}",
            caption: Map.get(captions, n),
            required: required
          }
        end)
    }
  end

  defp legal_group(keys, messages) do
    %{
      group: :legal,
      table: nil,
      entries:
        Enum.map(keys.legal, fn n ->
          %{
            name: n,
            placeholder: "{{" <> n <> "}}",
            caption: legal_caption(Map.get(keys.sources, n), messages),
            required: :once
          }
        end)
    }
  end

  defp legal_caption({:catalog, id}, messages), do: caption_of(id, messages)
  defp legal_caption({:text, s}, _) when is_binary(s), do: %{ru: s, kk: s}
  defp legal_caption(_, _), do: nil

  defp caption_of(id, messages) do
    case Map.get(messages, id) do
      %{"ru" => ru, "kk" => kk} when is_binary(ru) and is_binary(kk) -> %{ru: ru, kk: kk}
      _ -> nil
    end
  end

  # name => caption of the data names, from the block labels of the layout.
  defp captions(layout, keys) do
    messages = FormPrint.catalog()
    cap = &caption_of(&1, messages)

    Enum.reduce(layout["blocks"], %{}, fn b, acc -> block_captions(b, acc, cap) end)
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
    tables = Enum.filter(layout["blocks"], &(&1["type"] == "table"))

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
