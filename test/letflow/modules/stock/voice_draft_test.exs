defmodule Letflow.Modules.Stock.VoiceDraftTest do
  use ExUnit.Case, async: true

  alias Letflow.Modules.Stock.VoiceDraft

  @catalog %{
    items: [
      %{id: "i1", code: "NUT-M8", name: "Гайка М8", base_unit: "pcs"},
      %{id: "i2", code: "NUT-M10", name: "Гайка М10", base_unit: "pcs"},
      %{id: "i3", code: "BLT-M8-40", name: "Болт М8x40", base_unit: "pcs"},
      %{id: "i4", code: "OLD-1", name: "Old", base_unit: "pcs", active: false}
    ],
    locations: [
      %{id: "l1", code: "A-01", name: "A 1"},
      %{id: "l2", code: "B-02", name: "B 2"},
      %{id: "l3", code: "LA3", name: "Слева A 3"},
      %{id: "l4", code: "OLD-L", name: "Old", active: false}
    ]
  }

  defp answer(overrides) do
    base = %{
      "kind" => "receipt",
      "item_codes" => [],
      "location_words" => nil,
      "location_code" => nil,
      "to_location_words" => nil,
      "to_location_code" => nil,
      "quantity" => nil
    }

    Map.merge(base, Map.new(overrides, fn {k, v} -> {to_string(k), v} end))
  end

  defp run(overrides, transcript) do
    text = Jason.encode!(answer(overrides))
    assert {:ok, parsed} = VoiceDraft.parse_answer(text)
    VoiceDraft.check(parsed, transcript, @catalog)
  end

  defp reasons(draft), do: Enum.map(draft.dropped, &{&1.field, &1.value, &1.reason})

  describe "spelled letters (GH 4828)" do
    test "VD-S1 a changed letter does not resolve to the original article" do
      d = run([item_codes: ["BLT-M8-40"]], "бэ эл тэ эс восемь сорок")
      assert d.items == []
      assert [{"item_codes", "BLT-M8-40", "spelling_mismatch"}] = reasons(d)
    end

    test "VD-S2 the exact spelling keeps the article" do
      d = run([item_codes: ["BLT-M8-40"]], "бэ эл тэ эм восемь сорок")
      assert [%{code: "BLT-M8-40"}] = d.items
      assert d.dropped == []
    end

    test "VD-S3 a name phrase is not a spelling" do
      d = run([item_codes: ["BLT-M8-40"]], "приход болт восемь на сорок")
      assert [%{code: "BLT-M8-40"}] = d.items
    end
  end

  describe "typed phrases" do
    test "VD-P1 receipt with location and quantity" do
      d =
        run(
          [
            kind: "receipt",
            item_codes: ["BLT-M8-40"],
            location_words: "слева а три",
            location_code: "LA3",
            quantity: 80
          ],
          "приход замок восемьдесят штук слева а три"
        )

      assert d.kind == "receipt"
      assert [%{code: "BLT-M8-40"}] = d.items
      assert %{code: "LA3"} = d.location
      assert d.quantity == "80"
      assert d.dropped == []
    end

    test "VD-P2 transfer drops unknown and duplicate item" do
      d =
        run(
          [
            kind: "transfer",
            item_codes: ["NUT-M8", "NO-SUCH", "NUT-M10", "NUT-M8"],
            location_words: "а один",
            location_code: "A-01",
            to_location_words: "бэ два",
            to_location_code: "B-02",
            quantity: 15
          ],
          "переместил пятнадцать гаек из а один в бэ два"
        )

      assert Enum.map(d.items, & &1.code) == ["NUT-M8", "NUT-M10"]
      assert d.location.code == "A-01"
      assert d.to_location.code == "B-02"
      assert d.quantity == "15"

      assert reasons(d) == [
               {"item_codes", "NO-SUCH", "unknown_item"},
               {"item_codes", "NUT-M8", "duplicate_item"}
             ]
    end

    test "VD-P3 location words absent from the phrase" do
      d =
        run(
          [kind: "issue", location_words: "левый двор", location_code: "LE2", quantity: 26],
          "расход кнопка выхода двадцать шесть штук"
        )

      assert d.kind == "issue"
      assert d.location == nil
      assert reasons(d) == [{"location", "LE2", "location_not_said"}]
    end

    test "VD-P4 transfer of seven" do
      d =
        run(
          [
            kind: "transfer",
            item_codes: ["NUT-M8"],
            location_words: "а один",
            location_code: "A-01",
            to_location_words: "бэ два",
            to_location_code: "B-02",
            quantity: 7
          ],
          "переместил семь гаек эм восемь из а один в бэ два"
        )

      assert d.quantity == "7"
      assert {d.location.code, d.to_location.code} == {"A-01", "B-02"}
      assert d.dropped == []
    end

    test "VD-P5 two items kept for the user to choose" do
      d =
        run(
          [
            kind: "receipt",
            item_codes: ["NUT-M8", "NUT-M10"],
            location_words: "а один",
            location_code: "A-01",
            quantity: 20
          ],
          "приход гайки двадцать штук на а один"
        )

      assert length(d.items) == 2
      assert d.location.code == "A-01"
      assert d.quantity == "20"
      assert d.dropped == []
    end

    test "VD-P6b answer without JSON is bad_answer" do
      assert VoiceDraft.parse_answer("Sorry, I cannot help.") == {:error, :bad_answer}
    end

    test "VD-P7 unknown kind" do
      d = run([kind: "unknown"], "что-то")
      assert d.kind == "unknown"
      assert d.items == []
      assert d.dropped == []
    end
  end

  describe "failure reasons" do
    test "VD-R1 unknown_kind" do
      d = run([kind: "writeoff"], "x")
      assert d.kind == "unknown"
      assert reasons(d) == [{"kind", "writeoff", "unknown_kind"}]
    end

    test "VD-R2 unknown_item, also inactive" do
      d = run([item_codes: ["OLD-1", "ZZZ"]], "x")
      assert d.items == []
      assert Enum.map(d.dropped, & &1.reason) == ["unknown_item", "unknown_item"]
    end

    test "VD-R3 duplicate_item keeps order" do
      d = run([item_codes: ["NUT-M10", "NUT-M8", "NUT-M10"]], "x")
      assert Enum.map(d.items, & &1.code) == ["NUT-M10", "NUT-M8"]
      assert reasons(d) == [{"item_codes", "NUT-M10", "duplicate_item"}]
    end

    test "VD-R4 unknown_location (other tenant or inactive, words said)" do
      for code <- ["OTHER-TENANT", "OLD-L"] do
        d = run([location_words: "склад", location_code: code], "на склад")
        assert d.location == nil
        assert reasons(d) == [{"location", code, "unknown_location"}]
      end
    end

    test "VD-R5 location_not_said, empty words and empty transcript" do
      assert reasons(run([location_words: "а один", location_code: "A-01"], "")) ==
               [{"location", "A-01", "location_not_said"}]

      assert reasons(run([location_words: "", location_code: "A-01"], "a-01")) ==
               [{"location", "A-01", "location_not_said"}]
    end

    test "VD-R5b words match ignoring case, yo and spaces" do
      d = run([location_words: "Слева  А три", location_code: "LA3"], "слева а три")
      assert d.location.code == "LA3"
      d = run([location_words: "ёж", location_code: "A-01"], "ЕЖ")
      assert d.location.code == "A-01"
    end

    test "VD-R6 to_location_not_transfer" do
      d =
        run(
          [
            kind: "receipt",
            location_words: "а один",
            location_code: "A-01",
            to_location_words: "бэ два",
            to_location_code: "B-02"
          ],
          "приход а один бэ два"
        )

      assert d.to_location == nil
      assert d.location.code == "A-01"
      refute Map.has_key?(d, :notice)
      assert reasons(d) == [{"to_location", "B-02", "to_location_not_transfer"}]
    end

    test "VD-R6b non-transfer place only in to_location moves to location (GH 4830)" do
      for kind <- ["receipt", "issue", "count"] do
        # a count needs a stated quantity (GH 4829), so the count case carries one
        qty = if kind == "count", do: [quantity: 5], else: []

        d =
          run(
            [kind: kind, to_location_words: "бэ два", to_location_code: "B-02"] ++ qty,
            "приход на бэ два"
          )

        assert d.location.code == "B-02"
        assert d.to_location == nil
        assert d.dropped == []
        assert d.notice == "to_location_moved"
      end
    end

    test "VD-R6c moved place still goes through the words-in-transcript check" do
      d = run([kind: "issue", to_location_words: "бэ два", to_location_code: "B-02"], "расход")
      assert d.location == nil
      assert reasons(d) == [{"location", "B-02", "location_not_said"}]
    end

    test "VD-R6d a transfer keeps both places and no notice" do
      d =
        run(
          [
            kind: "transfer",
            location_words: "а один",
            location_code: "A-01",
            to_location_words: "бэ два",
            to_location_code: "B-02"
          ],
          "из а один в бэ два"
        )

      assert {d.location.code, d.to_location.code} == {"A-01", "B-02"}
      refute Map.has_key?(d, :notice)
    end

    test "VD-R7 negative_quantity" do
      d = run([quantity: -3], "x")
      assert d.quantity == nil
      assert reasons(d) == [{"quantity", "-3", "negative_quantity"}]
    end

    test "VD-R8 bad_quantity: zero on a receipt dropped, on a count kept" do
      assert reasons(run([kind: "receipt", quantity: 0], "x")) == [
               {"quantity", "0", "bad_quantity"}
             ]

      d = run([kind: "count", quantity: 0], "x")
      assert d.quantity == "0"
      assert d.dropped == []
    end

    test "VD-R9 invalid_quantity: a quantity that is not a number is dropped, not refused" do
      for bad <- ["80", true] do
        d = run([quantity: bad], "x")

        assert d.quantity == nil
        assert d.kind == "receipt"
        assert reasons(d) == [{"quantity", bad, "invalid_quantity"}]
      end
    end
  end

  describe "parse_answer" do
    test "VD-A1 extra key" do
      text = Jason.encode!(Map.put(answer([]), "note", "hi"))
      assert VoiceDraft.parse_answer(text) == {:error, :bad_answer}
    end

    test "VD-A2 missing key" do
      text = Jason.encode!(Map.delete(answer([]), "quantity"))
      assert VoiceDraft.parse_answer(text) == {:error, :bad_answer}
      assert VoiceDraft.parse_answer("{}") == {:error, :bad_answer}
    end

    test "VD-A3 wrong types" do
      # the quantity is not among them: a quantity that is not a number is dropped by the check
      for bad <- [
            answer(kind: 1),
            answer(item_codes: "NUT-M8"),
            answer(item_codes: [1]),
            answer(location_code: 5)
          ] do
        assert VoiceDraft.parse_answer(Jason.encode!(bad)) == {:error, :bad_answer}
      end
    end

    test "VD-A3b a quantity that is not a number is read, not refused" do
      assert {:ok, %{"quantity" => "5"}} =
               VoiceDraft.parse_answer(Jason.encode!(answer(quantity: "5")))
    end

    test "VD-A4 wrapping accepted" do
      json = Jason.encode!(answer(kind: "issue"))

      for text <- [
            "```json\n" <> json <> "\n```",
            "<think>{\"a\":1}</think>" <> json,
            "Here: " <> json
          ] do
        assert {:ok, %{"kind" => "issue"}} = VoiceDraft.parse_answer(text)
      end
    end

    test "VD-A5 non-JSON and non-binary" do
      assert VoiceDraft.parse_answer("{not json}") == {:error, :bad_answer}
      assert VoiceDraft.parse_answer("[1,2]") == {:error, :bad_answer}
      assert VoiceDraft.parse_answer(nil) == {:error, :bad_answer}
    end
  end

  test "VD-Q1 quantity text forms" do
    assert run([quantity: 80], "x").quantity == "80"
    assert run([quantity: 1.5], "x").quantity == "1.5"

    assert {:ok, parsed} =
             VoiceDraft.parse_answer(
               ~s({"kind":"receipt","item_codes":[],"location_words":null,"location_code":null,"to_location_words":null,"to_location_code":null,"quantity":1e2})
             )

    assert VoiceDraft.check(parsed, "x", @catalog).quantity == "100"
  end

  describe "GH 4829 not an entry" do
    test "VD-Q1 a question classed as count becomes unknown with no items" do
      d =
        run(
          [kind: "count", item_codes: ["NUT-M8"], location_words: nil],
          "посмотри, сколько осталось гаек"
        )

      assert d.kind == "unknown"
      assert d.items == []
      assert d.quantity == nil
      assert Enum.any?(d.dropped, &(&1.reason == "question_not_entry"))
    end

    test "VD-Q2 a count without a quantity becomes unknown" do
      d = run([kind: "count", item_codes: ["NUT-M8"]], "пересчитал гайки")
      assert d.kind == "unknown"
      assert d.items == []
      assert Enum.any?(d.dropped, &(&1.reason == "count_without_quantity"))
    end

    test "VD-Q3 a count with a stated quantity (also zero) is kept" do
      assert %{kind: "count", quantity: "12"} =
               run([kind: "count", item_codes: ["NUT-M8"], quantity: 12], "гаек двенадцать")

      assert %{kind: "count", quantity: "0"} =
               run([kind: "count", item_codes: ["NUT-M8"], quantity: 0], "гаек ноль")
    end

    test "VD-Q4 a Kazakh question is unknown; a receipt with quantity is kept" do
      assert %{kind: "unknown"} = run([kind: "issue", item_codes: ["NUT-M8"]], "гайка қанша")

      assert %{kind: "receipt"} =
               run([kind: "receipt", item_codes: ["NUT-M8"], quantity: 5], "приход гайка пять")
    end
  end

  describe "the open form's kind (T-3628)" do
    defp run_in_form(overrides, transcript, form_kind) do
      assert {:ok, parsed} = VoiceDraft.parse_answer(Jason.encode!(answer(overrides)))
      VoiceDraft.check(parsed, transcript, @catalog, form_kind)
    end

    test "VD-F1 a phrase with no kind word is read as the open form's kind" do
      d =
        run_in_form(
          [kind: "unknown", item_codes: ["NUT-M8"], quantity: 15],
          "добавь позицию",
          "issue"
        )

      assert %{kind: "issue", quantity: "15", items: [%{code: "NUT-M8"}]} = d
    end

    test "VD-F2 a kindless transfer keeps both places when the form is a transfer" do
      d =
        run_in_form(
          [
            kind: "unknown",
            item_codes: ["NUT-M8"],
            quantity: 3,
            location_words: "а один",
            location_code: "A-01",
            to_location_words: "бэ два",
            to_location_code: "B-02"
          ],
          "из а один в бэ два гайка три",
          "transfer"
        )

      assert %{kind: "transfer", location: %{code: "A-01"}, to_location: %{code: "B-02"}} = d
    end

    test "VD-F3 a spoken kind word wins over the form's kind; nil keeps unknown" do
      assert %{kind: "receipt"} =
               run_in_form(
                 [kind: "receipt", item_codes: ["NUT-M8"], quantity: 5],
                 "приход",
                 "issue"
               )

      assert %{kind: "unknown"} = run_in_form([kind: "unknown"], "привет", nil)
    end
  end
end
