defmodule Letflow.Modules.Stock.VoiceLines do
  @moduledoc """
  T-3629 (owner trial finding 10): «Добавь позицию <item> <qty> <unit>» appends ONE new document line.
  T-4946 (BP-STOCK-48): the same phrase in Kazakh and in English, which the help page already promises.
  Pure: no database, no network, no model. The item is found by `VoiceMatch` (the one matcher: code with
  dashes, digits and number words first, then name); the quantity by `VoiceMatch.number/1`.

  The lead-in of the phrase is a CLOSED list, in three languages. Russian is first; the Kazakh phrases
  are MACHINE DRAFTS (unchecked by a speaker, D-234), like the neighbours of `VoiceCommand`, and the
  English ones are plain:

  | Meaning | Russian | Kazakh (machine draft) | English |
  |---|---|---|---|
  | add a line | добавь(те) / добавить [еще] позицию; еще позицию; следующая позиция | жол қос; жолды қос; тағы бір жол | add line; add a line; add item; next line |

  The unit word may be said in the same language: `дана` (kk) and `piece`, `pieces`, `pcs` (en) mean
  `шт`; `kilogram`, `kilograms`, `kg` mean `кг`; `liter`, `litre`, `liters` mean `л`; `meter`,
  `meters` mean `м`. A quantity in a Kazakh or an English phrase is DIGITS only: `VoiceMatch.number/1`
  reads digits and the Russian number words, and this slice adds no Kazakh or English number word.

  `draft/3` answers the shape of the draft route plus `lines_version: 1` and `lines`, a list with ONE entry
  per phrase `%{status, quantity, unit, unit_said, candidates}`. `status`: `ok` (one item found),
  `choose` (several: `candidates` are the choices, never a silent pick), `no_quantity` (item found, no
  quantity said) or `not_found`. `unit` is the item's own unit; `unit_said` is the unit word the person
  said, or nil. The old single-item fields (`items`, `quantity`) are filled too, so a client that does not
  know `lines` still fills one line. An answer with no `lines_version` is the old shape.
  """

  alias Letflow.Modules.Stock.VoiceMatch

  @max_bytes 1_000

  # The lead-in of the phrase, per language (see the moduledoc). The transcript is bounded in bytes
  # BEFORE this regex runs (SF-01): the guard of `rest/1` is the first thing that happens.
  @intent ~r/
    \A\s*
    (?:
      (?:(?:добавь(?:те)?|добавить)\s+(?:еще\s+)?|еще\s+|следующ(?:ая|ую)\s+)позици(?:ю|я)
      |(?:жол(?:ды)?\s+қос|тағы\s+бір\s+жол)
      |(?:add\s+(?:a\s+)?(?:line|item)|next\s+line)
    )
    \s+(.+)\z
  /sux

  @unit_words %{
    # Russian
    "штук" => "шт",
    "штуки" => "шт",
    "штука" => "шт",
    "шт" => "шт",
    "килограмм" => "кг",
    "килограмма" => "кг",
    "килограммов" => "кг",
    "кг" => "кг",
    "литр" => "л",
    "литра" => "л",
    "литров" => "л",
    "л" => "л",
    "метр" => "м",
    "метра" => "м",
    "метров" => "м",
    "м" => "м",
    # Kazakh (machine draft)
    "дана" => "шт",
    # English
    "piece" => "шт",
    "pieces" => "шт",
    "pcs" => "шт",
    "kilogram" => "кг",
    "kilograms" => "кг",
    "kg" => "кг",
    "liter" => "л",
    "litre" => "л",
    "liters" => "л",
    "meter" => "м",
    "meters" => "м"
  }

  @doc """
  The words after the lead-in of the phrase («добавь позицию», «ещё позицию», «следующая позиция»,
  «жол қос», «жолды қос», «тағы бір жол», «add line», «add a line», «add item», «next line»), or nil.
  """
  @spec rest(term()) :: String.t() | nil
  def rest(transcript) when is_binary(transcript) and byte_size(transcript) <= @max_bytes do
    case Regex.run(@intent, normalize(transcript)) do
      [_, rest] -> rest
      _ -> nil
    end
  end

  def rest(_), do: nil

  @spec add_line?(term()) :: boolean()
  def add_line?(transcript), do: rest(transcript) != nil

  @doc "`items` are `%{id, code, name, base_unit}` (the caller's own active items)."
  @spec draft(String.t(), [map()], String.t() | nil) :: map()
  def draft(transcript, items, form_kind) do
    tokens = tokens(rest(transcript) || "")
    {unit_said, body} = split_unit(tokens)
    {found, quantity} = find(body, items) || {find_item(body, items), nil}
    units = Map.new(items, &{&1.id, Map.get(&1, :base_unit, "")})
    candidates = for c <- found.candidates, do: Map.put(c, :base_unit, Map.get(units, c.id, ""))
    status = status(candidates, found.match, quantity)

    line = %{
      status: status,
      quantity: quantity,
      unit: unit_of(candidates),
      unit_said: unit_said,
      candidates: candidates
    }

    %{
      kind: form_kind || "unknown",
      items: candidates,
      location: nil,
      to_location: nil,
      quantity: quantity,
      transcript: transcript,
      dropped: dropped(status, tokens),
      lines_version: 1,
      lines: [line]
    }
  end

  defp status([], _match, _q), do: "not_found"
  defp status([_, _ | _], _match, _q), do: "choose"
  defp status([_], _match, nil), do: "no_quantity"
  defp status([_], _match, _q), do: "ok"

  defp unit_of([one]), do: one.base_unit
  defp unit_of(_), do: nil

  defp dropped("not_found", tokens),
    do: [%{field: "item_codes", value: Enum.join(tokens, " "), reason: "unknown_item"}]

  defp dropped(_status, _tokens), do: []

  # The longest item text first: the quantity is the shortest valid tail after it.
  defp find(body, items) do
    n = length(body)

    Enum.find_value((n - 1)..1//-1, fn i ->
      {item_words, qty_words} = Enum.split(body, i)

      with {:ok, q} <- VoiceMatch.number(qty_words),
           false <- zero?(q),
           %{match: m} = found when m != "none" <- find_item(item_words, items) do
        {found, q}
      else
        _ -> nil
      end
    end)
  end

  defp find_item(words, items), do: VoiceMatch.match("item", Enum.join(words, " "), items)

  defp zero?(q), do: Decimal.eq?(Decimal.new(q), 0)

  defp split_unit(tokens) do
    case Enum.split(tokens, -1) do
      {[_ | _] = body, [last]} when is_map_key(@unit_words, last) -> {@unit_words[last], body}
      _ -> {nil, tokens}
    end
  end

  defp tokens(text) do
    text
    |> String.split(~r/\s+/u, trim: true)
    |> Enum.map(&String.replace(&1, ~r/[,;.!?]+\z/u, ""))
    |> Enum.reject(&(&1 == ""))
  end

  defp normalize(text), do: text |> String.downcase() |> String.replace("ё", "е")
end
