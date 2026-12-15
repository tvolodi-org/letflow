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
end
