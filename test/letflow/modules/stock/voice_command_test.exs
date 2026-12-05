defmodule Letflow.Modules.Stock.VoiceCommandTest do
  @moduledoc """
  T-3580 (POST BY VOICE): the closed grammar. Pure; no database, no provider.
  """
  use ExUnit.Case, async: true

  alias Letflow.Modules.Stock.VoiceCommand, as: C

  test "VC-1 the post command: lower case, ё, punctuation and spaces are normalised" do
    for text <- [
          "Проведи документ",
          " проведи   документ. ",
          "ПРОВЕДИ ДОКУМЕНТ!",
          "Провести документ",
          "Құжатты өткіз"
        ] do
      assert C.classify(text) == :post, text
    end

    assert C.normalize("Подтверждаю!") == {:ok, "подтверждаю"}
    assert C.normalize("Ёж, ёж") == {:ok, "еж еж"}
  end

  test "VC-2 confirm and cancel words; 'да' and 'иә' never confirm" do
    assert C.classify("Подтверждаю.") == :confirm
    assert C.classify("растаймын") == :confirm
    for text <- ["отмена", "Нет", "болдырмау", "жоқ"], do: assert(C.classify(text) == :cancel)
    for text <- ["да", "иә", "ok", "yes", ""], do: assert(C.classify(text) == :other)
  end

  test "VC-3 the whole phrase only: no substring, no second command, no model" do
    for text <- [
          "пожалуйста проведи документ",
          "проведи документ и подтверждаю",
          "подтверждаю подтверждаю",
          "проведи документ проведи документ",
          "проведи"
        ] do
      assert C.classify(text) == :other, text
    end
  end

  test "VC-4 a non-text, invalid UTF-8 or over-long transcript is :other before any work" do
    assert C.classify(nil) == :other
    assert C.classify(<<0xFF, 0xFE>>) == :other
    assert C.classify(String.duplicate("проведи документ ", 50)) == :other
  end

  test "VC-5 the lists are closed: no delete, cancel-document, reverse or approve command" do
    all = C.phrases() |> Map.values() |> List.flatten()
    assert length(all) == 16

    for word <- ~w(удали удалить сторно реверс одобри согласуй аннулируй) do
      refute Enum.any?(all, &String.contains?(&1, word))
    end

    refute Enum.any?(C.phrases().confirm, &(&1 in C.phrases().post))
  end

  test "VC-6 T-3627 the save command: the whole phrase only" do
    for text <- [
          "Сохрани",
          " сохрани   документ. ",
          "СОХРАНИТЬ ЧЕРНОВИК!",
          "Сақта",
          "жобаны сақта"
        ] do
      assert C.classify(text) == :save, text
    end

    for text <- [
          "сохрани документ и проведи документ",
          "пожалуйста сохрани",
          "заметка сохрани паспорт",
          "сохранить",
          "сохрани черновик"
        ] do
      assert C.classify(text) == :other, text
    end

    assert C.classify("проведи документ") == :post
  end
end
