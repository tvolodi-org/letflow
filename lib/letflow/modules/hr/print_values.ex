defmodule Letflow.Modules.Hr.PrintValues do
  @moduledoc """
  T-4437 (HR slice H3, build task B6; design `docs/bp/hr/h3-hiring.md` section 6): the values the
  printed forms of the hiring carry -- the helpers the two print mappers share
  (`Letflow.Modules.Hr.OrderPrint` and `Letflow.Modules.Hr.CardPrint`), so a value is computed
  once and both mappers print it the same way.

  T-4438 (HR slice H3, build task B7) adds the salary of the contract to them: the labour
  contract prints the salary the same way as the hiring order (the figures and the Russian
  words of the SAME amount), so the helper lives here and not in one of the two mappers.

  Nothing is invented: a value the platform does not hold prints blank. The WORDING of a form is
  the template's text (the message catalog `priv/print_forms/messages.json`), so the tenant's own
  copy carries it and this module only reads it.

    * `full_name/1` -- the surname, the name and the patronymic of a card;
    * `name_of/3` -- the name of a record (a position, a unit), blank when it is not held;
    * `date_words/1` -- a date in Russian words ("02 февраля 2026 года"), the wording the
      examples of the owner print (design section 6, "Russian words");
    * `salary_text/1` -- the salary as the figures of a form, blank when it is not held;
    * `salary_words/1` -- the salary in Russian words: the whole tenge in words and the tiyn in
      digits, so the words and the figures state the SAME amount (T-4437, T-4438: the order
      and the contract print the salary the same way);
    * `word_of/2` -- the wording of a catalog key in the language of the print;
    * `text/1` -- a text value, blank when it is not one.

  T-4459 (HR slice H5, build task H5-4) adds the values of the two leave templates: the name of
  a leave type in the wording of the template (`type_name/2`), the counted days in figures and in
  Russian words (`days_text/1`, `days_words/1`) and the position and the unit of the employee of a
  card (`position_of/3`, `unit_of/2`). The wording of a leave type is the template's text, so the
  tenant's own copy carries it.
  """

  alias Letflow.Documents.FormPrint
  alias Letflow.Modules.ReadApi
  alias Letflow.Words

  @doc "The full name of a card: the surname, the name and the patronymic."
  @spec full_name(map()) :: String.t()
  def full_name(card) do
    [card["surname"], card["name"], card["patronymic"]]
    |> Enum.filter(&is_binary/1)
    |> Enum.join(" ")
  end

  @doc "The name of a record of a type, or an empty text when the platform does not hold it."
  @spec name_of(String.t(), term(), String.t()) :: String.t()
  def name_of(prefix, id, type) when is_binary(prefix) and is_binary(id) do
    case ReadApi.lookup(prefix, id, [type]) do
      {:ok, record} -> text(record["name"])
      _ -> ""
    end
  end

  def name_of(_prefix, _id, _type), do: ""

  @doc """
  The date of a form in Russian words ("02 февраля 2026 года"), blank when the value is not a
  date.
  """
  @spec date_words(term()) :: String.t()
  def date_words(value), do: date_words(value, "ru")

  @doc """
  The date of a form in the words of the print language (`ru` or `kk`): a Kazakh print carries
  no Russian word ("2026 жылғы 02 ақпан"). Any other language reads as Russian.
  """
  @spec date_words(term(), String.t()) :: String.t()
  def date_words(value, lang) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, day} ->
        # `date_in_words/1` answers `{:ok, _}` for every date (its error branch is for a value
        # that is not a date), so the word is the second element of the answer.
        if lang == "kk",
          do: elem(Words.date_in_words_kk(day), 1),
          else: elem(Words.date_in_words(day), 1)

      _ ->
        ""
    end
  end

  def date_words(_value, _lang), do: ""

  @doc """
  The salary as the FIGURES of a form: the stored amount as a plain text.

  The store keeps the amount as it was written (a JSON number, a decimal or a text amount), so
  every form of it is printed.
  """
  @spec salary_text(term()) :: String.t()
  def salary_text(%Decimal{} = value), do: Decimal.to_string(value, :normal)
  def salary_text(value) when is_binary(value), do: value
  def salary_text(value) when is_integer(value), do: Integer.to_string(value)

  def salary_text(value) when is_float(value),
    do: Decimal.to_string(Decimal.from_float(value), :normal)

  def salary_text(_value), do: ""

  @doc """
  The salary in Russian words: the whole tenge in words and the tiyn (a hundredth of a tenge) in
  digits, so the words and the figures state the SAME amount.

  A fraction of a tenge cannot be stated in words, so it is refused and the words stay blank:
  nothing is invented and no amount is rounded. The tenge is truncated, never rounded up, and
  the tiyn that was cut off is printed after it -- `Letflow.Words.amount_in_words/1` refuses a
  fraction of a tenge.
  """
  @spec salary_words(term()) :: String.t()
  def salary_words(value), do: salary_words(value, "ru")

  @doc """
  The salary in the words of the print language (`ru` or `kk`): the Kazakh print carries the
  Kazakh numerals and the Kazakh word of the tiyn part ("теңге ... тиын"), no Russian word.
  """
  @spec salary_words(term(), String.t()) :: String.t()
  def salary_words(value, lang) do
    case decimal(value) do
      nil ->
        ""

      amount ->
        case whole_and_tiyn(amount) do
          {:ok, whole, tiyn} ->
            case number_in_words(whole, lang) do
              {:ok, words} -> words_with_tiyn(words, tiyn, lang)
              {:error, _} -> ""
            end

          :error ->
            ""
        end
    end
  end

  # The amount as its whole tenge and its tiyn (a hundredth of a tenge). An amount finer than a
  # tiyn cannot be stated in words, so it is refused and the words stay blank.
  defp whole_and_tiyn(amount) do
    hundredths = Decimal.mult(amount, 100)

    if Decimal.integer?(hundredths) do
      tiyn = rem(Decimal.to_integer(hundredths), 100)
      {:ok, div(Decimal.to_integer(hundredths), 100), tiyn}
    else
      :error
    end
  end

  # The words of the amount: the whole tenge in words and the tiyn in digits. A whole amount has
  # no tiyn, so it carries the words of the tenge alone.
  defp words_with_tiyn(words, 0, _lang), do: words

  defp words_with_tiyn(words, tiyn, lang) do
    currency = if lang == "kk", do: " теңге ", else: " тенге "
    words <> currency <> String.pad_leading(Integer.to_string(tiyn), 2, "0") <> " тиын"
  end

  defp number_in_words(number, "kk"), do: Words.amount_in_words_kk(number)
  defp number_in_words(number, _lang), do: Words.amount_in_words(number)

  defp decimal(%Decimal{} = value), do: value
  defp decimal(value) when is_integer(value), do: Decimal.new(value)
  defp decimal(value) when is_float(value), do: Decimal.from_float(value)

  defp decimal(value) when is_binary(value) do
    case Decimal.parse(value) do
      {decimal, ""} -> decimal
      _ -> nil
    end
  end

  defp decimal(_value), do: nil

  @doc "The wording of a catalog key in the language of the print (`ru` or `kk`)."
  @spec word_of(String.t(), String.t()) :: String.t()
  def word_of(key, lang) do
    case FormPrint.catalog()[key] do
      %{"ru" => ru, "kk" => kk} -> if lang == "kk", do: kk, else: ru
      _ -> ""
    end
  end

  @doc "A text value, or an empty text when it is not one."
  @spec text(term()) :: String.t()
  def text(value) when is_binary(value), do: value
  def text(_value), do: ""

  @doc """
  The name of a leave type in the wording of the template (`ru` or `kk`): the three types of the
  leave slice (`annual_leave`, `unpaid_leave`, `study_leave`). An unknown type prints blank: the
  platform states no name it does not hold.
  """
  @spec type_name(term(), String.t()) :: String.t()
  def type_name("annual_leave", lang), do: word_of("hr_leave.type_annual", lang)
  def type_name("unpaid_leave", lang), do: word_of("hr_leave.type_unpaid", lang)
  def type_name("study_leave", lang), do: word_of("hr_leave.type_study", lang)
  def type_name(_type, _lang), do: ""

  @doc """
  Whether a filled leave print leaves out the leave-pay clause (`hide_if` of the two layouts):
  true for the two types that are not annual paid leave. No type (the empty print) keeps it.
  """
  @spec no_pay_clause?(term()) :: boolean()
  def no_pay_clause?(type), do: type in ["unpaid_leave", "study_leave"]

  @doc "The counted days of a leave as a plain text; blank when the platform holds no count."
  @spec days_text(term()) :: String.t()
  def days_text(days) when is_integer(days), do: Integer.to_string(days)
  def days_text(_days), do: ""

  @doc """
  The counted days of a leave in Russian words ("одиннадцать"). The word of the unit ("дней") is
  the text of the template, so the tenant's own copy carries it; the words of the number are the
  same words an amount uses.
  """
  @spec days_words(term()) :: String.t()
  def days_words(days), do: count_words(days)

  @doc """
  A whole number in Russian words ("три"): the words of a count of a contract (the months of a
  probation, REQ-960 slice 1). The word of the unit is the text of the template, so the tenant's
  own copy carries it. A count the platform holds no number for prints blank: nothing is invented.
  """
  @spec count_words(term()) :: String.t()
  def count_words(count), do: count_words(count, "ru")

  @doc "A whole number in the words of the print language (`ru` or `kk`)."
  @spec count_words(term(), String.t()) :: String.t()
  def count_words(count, lang) when is_integer(count) do
    case number_in_words(count, lang) do
      {:ok, words} -> words
      {:error, _} -> ""
    end
  end

  def count_words(_count, _lang), do: ""

  @employee_names ~w(employee_personal_email employee_bank_name employee_bank_bik
                     employee_bank_account employee_residence_address)

  @doc "The template names of the facts `employee_facts/1` supplies."
  @spec employee_names() :: [String.t()]
  def employee_names, do: @employee_names

  @doc """
  The personal facts of the employee of a card as template values: the personal e-mail, the bank
  with its BIK and the account, the residence address. ONLY a print of a caller who reads the card may add
  them; a fact the card does not hold is empty.
  """
  @spec employee_facts(map()) :: map()
  def employee_facts(card) when is_map(card) do
    %{
      "employee_personal_email" => text(card["personal_email"]),
      "employee_bank_name" => text(card["bank_name"]),
      "employee_bank_bik" => text(card["bank_bik"]),
      "employee_bank_account" => text(card["bank_account"]),
      "employee_residence_address" => text(card["residence_address"])
    }
  end

  @doc """
  The term of a contract DERIVED from its first and last day (both included): the length in words
  (`ru` or `kk`) and the first and last day of the automatic renewal, which follows the last day
  and lasts the same term (clause 6.3.1 of the contract), and of the second renewal, which follows
  the first one by the same rule. `years` is the length in years when the
  term is a whole number of years, else `nil`. `:none` without two dates in order.
  """
  @spec term(term(), term(), String.t()) ::
          {:ok,
           %{
             words: String.t(),
             years: pos_integer() | nil,
             renewal_start: String.t(),
             renewal_end: String.t(),
             renewal2_start: String.t(),
             renewal2_end: String.t()
           }}
          | :none
  def term(start_date, end_date, lang) do
    with {:ok, first} <- iso(start_date),
         {:ok, last} <- iso(end_date),
         false <- Date.compare(last, first) == :lt do
      next = Date.add(last, 1)
      months = whole_months(first, next)
      days = Date.diff(next, Date.shift(first, month: months))
      renewal_end = last_day(next, months, days)
      next2 = Date.add(renewal_end, 1)

      {:ok,
       %{
         words: term_words(div(months, 12), rem(months, 12), days, lang),
         years: whole_years(months, days),
         renewal_start: Date.to_iso8601(next),
         renewal_end: Date.to_iso8601(renewal_end),
         renewal2_start: Date.to_iso8601(next2),
         renewal2_end: Date.to_iso8601(last_day(next2, months, days))
       }}
    else
      _ -> :none
    end
  end

  # The last day of a term of `months` and `days` that begins on `first`.
  defp last_day(first, months, days),
    do: first |> Date.shift(month: months, day: days) |> Date.add(-1)

  defp whole_years(months, 0) when months > 0 and rem(months, 12) == 0, do: div(months, 12)
  defp whole_years(_months, _days), do: nil

  defp iso(value) when is_binary(value), do: Date.from_iso8601(value)
  defp iso(_), do: :error

  # The most whole months from `first` that do not pass `next`.
  defp whole_months(first, next) do
    months = (next.year - first.year) * 12 + next.month - first.month

    if Date.compare(Date.shift(first, month: months), next) == :gt,
      do: months - 1,
      else: months
  end

  defp term_words(years, months, days, lang) do
    [{years, :year}, {months, :month}, {days, :day}]
    |> Enum.reject(fn {n, _} -> n == 0 end)
    |> Enum.map_join(" ", fn {n, unit} -> count_words(n, lang) <> " " <> unit(unit, n, lang) end)
  end

  defp unit(:year, _n, "kk"), do: "жыл"
  defp unit(:month, _n, "kk"), do: "ай"
  defp unit(:day, _n, "kk"), do: "күн"
  defp unit(:year, n, _), do: plural(n, "год", "года", "лет")
  defp unit(:month, n, _), do: plural(n, "месяц", "месяца", "месяцев")
  defp unit(:day, n, _), do: plural(n, "день", "дня", "дней")

  defp plural(n, one, few, many) do
    cond do
      rem(n, 100) in 11..14 -> many
      rem(n, 10) == 1 -> one
      rem(n, 10) in 2..4 -> few
      true -> many
    end
  end

  @doc """
  The name of a position in the language of the print (T-5367): its `name_kk` for `kk`, its
  `name_ru` otherwise, and the position's `name` when that one is empty. Blank when the platform
  holds no such position.
  """
  @spec position_name(String.t(), term(), String.t()) :: String.t()
  def position_name(prefix, id, lang) when is_binary(prefix) and is_binary(id) do
    case ReadApi.lookup(prefix, id, ["org_position"]) do
      {:ok, position} ->
        own = text(position[if(lang == "kk", do: "name_kk", else: "name_ru")])
        if String.trim(own) == "", do: text(position["name"]), else: own

      _ ->
        ""
    end
  end

  def position_name(_prefix, _id, _lang), do: ""

  @doc "Whether the position is marked materially liable now (read when a contract is posted)."
  @spec materially_liable?(String.t(), term()) :: boolean()
  def materially_liable?(prefix, id) when is_binary(prefix) and is_binary(id) do
    match?(
      {:ok, %{"materially_liable" => true}},
      ReadApi.lookup(prefix, id, ["org_position"])
    )
  end

  def materially_liable?(_prefix, _id), do: false

  @doc """
  The sentence of the material liability of a contract (the owner's wording, the catalog holds it):
  empty when the contract is not marked or names no position.
  """
  @spec material_liability(term(), String.t(), String.t()) :: String.t()
  def material_liability(true, position, lang) when is_binary(position) and position != "",
    do: String.replace(word_of("hr_contract.material_liability", lang), "<position>", position)

  def material_liability(_marked, _position, _lang), do: ""

  @doc "The position of the employee of a card; blank when the platform holds none."
  @spec position_of(String.t(), map(), String.t()) :: String.t()
  def position_of(prefix, card, lang) when is_binary(prefix) and is_map(card) do
    with {:ok, employee} <- ReadApi.lookup(prefix, card["org_employee_id"], ["org_employee"]) do
      position_name(prefix, employee["position_id"], lang)
    else
      _ -> ""
    end
  end

  @doc "The unit of the employee of a card; blank when the platform holds none."
  @spec unit_of(String.t(), map()) :: String.t()
  def unit_of(prefix, card) when is_binary(prefix) and is_map(card) do
    with {:ok, employee} <- ReadApi.lookup(prefix, card["org_employee_id"], ["org_employee"]) do
      name_of(prefix, employee["org_unit_id"], "org_unit")
    else
      _ -> ""
    end
  end
end
