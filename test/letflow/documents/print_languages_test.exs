defmodule Letflow.Documents.PrintLanguagesTest do
  @moduledoc """
  T-5464: which languages of a form come out of ONE file. The labour contract is one Word file
  with a Kazakh and a Russian column (T-5358), so its print asks no language; a form that
  prints a file per language keeps the language asked.

  The four cases of the design ("Follow-up of T-5358"): the standard contract, the company's own
  file for both languages, the company's own file for one language only (the language is asked)
  and a form with a separate print per language (the language is asked).

  A fifth case, the reviewer's: the company's own copy of both languages of a form with a LAYOUT
  (not a shipped Word file) is the language-free starter, and the print fills it in the asked
  language, so the paper changes with the language and the language stays asked.
  """
  use ExUnit.Case, async: true

  alias Letflow.Documents.PrintLanguages

  @locales ["ru", "kk"]

  # The rows of the company's own copy: %{form => %{locale => id}}. The id is what tells two
  # files apart; the row of the locale `default` is one file for every language.
  defp rows_of(pairs) do
    Enum.reduce(pairs, %{}, fn {form, locale, id}, acc ->
      Map.update(acc, form, %{locale => id}, &Map.put(&1, locale, id))
    end)
  end

  test "the standard contract is one file for both languages" do
    assert PrintLanguages.shared("hr_contract", @locales, %{}) == @locales
  end

  test "the company's own file for both languages is one file too" do
    rows = rows_of([{"hr_contract", "default", "own-1"}])

    assert PrintLanguages.shared("hr_contract", @locales, rows) == @locales
  end

  test "the company's own file for one language only leaves the language asked" do
    rows = rows_of([{"hr_contract", "ru", "own-ru"}])

    assert PrintLanguages.shared("hr_contract", @locales, rows) == []
  end

  test "a file per language leaves the language asked" do
    rows = rows_of([{"hr_contract", "ru", "own-ru"}, {"hr_contract", "kk", "own-kk"}])

    assert PrintLanguages.shared("hr_contract", @locales, rows) == []
  end

  test "a form of the standard layouts prints a file per language" do
    assert PrintLanguages.shared("z2", @locales, %{}) == []

    assert PrintLanguages.shared("z2", @locales, rows_of([{"z2", "default", "own-1"}])) == []
  end

  test "the company's own copy of a layout form for both languages keeps the language asked" do
    # The copy of both languages of a layout form is the language-free starter: the print
    # fills it in the asked language, so the paper changes with the language.
    rows = rows_of([{"hr_app_hire", "default", "own-1"}])

    assert PrintLanguages.shared("hr_app_hire", @locales, rows) == []
  end

  test "the answer of a list of forms names every form" do
    answer = PrintLanguages.capabilities(nil, ["hr_contract", "z2"], @locales)

    assert answer == %{"hr_contract" => @locales, "z2" => []}
  end
end
