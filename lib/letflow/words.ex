defmodule Letflow.Words do
  @moduledoc """
  Russian words for a printed document: an amount of tenge, a date, and the form of a
  word that follows the gender of a person.

  HR build slice B4 (the design page `docs/bp/hr/h3-hiring.md`: section 6 "Print
  templates" and row B4 of its section 9): a PURE function, by the rule of thumb D-223
  ("no human, a function"): it holds no state, reads no tenant, writes nothing and
  touches no clock. The document templates (B6, B7) call it; the wording of a template
  stays the tenant's, because the KZ country pack ships the default text and the tenant
  edits its copy (D-268 item 5).

  Three capabilities, three functions:

    * `amount_in_words/1` -- 150_000 as "сто пятьдесят тысяч";
    * `date_in_words/1` -- `~D[2026-02-02]` as "02 февраля 2026 года";
    * `gender_form/3` -- "ознакомлен" or "ознакомлена", "гражданин" or "гражданинка".

  **The currency word is not here.** The amount function writes the words of the NUMBER
  only: "тенге" is the text of the template (the tenant may change it) and it is the word
  that would decline with the number.

  **The word itself is not here either.** `gender_form/3` picks the form of a word; the
  two forms are the template's text. Russian endings are irregular ("гражданин" ->
  "гражданинка" is not a rule), so the platform offers the choice and not a guess.

  **A refusal instead of half a number.** An amount that is not a whole number of tenge
  (a fraction, a float, a negative number, a number above 999 999 999 999 999 999) and a
  date that is not a `Date` are refused with a typed reason, so a template prints nothing
  rather than something wrong.

  The amount function writes any whole number, not only an amount of money: the same
  words serve a count of days (H4, H5).
  """

  # The biggest number the words cover: 999 999 999 999 999 999 (quadrillions).
  @max_amount 999_999_999_999_999_999

  @ones %{
    1 => "один",
    2 => "два",
    3 => "три",
    4 => "четыре",
    5 => "пять",
    6 => "шесть",
    7 => "семь",
    8 => "восемь",
    9 => "девять"
  }

  @teens %{
    0 => "десять",
    1 => "одиннадцать",
    2 => "двенадцать",
    3 => "тринадцать",
    4 => "четырнадцать",
    5 => "пятнадцать",
    6 => "шестнадцать",
    7 => "семнадцать",
    8 => "восемнадцать",
    9 => "девятнадцать"
  }

  @tens %{
    2 => "двадцать",
    3 => "тридцать",
    4 => "сорок",
    5 => "пятьдесят",
    6 => "шестьдесят",
    7 => "семьдесят",
    8 => "восемьдесят",
    9 => "девяносто"
  }

  @hundreds %{
    1 => "сто",
    2 => "двести",
    3 => "триста",
    4 => "четыреста",
    5 => "пятьсот",
    6 => "шестьсот",
    7 => "семьсот",
    8 => "восемьсот",
    9 => "девятьсот"
  }

  # The months in the genitive case, as a date reads them ("02 февраля 2026 года").
  @months [
    "января",
    "февраля",
    "марта",
    "апреля",
    "мая",
    "июня",
    "июля",
    "августа",
    "сентября",
    "октября",
    "ноября",
    "декабря"
  ]

  # The scales, the biggest first: the value of the scale, the three plural forms of its
  # word and the gender of its word (a thousand is feminine, the rest masculine).
  @scales [
    {1_000_000_000_000_000, ["квадриллион", "квадриллиона", "квадриллионов"], :masculine},
    {1_000_000_000_000, ["триллион", "триллиона", "триллионов"], :masculine},
    {1_000_000_000, ["миллиард", "миллиарда", "миллиардов"], :masculine},
    {1_000_000, ["миллион", "миллиона", "миллионов"], :masculine},
    {1_000, ["тысяча", "тысячи", "тысяч"], :feminine}
  ]

  @type gender :: :male | :female
  @type reason :: :invalid_amount | :invalid_date | :unknown_gender | :invalid_word

  @doc """
  The Russian words of a whole amount of tenge.

  `150_000` gives "сто пятьдесят тысяч", `1` gives "один", `0` gives "ноль". A `Decimal`
  is accepted when it is a whole number (a money field is a `Decimal`): `Decimal.new("150000.00")`
  gives the same words as `150_000`, and a fraction of a tenge is refused rather than
  rounded.

  A negative amount, a float, a string, `nil` and a number above #{@max_amount} are
  refused with `{:error, :invalid_amount}`.
  """
  @spec amount_in_words(integer() | Decimal.t()) :: {:ok, String.t()} | {:error, reason()}
  def amount_in_words(amount) do
    case whole_amount(amount) do
      {:ok, whole} when whole <= @max_amount -> {:ok, number_words(whole)}
      _ -> {:error, :invalid_amount}
    end
  end

  @doc """
  The Russian words of a date: `~D[2026-02-02]` gives "02 февраля 2026 года".

  The day carries its leading zero and the year stays in digits, as the examples of the
  owner print it. Only a `Date` is accepted: a `DateTime` is refused, because the day of
  a timestamp belongs to the time zone of the tenant and the caller must pick it.
  """
  @spec date_in_words(Date.t()) :: {:ok, String.t()} | {:error, reason()}
  def date_in_words(%Date{} = date) do
    day = date.day |> Integer.to_string() |> String.pad_leading(2, "0")
    {:ok, "#{day} #{month_name(date.month)} #{date.year} года"}
  end

  def date_in_words(_date), do: {:error, :invalid_date}

  @kk_ones %{
    1 => "бір",
    2 => "екі",
    3 => "үш",
    4 => "төрт",
    5 => "бес",
    6 => "алты",
    7 => "жеті",
    8 => "сегіз",
    9 => "тоғыз"
  }

  @kk_tens %{
    1 => "он",
    2 => "жиырма",
    3 => "отыз",
    4 => "қырық",
    5 => "елу",
    6 => "алпыс",
    7 => "жетпіс",
    8 => "сексен",
    9 => "тоқсан"
  }

  @kk_months [
    "қаңтар",
    "ақпан",
    "наурыз",
    "сәуір",
    "мамыр",
    "маусым",
    "шілде",
    "тамыз",
    "қыркүйек",
    "қазан",
    "қараша",
    "желтоқсан"
  ]

  @kk_scales [
    {1_000_000_000_000_000, "квадриллион"},
    {1_000_000_000_000, "триллион"},
    {1_000_000_000, "миллиард"},
    {1_000_000, "миллион"},
    {1_000, "мың"}
  ]

  @doc """
  The Kazakh words of a whole amount: `150_000` gives "бір жүз елу мың". Kazakh numerals do not
  decline with the gender or the number of the noun, so the words are one string. The same
  refusals as `amount_in_words/1`: a fraction, a negative number, a float or a number above
  #{@max_amount} answer `{:error, :invalid_amount}`.
  """
  @spec amount_in_words_kk(integer() | Decimal.t()) :: {:ok, String.t()} | {:error, reason()}
  def amount_in_words_kk(amount) do
    case whole_amount(amount) do
      {:ok, 0} -> {:ok, "нөл"}
      {:ok, whole} when whole <= @max_amount -> {:ok, kk_number(whole)}
      _ -> {:error, :invalid_amount}
    end
  end

  @doc """
  The Kazakh words of a date: `~D[2026-02-02]` gives "2026 жылғы 02 ақпан" (the order of a
  Kazakh date: the year, the day, the month). Only a `Date` is accepted.
  """
  @spec date_in_words_kk(Date.t()) :: {:ok, String.t()} | {:error, reason()}
  def date_in_words_kk(%Date{} = date) do
    day = date.day |> Integer.to_string() |> String.pad_leading(2, "0")
    {:ok, "#{date.year} жылғы #{day} #{Enum.at(@kk_months, date.month - 1)}"}
  end

  def date_in_words_kk(_date), do: {:error, :invalid_date}

  defp kk_number(number) do
    {parts, rest} =
      Enum.reduce(@kk_scales, {[], number}, fn {value, word}, {acc, rest} ->
        count = div(rest, value)

        if count > 0,
          do: {acc ++ [kk_group(count), word], rem(rest, value)},
          else: {acc, rest}
      end)

    (parts ++ if(rest > 0, do: [kk_group(rest)], else: []))
    |> Enum.reject(&(&1 == ""))
    |> Enum.join(" ")
  end

  # A group of up to three digits: the hundreds, the tens and the units.
  defp kk_group(group) do
    hundreds = div(group, 100)
    tens = div(rem(group, 100), 10)
    ones = rem(group, 10)

    [
      if(hundreds > 0,
        do: if(hundreds == 1, do: "", else: Map.fetch!(@kk_ones, hundreds) <> " ") <> "жүз"
      ),
      if(tens > 0, do: Map.fetch!(@kk_tens, tens)),
      if(ones > 0, do: Map.fetch!(@kk_ones, ones))
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" ")
  end

  @doc """
  The form of a word for a gender: the masculine form or the feminine one.

  `gender_form(:female, "ознакомлен", "ознакомлена")` gives "ознакомлена",
  `gender_form("male", "гражданин", "гражданинка")` gives "гражданин". The gender of the
  employee card is the string "male" or "female" (the field of the card), so both the
  atom and the string are accepted, in any case.

  A gender that is neither "male" nor "female" is refused with
  `{:error, :unknown_gender}`; a form that is not a non-empty string is refused with
  `{:error, :invalid_word}`.
  """
  @spec gender_form(gender() | String.t(), String.t(), String.t()) ::
          {:ok, String.t()} | {:error, reason()}
  def gender_form(gender, male_form, female_form) do
    with true <- valid_form?(male_form),
         true <- valid_form?(female_form),
         {:ok, gender} <- normalize_gender(gender) do
      {:ok, if(gender == :male, do: male_form, else: female_form)}
    else
      false -> {:error, :invalid_word}
      {:error, _reason} = error -> error
    end
  end

  # --- the amount ------------------------------------------------------------------------

  defp whole_amount(amount) when is_integer(amount) and amount >= 0, do: {:ok, amount}

  defp whole_amount(%Decimal{} = amount) do
    # A fraction of a tenge is refused, not rounded: a salary is a whole amount.
    if Decimal.integer?(amount) do
      {:ok, Decimal.to_integer(amount)}
    else
      {:error, :invalid_amount}
    end
  end

  defp whole_amount(_amount), do: {:error, :invalid_amount}

  defp number_words(0), do: "ноль"

  defp number_words(number) do
    number
    |> split_scales()
    |> Enum.map(fn {count, scale} -> scale_phrase(count, scale) end)
    |> Enum.reject(&(&1 == ""))
    |> Enum.join(" ")
  end

  # The number split into {count, scale} pairs, the biggest scale first; the units group
  # carries the scale `nil` and has no scale word.
  defp split_scales(number, scales \\ @scales)

  defp split_scales(number, []) do
    [{number, nil}]
  end

  defp split_scales(number, [{value, forms, gender} | rest]) do
    count = div(number, value)
    parts = if count == 0, do: [], else: [{count, {forms, gender}}]
    parts ++ split_scales(rem(number, value), rest)
  end

  defp scale_phrase(count, nil), do: group_words(count, :masculine)

  defp scale_phrase(count, {forms, gender}) do
    group_words(count, gender) <> " " <> scale_word(count, forms)
  end

  # The words of a group of three digits, in the gender of its scale word.
  defp group_words(count, gender) do
    hundreds = div(count, 100)
    rest = rem(count, 100)
    tens = div(rest, 10)
    ones = rem(rest, 10)

    [
      if(hundreds > 0, do: @hundreds[hundreds]),
      tens_words(tens, ones, gender)
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" ")
  end

  # The tens of a group: the teens carry their own ones ("одиннадцать"), the tens above
  # them carry the ones as a separate word ("двадцать один").
  defp tens_words(0, ones, gender), do: ones_words(ones, gender)
  defp tens_words(1, ones, _gender), do: @teens[ones]

  defp tens_words(tens, ones, gender) do
    [@tens[tens], ones_words(ones, gender)]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" ")
  end

  defp ones_words(0, _gender), do: nil
  defp ones_words(1, :feminine), do: "одна"
  defp ones_words(2, :feminine), do: "две"
  defp ones_words(ones, _gender), do: @ones[ones]

  # The form of the scale word for the count: one thousand, two thousands, five thousands.
  defp scale_word(count, [one, few, many]) do
    cond do
      rem(count, 10) == 1 and rem(count, 100) != 11 -> one
      rem(count, 10) in 2..4 and rem(count, 100) not in 12..14 -> few
      true -> many
    end
  end

  # --- the date --------------------------------------------------------------------------

  defp month_name(month), do: Enum.at(@months, month - 1)

  # --- the gender ------------------------------------------------------------------------

  defp normalize_gender(gender) when is_atom(gender), do: normalize_gender(Atom.to_string(gender))

  defp normalize_gender(gender) when is_binary(gender) do
    case String.downcase(String.trim(gender)) do
      "male" -> {:ok, :male}
      "female" -> {:ok, :female}
      _other -> {:error, :unknown_gender}
    end
  end

  defp normalize_gender(_gender), do: {:error, :unknown_gender}

  defp valid_form?(form), do: is_binary(form) and String.trim(form) != ""
end
