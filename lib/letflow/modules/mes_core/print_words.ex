defmodule Letflow.Modules.MesCore.PrintWords do
  @moduledoc """
  T-5536: the words of the two production papers. Pure: a stored id, code word, instant or decimal and
  the names of `Letflow.Modules.MesCore.PrintNames` in, the text of the paper out. A code word becomes a
  word of the catalog (`priv/print_forms/messages.json`, keys `mes_print.*`), an id becomes a name and
  never prints itself, an instant prints in the time zone of the company
  (`Letflow.Documents.PrintValues`). A value that is absent prints as an empty text.
  """

  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.PrintValues
  alias Letflow.Modules.MesCore.Deviations
  alias Letflow.Modules.Stock.CountPaperwork

  @type lang :: :ru | :kk | :en

  @doc "A wording of the print catalog."
  @spec word(String.t(), lang()) :: String.t()
  def word(key, lang),
    do: FormPrint.catalog_text(FormPrint.catalog(), key, Atom.to_string(lang))

  @doc "An item as «code – name»."
  @spec item(map(), term(), lang()) :: String.t()
  def item(names, id, lang) do
    record = lookup(names, :items, id) || %{}

    [record[:code], record[:name]]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(" – ")
    |> or_unknown(id, word("stock_act.unknown_item", lang))
  end

  @doc "A unit of measure by its short name (the code of the unit)."
  @spec unit(map(), term(), lang()) :: String.t()
  def unit(names, id, lang) do
    record = lookup(names, :uoms, id) || %{}

    PrintValues.text(record[:code] || record[:name])
    |> or_unknown(id, CountPaperwork.unknown_unit(lang))
  end

  @doc "The unit a result line holds: a text, or the unknown unit when it has the shape of an id."
  @spec measured_unit(term(), lang()) :: String.t()
  def measured_unit(value, lang) do
    if CountPaperwork.record_id?(value),
      do: CountPaperwork.unknown_unit(lang),
      else: PrintValues.text(value)
  end

  @doc "A person by full name."
  @spec person(map(), term(), lang()) :: String.t()
  def person(names, id, lang) do
    names
    |> lookup(:people, id)
    |> PrintValues.text()
    |> or_unknown(id, word("stock_act.unknown_employee", lang))
  end

  @doc "A status or category `code` of the `group` (`quality`, `sample`, `order`, ...) as a word."
  @spec status(String.t(), term(), lang()) :: String.t()
  def status(_group, code, _lang) when code in [nil, ""], do: ""

  def status(group, code, lang) do
    case is_binary(code) && word("mes_print.#{group}.#{code}", lang) do
      text when is_binary(text) and text != "" -> text
      _ -> word("mes_print.unknown_value", lang)
    end
  end

  @doc "The meaning of a signature, the sentence the module owns (`Deviations.meanings/0`)."
  @spec meaning(term(), lang()) :: String.t()
  def meaning(code, _lang) when code in [nil, ""], do: ""

  def meaning(code, lang) do
    case Deviations.meanings()[code] do
      %{} = texts -> texts[Atom.to_string(lang)]
      nil -> word("mes_print.unknown_value", lang)
    end
  end

  @doc "«Within limits» as Да / Нет; an unknown value prints blank."
  @spec yes_no(term(), lang()) :: String.t()
  def yes_no(value, lang) when value in [true, "true"], do: word("mes_print.yes", lang)
  def yes_no(value, lang) when value in [false, "false"], do: word("mes_print.no", lang)
  def yes_no(_, _), do: ""

  @doc "The limits of a result line in one text: a range, one bound in words, or blank."
  @spec limits(term(), term(), lang()) :: String.t()
  def limits(min, max, lang) do
    case {PrintValues.number(min, lang), PrintValues.number(max, lang)} do
      {"", ""} -> ""
      {low, ""} -> String.replace(word("mes_print.limit_min", lang), "{value}", low)
      {"", high} -> String.replace(word("mes_print.limit_max", lang), "{value}", high)
      {low, high} -> low <> " – " <> high
    end
  end

  @doc "A stored instant as date and time of the company."
  @spec time(map(), term(), lang()) :: String.t()
  def time(names, value, lang), do: PrintValues.print_time(value, names, value, lang)

  @doc "A stored instant as the date of the company."
  @spec date(map(), term(), lang()) :: String.t()
  def date(names, value, lang), do: PrintValues.print_date(value, names, value, lang)

  defp lookup(names, group, id) when is_binary(id),
    do: names |> Map.get(group, %{}) |> Map.get(id)

  defp lookup(_names, _group, _id), do: nil

  # No text for an id that is there: the words of its kind, never the id.
  defp or_unknown("", id, unknown) when is_binary(id) and id != "", do: unknown
  defp or_unknown(text, _id, _unknown), do: text
end
