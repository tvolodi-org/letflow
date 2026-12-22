defmodule Letflow.Modules.Stock.VoiceLinesLanguagesTest do
  @moduledoc """
  T-4946 (BP-STOCK-48): the add-line phrase is understood in Kazakh and in English, not only in Russian.
  Pure: the matcher alone, no model, no database. The Russian phrases keep their own tests
  (L-1..L-9 of `voice_router_test.exs`, T-3629); this file holds the language matrix.
  """

  use ExUnit.Case, async: true

  alias Letflow.Modules.Stock.VoiceLines

  @items [
    %{id: "i1", code: "краска-0364", name: "Краска белая", base_unit: "шт"},
    %{id: "i2", code: "BOLT-12", name: "Болт нержавеющий", base_unit: "кг"},
    %{id: "i3", code: "GL-1", name: "Гайка стальная", base_unit: "шт"},
    %{id: "i4", code: "GL-2", name: "Гайка медная", base_unit: "шт"}
  ]

  # Every lead-in of the closed list, with the words that follow it.
  @ru [
    "добавь позицию",
    "добавьте позицию",
    "добавить позицию",
    "добавь еще позицию",
    "добавить еще позицию",
    "еще позицию",
    "следующая позицию",
    "следующую позицию"
  ]

  @kk ["жол қос", "жолды қос", "тағы бір жол"]

  @en ["add line", "add a line", "add item", "next line"]

  defp d(text, kind \\ "receipt"), do: VoiceLines.draft(text, @items, kind)
  defp line(draft), do: hd(draft.lines)

  test "L-10 every lead-in of the closed list is an add-line phrase, in the three languages" do
    for lead_in <- @ru ++ @kk ++ @en do
      text = "#{lead_in} краска-0364 15 штук"
      assert VoiceLines.add_line?(text), "not an add-line phrase: #{text}"
      assert VoiceLines.rest(text) == "краска-0364 15 штук"
    end
  end

  test "L-11 the words after the lead-in are the whole rest, in the language of the phrase" do
    assert VoiceLines.rest("add line краска-0364 15 pcs") == "краска-0364 15 pcs"
    assert VoiceLines.rest("жол қос краска-0364 15 дана") == "краска-0364 15 дана"
    assert VoiceLines.rest("тағы бір жол краска-0364 15 дана") == "краска-0364 15 дана"
  end

  test "L-12 a phrase that is not an add-line phrase: another command, a bare word, too long" do
    refute VoiceLines.add_line?("приход краска-0364 15 штук")
    refute VoiceLines.add_line?("add")
    refute VoiceLines.add_line?("add a")
    refute VoiceLines.add_line?("next")
    # the byte bound comes before the regex: a phrase repeated 100 times is over 1_000 bytes
    refute VoiceLines.add_line?(String.duplicate("добавь позицию ", 100))
    refute VoiceLines.add_line?(String.duplicate("жол қос краска-0364 15 дана ", 100))
    refute VoiceLines.add_line?(String.duplicate("add line краска-0364 15 pcs ", 100))
    refute VoiceLines.add_line?(nil)
  end

  test "L-13 the Kazakh and the English phrase append ONE line, like the Russian one" do
    for text <- ["add line краска-0364 15 pcs", "жол қос краска-0364 15 дана"] do
      draft = d(text)

      assert draft.lines_version == 1
      assert [_one] = draft.lines
      assert %{status: "ok", quantity: "15", unit: "шт", unit_said: "шт"} = line(draft)
      assert [%{id: "i1"}] = line(draft).candidates
      # the old single-item fields keep working for an old client
      assert [%{id: "i1"}] = draft.items
      assert draft.quantity == "15"
    end
  end

  test "L-14 the unit word may be said in Kazakh or in English" do
    assert %{unit_said: "шт"} = line(d("жол қос краска-0364 15 дана"))
    assert %{unit_said: "шт"} = line(d("add line краска-0364 15 pcs"))
    assert %{unit_said: "шт"} = line(d("add line краска-0364 15 piece"))
    assert %{unit_said: "шт"} = line(d("add line краска-0364 15 pieces"))
    assert %{unit_said: "кг"} = line(d("add line краска-0364 15 kg"))
    assert %{unit_said: "кг"} = line(d("add line краска-0364 15 kilogram"))
    assert %{unit_said: "кг"} = line(d("жол қос краска-0364 15 килограмм"))
    assert %{unit_said: "л"} = line(d("add line краска-0364 15 liter"))
    assert %{unit_said: "л"} = line(d("add line краска-0364 15 litre"))
    assert %{unit_said: "л"} = line(d("add line краска-0364 15 liters"))
    assert %{unit_said: "м"} = line(d("add line краска-0364 15 meter"))
    assert %{unit_said: "м"} = line(d("add line краска-0364 15 meters"))
    # the unit of the item is its own; the said unit is only reported
    assert %{unit: "шт", unit_said: "кг"} = line(d("add line краска-0364 15 kg"))
  end

  test "L-15 several items are candidates, an unknown item is not found, no quantity is no_quantity" do
    assert %{status: "choose", quantity: "4", candidates: found} = line(d("add line гайка 4"))
    assert Enum.sort(Enum.map(found, & &1.id)) == ["i3", "i4"]

    assert %{status: "not_found", candidates: []} = line(d("add line слон 3"))

    assert %{status: "no_quantity", quantity: nil, candidates: [%{id: "i1"}]} =
             line(d("add line краска-0364"))
  end

  test "L-16 a Kazakh phrase is matched like the Russian one" do
    assert %{status: "choose", quantity: "4"} = line(d("жол қос гайка 4"))
    assert %{status: "not_found", candidates: []} = line(d("жол қос слон 3"))
    assert %{status: "no_quantity", quantity: nil} = line(d("жол қос краска-0364"))
  end
end
