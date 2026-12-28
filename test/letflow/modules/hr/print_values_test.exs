defmodule Letflow.Modules.Hr.PrintValuesTest do
  @moduledoc """
  T-5357: the term of a fixed contract in words and the period of its automatic renewal, both
  derived from the start and end dates (both days of the term are counted).
  """

  use ExUnit.Case, async: true

  alias Letflow.Modules.Hr.PrintValues

  test "a term of a whole year renews for the same term" do
    assert {:ok, term} = PrintValues.term("2026-03-15", "2027-03-14", "ru")
    assert term.words == "один год"
    assert term.years == 1
    assert term.renewal_start == "2027-03-15"
    assert term.renewal_end == "2028-03-14"
    assert term.renewal2_start == "2028-03-15"
    assert term.renewal2_end == "2029-03-14"
  end

  test "the words follow the language and its plural forms" do
    assert {:ok, %{words: "бір жыл"}} = PrintValues.term("2026-01-01", "2026-12-31", "kk")

    assert {:ok, %{words: "шесть месяцев", years: nil}} =
             PrintValues.term("2026-01-01", "2026-06-30", "ru")

    assert {:ok, %{words: "два года три месяца"}} =
             PrintValues.term("2026-01-01", "2028-03-31", "ru")

    assert {:ok, %{words: "один месяц десять дней"}} =
             PrintValues.term("2026-01-01", "2026-02-10", "ru")

    assert {:ok, %{words: "двадцать один день"}} =
             PrintValues.term("2026-01-01", "2026-01-21", "ru")
  end

  test "an absent or a reversed date gives no term" do
    assert PrintValues.term(nil, "2026-12-31", "ru") == :none
    assert PrintValues.term("2026-01-01", "", "ru") == :none
    assert PrintValues.term("2026-02-01", "2026-01-01", "kk") == :none
  end
end
