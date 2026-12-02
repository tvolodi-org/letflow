defmodule Letflow.Modules.Stock.VoiceLinesTest do
  @moduledoc "T-3629: «Добавь позицию ...» appends one line; pure matcher, no model. Tests L-1..L-9."

  use ExUnit.Case, async: true

  alias Letflow.Modules.Stock.VoiceLines
  alias Letflow.Modules.Stock.VoiceMatch

  @items [
    %{id: "i1", code: "краска-0364", name: "Краска белая", base_unit: "шт"},
    %{id: "i2", code: "BOLT-12", name: "Болт нержавеющий", base_unit: "кг"},
    %{id: "i3", code: "GL-1", name: "Гайка стальная", base_unit: "шт"},
    %{id: "i4", code: "GL-2", name: "Гайка медная", base_unit: "шт"}
  ]

  defp d(text, kind \\ "receipt"), do: VoiceLines.draft(text, @items, kind)
  defp line(draft), do: hd(draft.lines)

  test "L-1 the owner phrase: code with a dash and digits, number, unit" do
    draft = d("Добавь позицию краска-0364 15 штук")
    assert %{status: "ok", quantity: "15", unit: "шт", unit_said: "шт"} = line(draft)
    assert [%{id: "i1"}] = line(draft).candidates
    # the old single-item fields keep working for an old client
    assert draft.lines_version == 1
    assert [%{id: "i1"}] = draft.items
    assert draft.quantity == "15"
    assert draft.kind == "receipt"
  end

  test "L-2 the code spoken as digit words and the quantity as a number word" do
    draft = d("Добавь позицию краска ноль три шесть четыре пятнадцать штук")
    assert %{status: "ok", quantity: "15", candidates: [%{id: "i1"}]} = line(draft)
  end

  test "L-3 the other lead-ins" do
    for text <- [
          "ещё позицию BOLT-12 3",
          "Следующая позиция болт 3 кг",
          "добавь ещё позицию болт 3"
        ] do
      assert %{status: "ok", quantity: "3", candidates: [%{id: "i2"}]} = line(d(text))
    end
  end

  test "L-4 the unit is the item's own unless said; a said unit is reported" do
    assert %{unit: "кг", unit_said: nil} = line(d("добавь позицию болт 3"))
    assert %{unit: "кг", unit_said: "шт"} = line(d("добавь позицию болт 3 штук"))
  end

  test "L-5 several items are candidates, never a silent pick" do
    draft = d("добавь позицию гайка 4 штуки")
    assert %{status: "choose", quantity: "4", candidates: found} = line(draft)
    assert Enum.sort(Enum.map(found, & &1.id)) == ["i3", "i4"]
    assert length(draft.items) == 2
  end

  test "L-6 no quantity said: the item is found, status no_quantity" do
    assert %{status: "no_quantity", quantity: nil, candidates: [%{id: "i2"}]} =
             line(d("добавь позицию болт нержавеющий"))
  end

  test "L-7 an unknown item: not_found with the reason, no candidates" do
    draft = d("добавь позицию слон 3 штуки")
    assert %{status: "not_found", candidates: []} = line(draft)
    assert [%{reason: "unknown_item"}] = draft.dropped
  end

  test "L-8 zero is not a quantity; a phrase without the lead-in is not an add-line phrase" do
    assert %{status: "no_quantity", quantity: nil} = line(d("добавь позицию болт 0"))
    refute VoiceLines.add_line?("приход краска-0364 15 штук")
    refute VoiceLines.add_line?(String.duplicate("добавь позицию ", 100))
    refute VoiceLines.add_line?(nil)
  end

  test "L-9 VoiceMatch.number reads digits and number words, one number only" do
    assert {:ok, "15"} = VoiceMatch.number(["15"])
    assert {:ok, "2.5"} = VoiceMatch.number(["2,5"])
    assert {:ok, "350"} = VoiceMatch.number(["триста", "пятьдесят"])
    assert :error = VoiceMatch.number(["четыре", "пятнадцать"])
    assert :error = VoiceMatch.number(["болт"])
    assert :error = VoiceMatch.number([])
  end
end
