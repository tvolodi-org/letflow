defmodule Letflow.Modules.Stock.VoiceCommand do
  @moduledoc """
  T-3580 (POST BY VOICE part A, owner D-232 / D-234; design `docs/voice-panel-first-use.md` section 12
  and `docs/sr8-web-form-voice.md` A13): the closed grammar of the post-by-voice dialogue. Pure.

  The WHOLE transcript, after lower case, `ё` read as `е`, punctuation dropped and single spaces,
  must equal one phrase of a closed list: no substring, no model. Russian is first; the Kazakh
  phrases are MACHINE DRAFTS (unchecked by a speaker, D-234) and are not polished here.

  | Meaning | Russian | Kazakh (machine draft) |
  |---|---|---|
  | command: post | проведи документ; провести документ | құжатты өткіз |
  | command: save the draft (T-3627) | сохрани; сохрани документ; сохранить черновик | сақта; құжатты сақта; жобаны сақта |
  | confirm | подтверждаю | растаймын |
  | cancel | отмена; нет | болдырмау; бас тарту; жоқ |

  "Да" and "иә" do NOT confirm, and the confirmation word is never a command word. There is no
  command to delete, cancel, reverse or approve another person's work: the list is closed and a test
  pins it.

  The transcript is bounded in bytes BEFORE any per-character work (SF-01).
  """

  @max_bytes 120

  @post ["проведи документ", "провести документ", "құжатты өткіз"]
  @save [
    "сохрани",
    "сохрани документ",
    "сохранить черновик",
    "сақта",
    "құжатты сақта",
    "жобаны сақта"
  ]
  @confirm ["подтверждаю", "растаймын"]
  @cancel ["отмена", "нет", "болдырмау", "бас тарту", "жоқ"]

  @doc "The closed lists, for the test that pins them."
  @spec phrases() :: %{
          post: [String.t()],
          save: [String.t()],
          confirm: [String.t()],
          cancel: [String.t()]
        }
  def phrases, do: %{post: @post, save: @save, confirm: @confirm, cancel: @cancel}

  @doc "`:post`, `:save`, `:confirm`, `:cancel` or `:other` for a transcript."
  @spec classify(term()) :: :post | :save | :confirm | :cancel | :other
  def classify(transcript) do
    case normalize(transcript) do
      {:ok, phrase} when phrase in @post -> :post
      {:ok, phrase} when phrase in @save -> :save
      {:ok, phrase} when phrase in @confirm -> :confirm
      {:ok, phrase} when phrase in @cancel -> :cancel
      _ -> :other
    end
  end

  @doc "The normalised phrase, `:error` for a non-text or an over-long transcript."
  @spec normalize(term()) :: {:ok, String.t()} | :error
  def normalize(text) when is_binary(text) and byte_size(text) <= @max_bytes do
    if String.valid?(text) do
      phrase =
        text
        |> :unicode.characters_to_nfc_binary()
        |> String.downcase()
        |> String.replace("ё", "е")
        |> String.replace(~r/[^\p{L}\p{N}]+/u, " ")
        |> String.trim()

      {:ok, phrase}
    else
      :error
    end
  end

  def normalize(_other), do: :error
end
