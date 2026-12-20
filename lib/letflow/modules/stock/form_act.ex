defmodule Letflow.Modules.Stock.FormAct do
  @moduledoc """
  T-4733 (the stock slice of the consistency scan T-4710): the data of the three stock acts
  (transfer, hand over, return) for the platform print engine `Letflow.Documents.FormPrint`. Pure:
  the ISSUED version content and the names in, the data map of one act out. The layout and the
  wording are in `priv/print_forms/stock_act_<kind>.json` and `priv/print_forms/messages.json`,
  not here.

  The projection is the one of the old code-built act (`document_print.ex`, gone since T-4733): the
  number label, the issued and the event time with the zone offset, both sides' organisation,
  place and responsible person, the stored decimal quantity of every line and the two signer rows
  print the same text as before. An id that no longer resolves prints the `unknown_*` words of its
  kind, never the raw id; an absent id prints as empty text.

  The wording of the act is a machine draft (the Russian and the Kazakh one are for the native
  check, UAT), so a kk print carries the catalog's draft notice. The act keeps three languages,
  ru, kk and en (REQ-737 AC1-AC3).
  """

  alias Letflow.Documents.FormPrint
  alias Letflow.Modules.Stock.CountPaperwork
  alias Letflow.Modules.Stock.Documents.Kinds

  @kinds ~w(transfer hand_over return)

  @type lang :: :ru | :kk | :en

  @doc "The kinds of the act."
  @spec kinds() :: [String.t()]
  def kinds, do: @kinds

  @doc "The id of the shipped form of an act."
  @spec form(String.t()) :: String.t()
  def form(kind) when kind in @kinds, do: "stock_act_" <> kind

  @doc """
  The data of one act for `Letflow.Documents.FormPrint`: the fields of the head, the three rows of
  the sides, the lines and the two signer rows. `lang` is the language of the print.
  """
  @spec data(map(), map(), String.t(), lang()) :: map()
  def data(issued, names, kind, lang) when kind in @kinds and lang in [:ru, :kk, :en] do
    content = Map.get(issued, :content, %{})
    header = map(content["header"])
    {from, to} = Kinds.sides(Kinds.get(kind), header)
    note = CountPaperwork.text(header["note"])

    %{
      "number" => CountPaperwork.text(issued[:number_label]),
      "version" => CountPaperwork.text(issued[:version_no]),
      "issued_at" => CountPaperwork.print_time(issued[:issued_at], names, :issued_at, lang),
      "event_time" => CountPaperwork.print_time(header["event_time"], names, :event_time, lang),
      "note" => note,
      "hide_note" => note == "",
      "sides" => side_rows(from, to, names, lang),
      "lines" => line_rows(content, names, lang),
      "signers" => signer_rows(from, to, names, lang)
    }
  end

  # -- the sides ----------------------------------------------------------------------------------

  defp side_rows(from, to, names, lang) do
    for {key, getter} <- [
          {:org_unit, &unit_cell(&1, :org_units, "stock_act.unknown_org_unit", names, lang)},
          {:location, &unit_cell(&1, :locations, "stock_act.unknown_location", names, lang)},
          {:responsible, &person_cell(&1, names, lang)}
        ] do
      %{
        "what" => label("stock_act." <> Atom.to_string(key), lang),
        "from" => getter.(side_value(from, key)),
        "to" => getter.(side_value(to, key))
      }
    end
  end

  defp side_value(%{} = side, key), do: Map.get(side, key)
  defp side_value(_, _), do: nil

  defp unit_cell(id, group, unknown, names, lang) do
    names
    |> lookup(group, id)
    |> CountPaperwork.unit_text()
    |> or_unknown(id, label(unknown, lang))
  end

  defp person_cell(id, names, lang) do
    emp = lookup(names, :employees, id) || %{}

    [emp[:full_name], emp[:code]]
    |> joined()
    |> or_unknown(id, label("stock_act.unknown_employee", lang))
  end

  # -- the lines ----------------------------------------------------------------------------------

  defp line_rows(content, names, lang) do
    lines = if is_list(content["lines"]), do: Enum.filter(content["lines"], &is_map/1), else: []

    lines
    |> Enum.with_index(1)
    |> Enum.map(fn {line, n} ->
      lot_id = line["catalog_lot_id"]
      lot = CountPaperwork.text(lookup(names, :lots, lot_id))
      uom = lookup(names, :uoms, line["catalog_uom_id"]) || %{}

      %{
        "line_no" => CountPaperwork.text(line["line_no"] || n),
        "item" =>
          unit_cell(line["catalog_item_id"], :items, "stock_act.unknown_item", names, lang),
        "lot" => or_unknown(lot, lot_id, label("stock_act.unknown_lot", lang)),
        "unit" =>
          [uom[:code], uom[:name]]
          |> joined(" — ")
          |> or_unknown(line["catalog_uom_id"], CountPaperwork.unknown_unit(lang)),
        "quantity" => CountPaperwork.number(line["quantity"], lang)
      }
    end)
  end

  # -- the signers --------------------------------------------------------------------------------

  defp signer_rows(from, to, names, lang) do
    for {role, side} <- [{:role_from, from}, {:role_to, to}] do
      id = side_value(side, :responsible)
      emp = lookup(names, :employees, id) || %{}

      %{
        "role" => label("stock_act." <> Atom.to_string(role), lang),
        "full_name" =>
          emp[:full_name]
          |> CountPaperwork.text()
          |> or_unknown(id, label("stock_act.unknown_employee", lang)),
        "code" => CountPaperwork.text(emp[:code]),
        "signature" => "",
        "date" => ""
      }
    end
  end

  # -- words -------------------------------------------------------------------------------------

  # A wording of the print comes from the catalog of the engine, never from the layout or from
  # the data. A key the catalog does not hold prints an empty text (never a raise).
  defp label(key, lang),
    do: FormPrint.catalog_text(FormPrint.catalog(), key, Atom.to_string(lang))

  defp joined(parts, by \\ " "),
    do: parts |> Enum.reject(&(&1 in [nil, ""])) |> Enum.uniq() |> Enum.join(by)

  # No text for an id that is there: the words of its kind, never the id.
  defp or_unknown(text, id, unknown) when text in [nil, ""] and is_binary(id) and id != "",
    do: unknown

  defp or_unknown(text, _id, _unknown), do: text || ""

  defp lookup(names, group, id) when is_binary(id),
    do: names |> Map.get(group, %{}) |> Map.get(id)

  defp lookup(_names, _group, _id), do: nil

  defp map(%{} = m), do: m
  defp map(_), do: %{}
end
