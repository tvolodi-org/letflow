defmodule Letflow.Modules.Hr.PrintValues do
  @moduledoc """
  T-4437 (HR slice H3, build task B6; design `docs/bp/hr/h3-hiring.md` section 6): the values the
  printed forms of the hiring carry -- the helpers the two print mappers share
  (`Letflow.Modules.Hr.OrderPrint` and `Letflow.Modules.Hr.CardPrint`), so a value is computed
  once and both mappers print it the same way.

  Nothing is invented: a value the platform does not hold prints blank. The WORDING of a form is
  the template's text (the message catalog `priv/print_forms/messages.json`), so the tenant's own
  copy carries it and this module only reads it.

    * `full_name/1` -- the surname, the name and the patronymic of a card;
    * `name_of/3` -- the name of a record (a position, a unit), blank when it is not held;
    * `date_words/1` -- a date in Russian words ("02 февраля 2026 года"), the wording the
      examples of the owner print (design section 6, "Russian words");
    * `word_of/2` -- the wording of a catalog key in the language of the print;
    * `text/1` -- a text value, blank when it is not one.

  T-4459 (HR slice H5, build task H5-4) adds the values of the two leave templates: the name of
  a leave type in the wording of the template (`type_name/2`), the counted days in figures and in
  Russian words (`days_text/1`, `days_words/1`) and the position and the unit of the employee of a
  card (`position_of/2`, `unit_of/2`). The wording of a leave type is the template's text, so the
  tenant's own copy carries it.
  """

  alias Letflow.Documents.FormPrint
  alias Letflow.Modules.ReadApi
  alias Letflow.Words

  @doc "The full name of a card: the surname, the name and the patronymic."
  @spec full_name(map()) :: String.t()
  def full_name(card) do
    [card["surname"], card["name"], card["patronymic"]]
    |> Enum.filter(&is_binary/1)
    |> Enum.join(" ")
  end

  @doc "The name of a record of a type, or an empty text when the platform does not hold it."
  @spec name_of(String.t(), term(), String.t()) :: String.t()
  def name_of(prefix, id, type) when is_binary(prefix) and is_binary(id) do
    case ReadApi.lookup(prefix, id, [type]) do
      {:ok, record} -> text(record["name"])
      _ -> ""
    end
  end

  def name_of(_prefix, _id, _type), do: ""

  @doc """
  The date of a form in Russian words ("02 февраля 2026 года"), blank when the value is not a
  date.
  """
  @spec date_words(term()) :: String.t()
  def date_words(value) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, day} ->
        # `date_in_words/1` answers `{:ok, _}` for every date (its error branch is for a value
        # that is not a date), so the word is the second element of the answer.
        elem(Words.date_in_words(day), 1)

      _ ->
        ""
    end
  end

  def date_words(_value), do: ""

  @doc "The wording of a catalog key in the language of the print (`ru` or `kk`)."
  @spec word_of(String.t(), String.t()) :: String.t()
  def word_of(key, lang) do
    case FormPrint.catalog()[key] do
      %{"ru" => ru, "kk" => kk} -> if lang == "kk", do: kk, else: ru
      _ -> ""
    end
  end

  @doc "A text value, or an empty text when it is not one."
  @spec text(term()) :: String.t()
  def text(value) when is_binary(value), do: value
  def text(_value), do: ""

  @doc """
  The name of a leave type in the wording of the template (`ru` or `kk`): the three types of the
  leave slice (`annual_leave`, `unpaid_leave`, `study_leave`). An unknown type prints blank: the
  platform states no name it does not hold.
  """
  @spec type_name(term(), String.t()) :: String.t()
  def type_name("annual_leave", lang), do: word_of("hr_leave.type_annual", lang)
  def type_name("unpaid_leave", lang), do: word_of("hr_leave.type_unpaid", lang)
  def type_name("study_leave", lang), do: word_of("hr_leave.type_study", lang)
  def type_name(_type, _lang), do: ""

  @doc "The counted days of a leave as a plain text; blank when the platform holds no count."
  @spec days_text(term()) :: String.t()
  def days_text(days) when is_integer(days), do: Integer.to_string(days)
  def days_text(_days), do: ""

  @doc """
  The counted days of a leave in Russian words ("одиннадцать"). The word of the unit ("дней") is
  the text of the template, so the tenant's own copy carries it; the words of the number are the
  same words an amount uses.
  """
  @spec days_words(term()) :: String.t()
  def days_words(days) when is_integer(days) do
    case Words.amount_in_words(days) do
      {:ok, words} -> words
      {:error, _} -> ""
    end
  end

  def days_words(_days), do: ""

  @doc "The position of the employee of a card; blank when the platform holds none."
  @spec position_of(String.t(), map()) :: String.t()
  def position_of(prefix, card) when is_binary(prefix) and is_map(card) do
    with {:ok, employee} <- ReadApi.lookup(prefix, card["org_employee_id"], ["org_employee"]) do
      name_of(prefix, employee["position_id"], "org_position")
    else
      _ -> ""
    end
  end

  @doc "The unit of the employee of a card; blank when the platform holds none."
  @spec unit_of(String.t(), map()) :: String.t()
  def unit_of(prefix, card) when is_binary(prefix) and is_map(card) do
    with {:ok, employee} <- ReadApi.lookup(prefix, card["org_employee_id"], ["org_employee"]) do
      name_of(prefix, employee["org_unit_id"], "org_unit")
    else
      _ -> ""
    end
  end
end
