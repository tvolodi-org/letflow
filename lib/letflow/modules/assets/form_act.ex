defmodule Letflow.Modules.Assets.FormAct do
  @moduledoc """
  T-4734 (the asset slice of the consistency scan T-4710): the data of the four asset acts
  (commission, change of holder, hand over, write-off) for the platform print engine
  `Letflow.Documents.FormPrint`. Pure: the ISSUED version content and the names in, the data map
  of one act out. The layout and the wording are in `priv/print_forms/asset_act_<kind>.json`
  and `priv/print_forms/messages.json`, not here.

  The projection is the one of the old code-built act (`document_print.ex`, gone since T-4734):
  the number label, the issued and the event time with the zone offset, both sides' organisation,
  place and responsible person, the stored decimal quantity of every line and the signer rows
  print the same text as before. The from and to side come from
  `Letflow.Modules.Assets.Documents.Kinds.sides/2`, the one place that maps the header fields of
  a kind to its sides, so the printed direction cannot disagree with posting. A name that no
  longer resolves prints as empty text, never as a raw id.

  Not an official form: the Russian and Kazakh wording is a machine draft for the native check
  (UAT), so a kk print carries the catalog's draft notice. ДА-1, ДА-4 and ДА-3 are built (T-1921,
  T-1922, T-1923); ДА-2 is printed from the card (T-1924). The act keeps three languages, ru, kk
  and en.
  """

  alias Letflow.Documents.FormPrint
  alias Letflow.Modules.Assets.Documents.Kinds
  alias Letflow.Modules.Assets.PrintText

  @kinds ~w(commission change handover writeoff)

  @type lang :: :ru | :kk | :en

  @doc "The kinds of the act."
  @spec kinds() :: [String.t()]
  def kinds, do: @kinds

  @doc "The id of the shipped form of an act."
  @spec form(String.t()) :: String.t()
  def form(kind) when kind in @kinds, do: "asset_act_" <> kind

  @doc """
  The data of one act for `Letflow.Documents.FormPrint`: the fields of the head, the rows of the
  sides, the lines and the signer rows. `lang` is the language of the print.
  """
  @spec data(map(), map(), String.t(), lang()) :: map()
  def data(issued, names, kind, lang) when kind in @kinds and lang in [:ru, :kk, :en] do
    content = Map.get(issued, :content, %{})
    header = map(content["header"])
    {from, to} = Kinds.sides(Kinds.get(kind), header)
    note = PrintText.text(header["note"])

    data = %{
      "number" => PrintText.text(issued[:number_label]),
      "version" => PrintText.text(issued[:version_no]),
      "issued_at" => PrintText.print_time(issued[:issued_at], names, :issued_at, lang),
      "event_time" => PrintText.print_time(header["event_time"], names, :event_time, lang),
      "note" => note,
      "hide_note" => note == "",
      "sides" => side_rows(kind, from, to, names, lang),
      "lines" => line_rows(content, names, lang),
      "signers" => signer_rows(kind, from, to, names, lang)
    }

    if kind == "writeoff" do
      Map.merge(data, writeoff_fields(header, lang))
    else
      data
    end
  end

  # -- the write-off reason (the only act that carries one) ---------------------------------------

  defp writeoff_fields(header, lang) do
    reason = reason_text(header["reason_code"], lang)
    details = PrintText.text(header["reason_text"])

    %{
      "reason" => reason,
      "hide_reason" => reason == "",
      "reason_text" => details,
      "hide_reason_text" => details == ""
    }
  end

  defp reason_text(code, lang) do
    case code do
      "disposed" -> label("asset_act.reason_disposed", lang)
      "lost" -> label("asset_act.reason_lost", lang)
      "broken" -> label("asset_act.reason_broken", lang)
      "expired" -> label("asset_act.reason_expired", lang)
      "other" -> label("asset_act.reason_other", lang)
      _ -> ""
    end
  end

  # -- the sides ----------------------------------------------------------------------------------

  # The commission and the write-off have ONE side (the column `side`), the change and the hand
  # over have from and to. The side of the one-sided acts is the side the kind fills
  # (`Kinds.sides/2`): the commission fills its to side, the write-off its from side.
  defp side_rows(kind, from, to, names, lang) do
    for {key, getter} <- [
          {:org_unit, &unit_cell(&1, :org_units, names)},
          {:location, &unit_cell(&1, :locations, names)},
          {:material_responsible, &person_cell(&1, names)},
          {:actual_user, &person_cell(&1, names)}
        ] do
      row = %{"what" => label("asset_act." <> Atom.to_string(key), lang)}

      if kind in ~w(commission writeoff) do
        Map.put(row, "side", getter.(side_value(from || to, key)))
      else
        Map.merge(row, %{
          "from" => getter.(side_value(from, key)),
          "to" => getter.(side_value(to, key))
        })
      end
    end
  end

  defp side_value(%{} = side, key), do: Map.get(side, key)
  defp side_value(_, _), do: nil

  defp unit_cell(id, group, names) do
    case lookup(names, group, id) do
      %{} = unit ->
        [unit[:code], unit[:name]] |> Enum.reject(&(&1 in [nil, ""])) |> Enum.join(" ")

      _ ->
        ""
    end
  end

  defp person_cell(id, names) do
    emp = lookup(names, :employees, id) || %{}
    [emp[:full_name], emp[:code]] |> Enum.reject(&(&1 in [nil, ""])) |> Enum.join(" ")
  end

  # -- the lines ----------------------------------------------------------------------------------

  defp line_rows(content, names, lang) do
    lines = if is_list(content["lines"]), do: Enum.filter(content["lines"], &is_map/1), else: []

    lines
    |> Enum.with_index(1)
    |> Enum.map(fn {line, n} ->
      card = lookup(names, :cards, line["asset_id"]) || %{}

      %{
        "line_no" => PrintText.text(line["line_no"] || n),
        "inventory_number" => PrintText.text(card[:inventory_number]),
        "name" => PrintText.text(card[:name]),
        "quantity" => PrintText.number(line["quantity"], lang)
      }
    end)
  end

  # -- the signers --------------------------------------------------------------------------------

  # The commission is signed by the holder of the side and by the one who put the asset into
  # service (who Letflow does not hold: the row is empty), the write-off by the material
  # responsible, the change and the hand over by both sides.
  defp signer_rows(kind, from, to, names, lang) do
    parties =
      case kind do
        "commission" -> [{:role_to, to}, {:role_commissioned, nil}]
        "writeoff" -> [{:role_responsible, from}]
        _ -> [{:role_from, from}, {:role_to, to}]
      end

    for {role, side} <- parties do
      emp = lookup(names, :employees, side_value(side, :material_responsible)) || %{}

      %{
        "role" => label("asset_act." <> Atom.to_string(role), lang),
        "full_name" => PrintText.text(emp[:full_name]),
        "code" => PrintText.text(emp[:code]),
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

  defp lookup(names, group, id) when is_binary(id),
    do: names |> Map.get(group, %{}) |> Map.get(id)

  defp lookup(_names, _group, _id), do: nil

  defp map(%{} = m), do: m
  defp map(_), do: %{}
end
