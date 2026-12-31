defmodule Letflow.Modules.Stock.VoiceDraft do
  @moduledoc """
  T-1341 / D2a (`docs/assets/voice-port-design.md` sections 4 and 5): parse the model's JSON answer and run
  the server check on it. Pure: no database, no network, no clock. The answer is never trusted.

  `parse_answer/1` accepts exactly the seven draft keys with the right types, else `{:error, :bad_answer}`
  (never a partial draft). The quantity is the one key whose type is not checked there: a quantity that is not
  a number is read and dropped by the check. `check/3` takes the parsed answer, the transcript and the catalog
  (`%{items: [...], locations: [...]}`, only the caller tenant's records, passed by the route of D2c) and
  returns the draft with a `dropped` list `[%{field, value, reason}]`. `value` is the model's raw value.

  Reasons: `unknown_kind`, `unknown_item`, `duplicate_item`, `unknown_location`, `location_not_said`,
  `to_location_not_transfer`, `negative_quantity`, `invalid_quantity` (a quantity that is not a number;
  REQ-739 criterion 5), `bad_quantity` (zero on a kind other than count; added
  by D2a, section 4 lists no reason for it) and `spelling_mismatch` (a letter said by its name that
  does not resolve to the item's article; GH 4828). Location words are tested before the code, so a code the
  tenant does not have with words absent from the phrase gives `location_not_said`.
  GH 4829 guard: a count with no stated quantity, or any entry with no quantity whose phrase is a question
  or a look-up request, is downgraded to kind `unknown` with no items (reasons `count_without_quantity`,
  `question_not_entry`).
  GH #4830: a non-transfer answer with an empty `location_*` and a place in `to_location_*` has that place
  moved to `location` (draft key `notice: "to_location_moved"`); with both set, `to_location` is dropped.
  Known gaps (design section 5): the quantity is not compared with the transcript; a wrong code with the
  right words is kept.
  """

  @keys ~w(kind item_codes location_words location_code to_location_words to_location_code quantity)
  @kinds ~w(receipt issue transfer count)

  @type dropped :: %{field: String.t(), value: term(), reason: String.t()}

  @spec parse_answer(term()) :: {:ok, map()} | {:error, :bad_answer}
  def parse_answer(text) when is_binary(text) do
    stripped = Regex.replace(~r/<think>.*?<\/think>/s, text, "")

    with [json] <- Regex.run(~r/\{.*\}/s, stripped),
         {:ok, %{} = map} <- Jason.decode(json),
         true <- Enum.sort(Map.keys(map)) == Enum.sort(@keys),
         true <- valid_types?(map) do
      {:ok, map}
    else
      _ -> {:error, :bad_answer}
    end
  end

  def parse_answer(_), do: {:error, :bad_answer}

  # The quantity type is not checked here: a value that is not a number is dropped by the check with the
  # reason `invalid_quantity`, not refused as a bad answer (REQ-739 criterion 1 and 5).
  defp valid_types?(m) do
    is_binary(m["kind"]) and
      is_list(m["item_codes"]) and Enum.all?(m["item_codes"], &is_binary/1) and
      Enum.all?(~w(location_words location_code to_location_words to_location_code), fn k ->
        is_nil(m[k]) or is_binary(m[k])
      end)
  end

  @doc """
  `form_kind` is the kind of the form the phone has open (or `nil`): when the model heard no kind word
  (`unknown`), the phrase is read as meant for that form, so its places and item are not dropped.

  A quantity that is not a number is not a parse error: the answer is read and the value is dropped with the
  reason `invalid_quantity` (REQ-739 criterion 5, the eighth reason of design section 4).
  """
  @spec check(map(), String.t(), map(), String.t() | nil) :: map()
  def check(answer, transcript, %{items: items, locations: locations}, form_kind \\ nil) do
    transcript = if is_binary(transcript), do: transcript, else: ""
    items = Enum.reject(items, &(Map.get(&1, :active) == false))
    locations = Enum.reject(locations, &(Map.get(&1, :active) == false))

    {kind, d1} = check_kind(answer["kind"])
    kind = if kind == "unknown" and form_kind in @kinds, do: form_kind, else: kind
    {kept_items, d2} = check_items(answer["item_codes"], items, transcript)

    # GH #4830: for a kind other than transfer the model sometimes puts the one place it heard into
    # `to_location_*`. When `location_*` is empty, that place is the location (notice `to_location_moved`).
    {answer, moved?} = move_to_location(answer, kind)

    {location, d3} =
      check_location(
        "location",
        answer["location_words"],
        answer["location_code"],
        transcript,
        locations
      )

    {to_location, d4} =
      if kind == "transfer" do
        check_location(
          "to_location",
          answer["to_location_words"],
          answer["to_location_code"],
          transcript,
          locations
        )
      else
        {nil, not_transfer(answer)}
      end

    {quantity, d5} = check_quantity(answer["quantity"], kind)

    draft = %{
      kind: kind,
      items: kept_items,
      location: location,
      to_location: to_location,
      quantity: quantity,
      transcript: transcript,
      dropped: d1 ++ d2 ++ d3 ++ d4 ++ d5
    }

    draft = if moved?, do: Map.put(draft, :notice, "to_location_moved"), else: draft
    guard_not_an_entry(draft)
  end

  defp move_to_location(answer, kind) when kind != "transfer" do
    if blank?(answer["location_words"]) and blank?(answer["location_code"]) and
         not (blank?(answer["to_location_words"]) and blank?(answer["to_location_code"])) do
      moved =
        Map.merge(answer, %{
          "location_words" => answer["to_location_words"],
          "location_code" => answer["to_location_code"],
          "to_location_words" => nil,
          "to_location_code" => nil
        })

      {moved, true}
    else
      {answer, false}
    end
  end

  defp move_to_location(answer, _kind), do: {answer, false}

  defp blank?(v), do: is_nil(v) or v == ""

  # GH 4829: a question or a request to look something up is not a stock entry, and a count needs a
  # stated counted quantity. Deterministic guard after the model: such a draft becomes `unknown` with no
  # items, places or quantity (the reason stays in `dropped`, so the screen can show a notice).
  defp guard_not_an_entry(%{kind: kind, quantity: nil} = draft) when kind != "unknown" do
    cond do
      question?(draft.transcript) -> downgrade(draft, "question_not_entry")
      kind == "count" -> downgrade(draft, "count_without_quantity")
      true -> draft
    end
  end

  defp guard_not_an_entry(draft), do: draft

  defp downgrade(draft, reason) do
    %{
      draft
      | kind: "unknown",
        items: [],
        location: nil,
        to_location: nil,
        quantity: nil,
        dropped: draft.dropped ++ [drop("kind", draft.kind, reason)]
    }
    |> Map.delete(:notice)
  end

  @question ~r/\?|(^|[^\p{L}])(сколько|посмотри|покажи|скажи|подскажи|проверь|узнай|какой|какая|какое|какие|где|қанша|қарашы|көрсет|айтшы|қандай|қайда)([^\p{L}]|$)/u

  defp question?(transcript), do: Regex.match?(@question, String.downcase(transcript))

  defp check_kind(kind) when kind in @kinds or kind == "unknown", do: {kind, []}
  defp check_kind(kind), do: {"unknown", [drop("kind", kind, "unknown_kind")]}

  defp check_items(codes, items, transcript) do
    spoken = spoken_letters(transcript)
    by_code = Map.new(items, &{&1.code, &1})

    {kept, _seen, dropped} =
      Enum.reduce(codes, {[], MapSet.new(), []}, fn code, {kept, seen, dropped} ->
        cond do
          MapSet.member?(seen, code) ->
            {kept, seen, [drop("item_codes", code, "duplicate_item") | dropped]}

          item = by_code[code] ->
            if spelling_matches?(code, spoken) do
              {[Map.take(item, [:id, :code, :name]) | kept], MapSet.put(seen, code), dropped}
            else
              {kept, seen, [drop("item_codes", code, "spelling_mismatch") | dropped]}
            end

          true ->
            {kept, seen, [drop("item_codes", code, "unknown_item") | dropped]}
        end
      end)

    {Enum.reverse(kept), Enum.reverse(dropped)}
  end

  defp check_location(_field, nil, nil, _transcript, _locations), do: {nil, []}

  defp check_location(field, words, code, transcript, locations) do
    cond do
      not said?(words, transcript) ->
        {nil, [drop(field, code || words, "location_not_said")]}

      loc = code && Enum.find(locations, &(&1.code == code)) ->
        {Map.take(loc, [:id, :code, :name]), []}

      true ->
        {nil, [drop(field, code || words, "unknown_location")]}
    end
  end

  # GH 4828: when the phrase spells letters ("бэ эл тэ эм ..."), the letters are matched exactly, never
  # fuzzily: a kept article must contain the spoken letter run in its code. A phrase with fewer than two
  # letter names in a row is not a spelling and is not checked here.
  @letter_names %{
    "а" => "A",
    "бэ" => "B",
    "цэ" => "C",
    "си" => "C",
    "дэ" => "D",
    "е" => "E",
    "эф" => "F",
    "гэ" => "G",
    "жэ" => "G",
    "аш" => "H",
    "и" => "I",
    "йот" => "J",
    "джей" => "J",
    "ка" => "K",
    "эл" => "L",
    "эм" => "M",
    "эн" => "N",
    "о" => "O",
    "пэ" => "P",
    "ку" => "Q",
    "эр" => "R",
    "эс" => "S",
    "тэ" => "T",
    "у" => "U",
    "вэ" => "V",
    "икс" => "X",
    "игрек" => "Y",
    "вай" => "Y",
    "зэт" => "Z",
    "дабл-ю" => "W",
    "дубль-вэ" => "W"
  }

  @doc "The one table of Russian letter names (also read by `VoiceMatch`, T-3567)."
  @spec letter_names() :: %{String.t() => String.t()}
  def letter_names, do: @letter_names

  defp spoken_letters(transcript) do
    transcript
    |> String.downcase()
    |> String.replace("ё", "е")
    |> String.replace("вэ двойное", "дубль-вэ")
    |> String.split(~r/[^\p{L}\-]+/u, trim: true)
    |> Enum.map(&Map.get(@letter_names, &1))
    |> Enum.chunk_by(&is_nil/1)
    |> Enum.reject(&(hd(&1) == nil))
    |> Enum.map(&Enum.join/1)
    |> Enum.max_by(&String.length/1, fn -> "" end)
    |> case do
      run when byte_size(run) >= 2 -> run
      _ -> nil
    end
  end

  defp spelling_matches?(_code, nil), do: true

  defp spelling_matches?(code, spoken) do
    letters = code |> String.upcase() |> String.replace(~r/[^A-Z]/, "")
    String.contains?(letters, spoken)
  end

  defp not_transfer(answer) do
    case answer["to_location_code"] || answer["to_location_words"] do
      nil -> []
      value -> [drop("to_location", value, "to_location_not_transfer")]
    end
  end

  defp said?(words, transcript) when is_binary(words) do
    w = normalize(words)
    w != "" and String.contains?(normalize(transcript), w)
  end

  defp said?(_, _), do: false

  defp normalize(text) do
    text |> String.downcase() |> String.replace("ё", "е") |> String.replace(~r/\s+/u, "")
  end

  defp check_quantity(nil, _kind), do: {nil, []}

  # A quantity that is not a number (the text "80", a boolean) is dropped with the reason
  # `invalid_quantity`; the raw value of the model is kept in the dropped entry.
  defp check_quantity(q, _kind) when not is_number(q) do
    {nil, [drop("quantity", q, "invalid_quantity")]}
  end

  defp check_quantity(q, kind) do
    d = if is_float(q), do: Decimal.from_float(q), else: Decimal.new(q)

    cond do
      Decimal.negative?(d) -> {nil, [drop("quantity", text(d), "negative_quantity")]}
      Decimal.eq?(d, 0) and kind != "count" -> {nil, [drop("quantity", text(d), "bad_quantity")]}
      true -> {text(d), []}
    end
  end

  defp text(d), do: d |> Decimal.normalize() |> Decimal.to_string(:normal)

  defp drop(field, value, reason), do: %{field: field, value: value, reason: reason}
end
