defmodule Letflow.Modules.Assets.PrintText do
  @moduledoc """
  T-4734: the text helpers of the printed assets papers, shared by the acts
  (`Letflow.Modules.Assets.FormAct`), the count sheet (`CountSheetPrint`) and the official forms
  ДА-1 and ДА-3 (`FormDa1`, `FormDa3`). They were the helpers of the code-built act layout
  (`document_print.ex`, gone since T-4734) and keep their behaviour and their wording exactly.

  A number is the stored decimal text regrouped, never rounded; a time is the stored instant
  shifted by the zone offset the read gave, with the offset in brackets.
  """

  @doc """
  The text of a value: a binary as it is, `nil` as an empty text, anything else as its string.
  """
  @spec text(term()) :: String.t()
  def text(nil), do: ""
  def text(v) when is_binary(v), do: v
  def text(v), do: to_string(v)

  @doc """
  A stored plain decimal text regrouped for print: ru/kk `49 360,5` (no-break space, comma), en
  `49,360.5`; trailing zeros of the fraction are dropped, a value is never rounded; anything else
  is returned as stored.
  """
  @spec number(term(), :ru | :kk | :en) :: String.t()
  def number(value, lang) do
    str = text(value)

    case Regex.run(~r/\A(-?)(\d+)(?:\.(\d+))?\z/, str) do
      [_, sign, int, frac] -> group_number(sign, int, String.trim_trailing(frac, "0"), lang)
      [_, sign, int] -> group_number(sign, int, "", lang)
      _ -> str
    end
  end

  defp group_number(sign, int, frac, lang) do
    {group, point} = if lang == :en, do: {",", "."}, else: {" ", ","}

    grouped =
      int
      |> String.graphemes()
      |> Enum.reverse()
      |> Enum.chunk_every(3)
      |> Enum.map(&(&1 |> Enum.reverse() |> Enum.join()))
      |> Enum.reverse()
      |> Enum.join(group)

    sign <> grouped <> if(frac == "", do: "", else: point <> frac)
  end

  @doc """
  The time of a printed paper, localized like the UI plus the zone offset the stored instant was
  shifted by, in parentheses: `04-11-2026 10:00 (UTC+05:00)` (ru/kk), `2026-11-04 10:00 (UTC+05:00)`
  (en). A text that is not a time prints as stored.

  `key` is the offset to read (`names.offsets[key]`): the issued moment and the moment of the
  event are shifted by the offsets of their own instants.
  """
  @spec print_time(term(), map(), atom(), :ru | :kk | :en) :: String.t()
  def print_time(nil, _names, _key, _lang), do: ""

  def print_time(value, names, key, lang) do
    case to_utc(value) do
      {:ok, dt} ->
        offset = names |> Map.get(:offsets, %{}) |> Map.get(key, 0)
        shifted = DateTime.add(dt, offset, :second)
        pattern = if lang == :en, do: "%Y-%m-%d %H:%M", else: "%d-%m-%Y %H:%M"
        "#{Calendar.strftime(shifted, pattern)} (UTC#{offset_text(offset)})"

      :error ->
        text(value)
    end
  end

  defp offset_text(offset) do
    sign = if offset < 0, do: "-", else: "+"
    abs_off = abs(offset)
    "#{sign}#{abs_off |> div(3600) |> pad()}:#{abs_off |> rem(3600) |> div(60) |> pad()}"
  end

  defp to_utc(%DateTime{} = dt), do: {:ok, dt}

  defp to_utc(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, dt, _} -> {:ok, dt}
      _ -> :error
    end
  end

  defp to_utc(_), do: :error

  defp pad(n), do: n |> Integer.to_string() |> String.pad_leading(2, "0")
end
