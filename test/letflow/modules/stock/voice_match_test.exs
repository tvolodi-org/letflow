defmodule Letflow.Modules.Stock.VoiceMatchTest do
  @moduledoc "T-3567 / SR-8 A10: the pure matcher, one rule for both clients. Tests M-1..M-12."

  use ExUnit.Case, async: true

  alias Letflow.Modules.Stock.VoiceMatch

  @places [
    %{id: "p1", code: "RI2", name: "Правая стойка 2"},
    %{id: "p2", code: "LA3", name: "Левая стойка 3"},
    %{id: "p3", code: "DB10", name: "Центральный стеллаж"},
    %{id: "p4", code: "ST-EL350", name: "Складской шкаф"}
  ]

  defp m(text, records \\ @places), do: VoiceMatch.match("location", text, records)

  test "M-1 an exact code said as typed is one code match with score 1.0" do
    assert %{match: "code", candidates: [%{id: "p1", code: "RI2", score: 1.0}]} = m("RI2")
  end

  test "M-2 letter names, zone words and number words become the code" do
    assert %{match: "code", candidates: [%{id: "p1"}]} = m("справа и два")
    assert %{match: "code", candidates: [%{id: "p2"}]} = m("эл а три")
    assert %{match: "code", candidates: [%{id: "p2"}]} = m("слева а три")
    assert %{match: "code", candidates: [%{id: "p4"}]} = m("эс тэ е эл триста пятьдесят")
    assert %{match: "code", candidates: [%{id: "p3"}]} = m("прямо бэ десять")
  end

  test "T-4050 field matching uses the shared Russian letter table without client normalization" do
    for {phrase, code} <- [
          {"эр дэ четыре", "RD4"},
          {"эл а три", "LA3"},
          {"эр а двенадцать", "RA12"}
        ],
        text <- [phrase, "  " <> String.upcase(phrase) <> "  "] do
      records = [%{id: "place", code: code, name: "Полка"}]
      assert %{match: "code", candidates: [%{id: "place", code: ^code}]} = m(text, records)
    end
  end

  test "M-3 Kazakh zone and number words" do
    assert %{match: "code", candidates: [%{id: "p1"}]} = m("оң жақ и екі")
  end

  test "M-4 Cyrillic look-alikes, spaces, dashes and leading zeros do not matter" do
    places = [%{id: "x", code: "AB-01", name: "Ряд"}]
    assert %{match: "code", candidates: [%{id: "x"}]} = m("АВ 1", places)
    assert %{match: "code", candidates: [%{id: "x"}]} = m("ab-01", places)
  end

  test "M-4b a single Cyrillic look-alike is a code, also inside a spaced code" do
    places = [%{id: "c", code: "C", name: "Полка"}, %{id: "r", code: "RC2", name: "Ряд"}]
    assert %{match: "code", candidates: [%{id: "c"}]} = m("С", places)
    assert %{match: "code", candidates: [%{id: "r"}]} = m("R С 2", places)
  end

  test "M-5 two records with one code are both candidates, none is selected" do
    places = [%{id: "a", code: "RI2", name: "A"}, %{id: "b", code: "ri-2", name: "B"}]
    assert %{match: "code", candidates: [%{id: "a"}, %{id: "b"}]} = m("справа и два", places)
  end

  test "M-6 no code match: every spoken word must occur in the name" do
    assert %{match: "name", candidates: [%{id: "p2"}]} = m("левая стойка")

    assert %{match: "name", candidates: found} = m("стойка")
    assert Enum.sort(Enum.map(found, & &1.id)) == ["p1", "p2"]
  end

  test "M-7 a fuzzy name is a candidate with a lower score, never exact" do
    assert %{match: "name", candidates: [%{id: "p3", score: s}]} = m("центральный стелаж")
    assert s < 1.0
  end

  test "M-8 nothing found" do
    assert %{match: "none", candidates: []} = m("абракадабра длинная")
    assert %{match: "none", candidates: []} = m("")
  end

  test "M-9 at most 5 candidates, best first" do
    many = for n <- 1..8, do: %{id: "i#{n}", code: "Z#{n}", name: "Болт #{n}"}
    assert %{match: "name", candidates: c} = m("болт", many)
    assert length(c) == 5
  end

  test "M-10 note: the transcript only, no matching" do
    assert %{match: "none", candidates: []} = VoiceMatch.match("note", "RI2", @places)
  end

  test "M-11 an over-long phrase is not searched" do
    assert %{match: "none", candidates: []} = m(String.duplicate("стойка ", 400))
  end

  test "M-12 a code is never picked from a name-like phrase" do
    assert %{match: "name"} = m("левая стойка три")
  end
end
