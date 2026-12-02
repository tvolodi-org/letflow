defmodule Letflow.Modules.Stock.VoiceMatch do
  @moduledoc """
  T-3567 / SR-8 A10: the ONE matcher of a spoken phrase against a field's records, for both clients.
  Pure: no database, no network, no clock, no model.

  It extends the rule of `VoiceDraft` (the letter names come from `VoiceDraft.letter_names/0`, the
  same table as the model prompt) and never decides alone:

    1. CODE: letter names, zone words (`@zone_words`: a table that can become a company setting) and
       number words become a code. Both sides are upper-cased, Cyrillic look-alikes made Latin, spaces
       and dashes dropped, leading zeros of a digit run dropped ("A-01" = "A1"). "справа и два" =
       `RI2`. Two records with one code are both candidates (`match: "code"`, two candidates).
    2. No code match: name search (every spoken word occurs in the name), then a fuzzy pass.

  `match` is `"code"` (exact code; ONE candidate means the client may select it by itself), `"name"`
  (candidates by name) or `"none"`. Never a silent pick: at most 5 candidates `%{id, code, name,
  score}`. Records are `%{id:, code:, name:}`, already filtered to what the caller may list.
  """

  alias Letflow.Modules.Stock.VoiceDraft

  @max_candidates 5
  @max_bytes 1_000
  @fuzzy_min 0.85

  # Zone words: слева L, справа R, прямо D (Russian and Kazakh). Kazakh two-word forms are joined first.
  @zone_words %{
    "слева" => "L",
    "справа" => "R",
    "прямо" => "D",
    "сол" => "L",
    "оң" => "R",
    "тура" => "D"
  }
  @zone_fillers ["жақ", "жағы"]

  @units %{
    "ноль" => 0,
    "нуль" => 0,
    "один" => 1,
    "одна" => 1,
    "два" => 2,
    "две" => 2,
    "три" => 3,
    "четыре" => 4,
    "пять" => 5,
    "шесть" => 6,
    "семь" => 7,
    "восемь" => 8,
    "девять" => 9,
    "нөл" => 0,
    "бір" => 1,
    "екі" => 2,
    "үш" => 3,
    "төрт" => 4,
    "бес" => 5,
    "алты" => 6,
    "жеті" => 7,
    "сегіз" => 8,
    "тоғыз" => 9
  }
  @teens %{
    "десять" => 10,
    "одиннадцать" => 11,
    "двенадцать" => 12,
    "тринадцать" => 13,
    "четырнадцать" => 14,
    "пятнадцать" => 15,
    "шестнадцать" => 16,
    "семнадцать" => 17,
    "восемнадцать" => 18,
    "девятнадцать" => 19,
    "он" => 10
  }
  @tens %{
    "двадцать" => 20,
    "тридцать" => 30,
    "сорок" => 40,
    "пятьдесят" => 50,
    "шестьдесят" => 60,
    "семьдесят" => 70,
    "восемьдесят" => 80,
    "девяносто" => 90
  }
  @hundreds %{
    "сто" => 100,
    "двести" => 200,
    "триста" => 300,
    "четыреста" => 400,
    "пятьсот" => 500,
    "шестьсот" => 600,
    "семьсот" => 700,
    "восемьсот" => 800,
    "девятьсот" => 900
  }

  @look_alikes %{
    "А" => "A",
    "В" => "B",
    "Е" => "E",
    "К" => "K",
    "М" => "M",
    "Н" => "H",
    "О" => "O",
    "Р" => "P",
    "С" => "C",
    "Т" => "T",
    "Х" => "X",
    "У" => "Y"
  }

  @doc "Match `transcript` against `records` for `target`. See the moduledoc."
  @spec match(String.t(), String.t(), [map()]) :: map()
  def match(target, transcript, records) when is_binary(transcript) and is_list(records) do
    if target == "note" or byte_size(transcript) > @max_bytes do
      result("none", [])
    else
      run(transcript, records)
    end
  end

  @doc """
  T-3629: a quantity SPOKEN as digits ("15", "2,5") or as number words ("пятнадцать", "триста пятьдесят")
  from already-split lower-case words. One number only ("четыре пятнадцать" is `:error`). Same number
  words as the code reader above, so the two never disagree.
  """
  @spec number([String.t()]) :: {:ok, String.t()} | :error
  def number([word]) when is_binary(word) do
    if Regex.match?(~r/\A\d{1,9}([.,]\d{1,3})?\z/, word),
      do: {:ok, String.replace(word, ",", ".")},
      else: number_words([word])
  end

  def number([_ | _] = words), do: number_words(words)
  def number(_), do: :error

  defp number_words(words) do
    parts = Enum.map(words, &classify/1)

    with true <- Enum.all?(parts, &match?({:num, _, _}, &1)),
         [one] <- fold_numbers(parts, []) do
      {:ok, one}
    else
      _ -> :error
    end
  end

  defp run(transcript, records) do
    words = words(transcript)
    spoken = spoken_code(words)

    exact =
      if spoken, do: Enum.filter(records, &(code_key(&1.code) == code_key(spoken))), else: []

    cond do
      exact != [] ->
        result("code", exact |> Enum.map(&{&1, 1.0}) |> top())

      (found = name_search(words, records)) != [] ->
        result("name", top(found))

      true ->
        result("none", [])
    end
  end

  defp result(kind, scored) do
    %{
      match: kind,
      candidates:
        Enum.map(scored, fn {r, score} ->
          %{id: r.id, code: r.code, name: r.name, score: Float.round(score * 1.0, 2)}
        end)
    }
  end

  defp top(scored) do
    scored
    |> Enum.sort_by(fn {r, score} -> {-score, to_string(r.code), to_string(r.id)} end)
    |> Enum.take(@max_candidates)
  end

  # -- code ----------------------------------------------------------------------------------------

  defp words(transcript) do
    transcript
    |> String.downcase()
    |> String.replace("ё", "е")
    |> String.replace("вэ двойное", "дубль-вэ")
    |> String.split(~r/[^\p{L}\p{N}\-]+/u, trim: true)
    |> Enum.flat_map(fn w ->
      if Map.has_key?(VoiceDraft.letter_names(), w), do: [w], else: String.split(w, "-")
    end)
    |> Enum.reject(&(&1 == ""))
    |> Enum.reject(&(&1 in @zone_fillers))
  end

  # The code the phrase spells, or nil when any word is not a letter name, zone word, number word or
  # a letter/digit token (then the phrase is a name, not a code).
  defp spoken_code([]), do: nil

  defp spoken_code(words) do
    parts = Enum.map(words, &classify/1)

    if Enum.any?(parts, &(&1 == :word)), do: nil, else: parts |> fold_numbers([]) |> Enum.join()
  end

  defp classify(word) do
    letters = VoiceDraft.letter_names()

    cond do
      Map.has_key?(@zone_words, word) ->
        {:text, @zone_words[word]}

      Map.has_key?(@hundreds, word) ->
        {:num, @hundreds[word], :h}

      Map.has_key?(@tens, word) ->
        {:num, @tens[word], :t}

      Map.has_key?(@teens, word) ->
        {:num, @teens[word], :teen}

      Map.has_key?(@units, word) ->
        {:num, @units[word], :u}

      Map.has_key?(letters, word) ->
        {:text, letters[word]}

      Regex.match?(~r/\A[\p{L}\p{N}]+\z/u, word) and Regex.match?(~r/\p{N}/u, word) ->
        {:text, latin(word)}

      Regex.match?(~r/\A[a-z]+\z/, word) ->
        {:text, String.upcase(word)}

      Regex.match?(~r/\A[а-я]+\z/u, word) and look_alike_only?(word) ->
        {:text, latin(word)}

      true ->
        :word
    end
  end

  defp look_alike_only?(word), do: latin(word) =~ ~r/\A[A-Z]+\z/

  # "триста пятьдесят" = 350: a hundred may be followed by tens, a teen or a unit; tens by a unit.
  defp fold_numbers([], acc), do: Enum.reverse(acc)

  defp fold_numbers([{:num, v, class} | rest], acc), do: fold_run(rest, v, class, acc)
  defp fold_numbers([{:text, t} | rest], acc), do: fold_numbers(rest, [t | acc])

  defp fold_run([{:num, v, next} = token | rest], sum, last, acc) do
    if allowed?(last, next),
      do: fold_run(rest, sum + v, next, acc),
      else: fold_numbers([token | rest], [Integer.to_string(sum) | acc])
  end

  defp fold_run(rest, sum, _last, acc), do: fold_numbers(rest, [Integer.to_string(sum) | acc])

  defp allowed?(:h, next), do: next in [:t, :teen, :u]
  defp allowed?(:t, :u), do: true
  defp allowed?(_, _), do: false

  defp latin(text) do
    text
    |> String.upcase()
    |> String.graphemes()
    |> Enum.map_join(&Map.get(@look_alikes, &1, &1))
  end

  # The comparison key of a code: upper-case, look-alikes Latin, only letters and digits, no leading
  # zeros in a digit run.
  defp code_key(code) when is_binary(code) do
    code
    |> latin()
    |> String.replace(~r/[^\p{L}\p{N}]/u, "")
    |> String.replace(~r/(?<=\D|^)0+(?=\d)/, "")
  end

  defp code_key(_), do: ""

  # -- name ----------------------------------------------------------------------------------------

  defp name_search([], _records), do: []

  defp name_search(words, records) do
    named = for r <- records, is_binary(r.name), do: {r, norm(r.name)}

    exact =
      for {r, name} <- named, Enum.all?(words, &String.contains?(name, &1)) do
        {r, min(1.0, Enum.sum(Enum.map(words, &String.length/1)) / max(String.length(name), 1))}
      end

    if exact != [],
      do: Enum.map(exact, fn {r, s} -> {r, max(s, 0.5)} end),
      else: fuzzy(words, named)
  end

  defp fuzzy(words, named) do
    spoken = Enum.join(words, " ")

    for {r, name} <- named,
        score = best_jaro(spoken, name),
        score >= @fuzzy_min,
        do: {r, score * 0.5}
  end

  defp best_jaro(spoken, name) do
    [name | String.split(name, " ", trim: true)]
    |> Enum.map(&String.jaro_distance(spoken, &1))
    |> Enum.max()
  end

  defp norm(text), do: text |> String.downcase() |> String.replace("ё", "е")
end
