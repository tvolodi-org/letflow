defmodule Letflow.Modules.Hr.OrderPrint do
  @moduledoc """
  T-4428 (HR slice H2, build task B5; design `docs/bp/hr/h2-order-engine.md` 4.2, 4.3, 5.1 and
  6): the printed form of an order -- the filled one and the empty one.

  A form is DATA: `priv/print_forms/hr_order_bonus.json` and `hr_order_cancel.json` are the two KZ
  default layouts of the kinds of the registry (`Letflow.Modules.Hr.OrderKinds.print_form/1`), the
  wording is `priv/print_forms/messages.json`. The platform renders them
  (`Letflow.Documents.FormPrint.build/5`); the `.docx` of a tenant that has an own active copy of
  the template is filled from that copy (0089 S3,
  `Letflow.Documents.OfficialFormTemplates.print_docx/5`).

  The printed number is the plain number of the order's register row, padded, and the letters of its
  series ("№ 03-К"), not the system label ("HR-2026-03-К"): the owner's examples print the number
  and the series letters (design 4.2, source S3: the printed number form "№ NN-Л/С").

  T-4437 (HR slice H3, build task B6; design `docs/bp/hr/h3-hiring.md` section 6) adds the layout
  of the HIRING order (`priv/print_forms/hr_order_hire.json`) and its data: the position and the
  unit of the order's body, the date of the order, the start date and the probation dates in
  Russian words, the salary in figures and in Russian words (`Letflow.Words`, the B4 function), and
  the acquaintance word in the gender of the employee card (A-30). The wording of the word is the
  template's text (the message catalog), so the tenant's own copy carries it. The words of the
  salary state the SAME amount as the figures above them: the whole tenge in words and the tiyn
  (a hundredth of a tenge) in digits -- a fraction is never rounded away.

  Nothing is invented: a value the platform does not hold prints blank. The company name and BIN are
  the legal entity of the unit of the order's employees; the signer's name and title are the Company
  signer valid on the order date (`Letflow.Modules.Hr.Signers.signer_on/3`). No masking, encryption,
  reveal action or read log (D-277, postponed). Invented data only (D-261).

  ## The printed register of a series (T-4592)

  `hr_order_register` is the third KZ default layout of the module: the register of one series is a
  printable list (the number, the date, the kind and the employees of every order of the series --
  never an IIN and never a document number, `docs/bp/hr/controls.md` section 5). The rows are the
  filtered list of the screen (the tab of the series, the state and the year), so the printed
  register and the screen show the same orders. The header carries the letters of the series and the
  year of the filter.
  """

  alias Letflow.Documents.FormPrint
  alias Letflow.Modules.Hr.OrderKinds
  alias Letflow.Modules.Hr.Orders
  alias Letflow.Modules.Hr.Signers
  alias Letflow.Modules.ReadApi
  alias Letflow.NumberSequences
  alias Letflow.Words

  import Letflow.Modules.Hr.PrintValues,
    only: [date_words: 1, full_name: 1, name_of: 3, text: 1, word_of: 2]

  @card "hr_employee_card"
  @employee "org_employee"
  @unit "org_unit"
  @position "org_position"
  @company "org_legal_entity"
  @register_form "hr_order_register"

  @doc """
  The form and the data of the EMPTY print of a kind: the layout with every value blank (the empty
  form changes nothing, design 5.1). `{:ok, form, data}` or `{:error, :unknown_order_kind}`.
  """
  @spec empty_data(term()) :: {:ok, String.t(), map()} | {:error, :unknown_order_kind}
  def empty_data(kind) do
    with {:ok, form} <- OrderKinds.print_form(kind), do: {:ok, form, %{}}
  end

  @doc """
  The form and the data of the FILLED print of an order: `{:ok, form, data}`.

  The data carries the values the layout names: the company name and BIN, the printed number, the
  order date, the basis, the reason (the bonus reason or the reason of the cancellation), the short
  names of the employees, the number and the date of the cancelled order (a cancelling order), the
  lines of the bonus order (the employee and the amount) and the signer (the name and the title).
  The hiring order adds its own values (the place, the employee, the position, the unit, the start
  date, the salary, the probation and the acquaintance word).

  `lang` is the language of the print ("ru" or "kk"): the wording of the acquaintance word comes
  from the message catalog of that language.

  Refusals: `{:error, :unknown_order_kind}` (a kind without a print form) and
  `{:error, :print_not_available}` (the order has no number of its series yet).
  """
  @spec data(String.t(), map(), String.t()) :: {:ok, String.t(), map()} | {:error, term()}
  def data(prefix, order, lang \\ "ru") when is_binary(prefix) and is_map(order) do
    with {:ok, form} <- OrderKinds.print_form(order["kind"]),
         {:ok, number} <- printed_number(prefix, order),
         company_data = company(prefix, order),
         signer_data = signer(prefix, order, company_data),
         cited_data = cited(prefix, order),
         hiring_data = hiring(prefix, order, lang) do
      {:ok, form,
       Map.merge(
         %{
           "org_name" => text(company_data["name"]),
           "org_bin" => text(company_data["bin"]),
           "number" => number,
           "order_date" => date(order["order_date"]),
           "basis" => text(order["basis"]),
           "reason" => text(reason_of(order)),
           "employees" => Orders.short_names(prefix, List.wrap(order["employees"])),
           "cancels_number" => cited_data.number,
           "cancels_date" => cited_data.date,
           "lines" => lines(prefix, order),
           "signer" => text(signer_data["name"]),
           "signer_position" => text(signer_data["title"])
         },
         hiring_data
       )}
    end
  end

  @doc """
  The form and the data of the PRINTED REGISTER of one series: the filtered list of the orders of
  the series (the tab of the screen), one line per order.

  A line carries the printed number of the order ("03-К": the plain counter value of its register
  row, padded, and the letters of the series), the date of the order, the kind, the short names of
  the employees and the state -- never an IIN and never a document number
  (`docs/bp/hr/controls.md` section 5, "Printed registers"; the columns of the register:
  `docs/bp/hr/entities.md` section 1.5, "Numbering and registers"). A draft has no number yet, so
  its line carries none.

  The header carries the letters of the series and the year of the filter (blank when the filter
  names no year). `{:ok, form, data}`; the form is the KZ default template `hr_order_register`, the
  wording is `priv/print_forms/messages.json`. `{:error, :unknown_series}` for a series the module
  does not know.
  """
  @spec register_data(String.t(), [map()], map(), String.t()) ::
          {:ok, String.t(), map()} | {:error, term()}
  def register_data(prefix, orders, filters, lang)
      when is_binary(prefix) and is_list(orders) and is_map(filters) and is_binary(lang) do
    case OrderKinds.register_type(Map.get(filters, "series")) do
      {:ok, type} ->
        definition = series_definition(type, prefix)
        numbers = NumberSequences.numbers_values(type, register_rows(orders), prefix)
        names = short_names(prefix, orders)

        lines =
          orders
          |> Enum.with_index(1)
          |> Enum.map(fn {order, no} ->
            %{
              "no" => Integer.to_string(no),
              "number" => line_number(definition, numbers, Map.get(order, "register_row_id")),
              "date" => date(Map.get(order, "order_date")),
              "kind" => kind_text(Map.get(order, "kind"), lang),
              "employees" => employees_text(order, names),
              "state" => state_text(Map.get(order, "state"), lang)
            }
          end)

        {:ok, @register_form,
         %{
           "series" => letters(definition),
           "year" => text(Map.get(filters, "year")),
           "lines" => lines
         }}

      :error ->
        {:error, :unknown_series}
    end
  end

  # The number definition of the series (the padding and the letters of the series). A series
  # without a definition has no numbers yet: the register prints no number and no letters.
  defp series_definition(type, prefix) do
    case NumberSequences.fetch_binding(type, prefix) do
      {:ok, definition} -> definition
      :none -> nil
    end
  end

  # The register rows of the orders: the rows that hold the numbers of the series.
  defp register_rows(orders) do
    orders
    |> Enum.map(&Map.get(&1, "register_row_id"))
    |> Enum.filter(&is_binary/1)
  end

  # The short names of the employees of the register: one read per card, a card that is named by
  # many orders is read once.
  defp short_names(prefix, orders) do
    orders
    |> Enum.flat_map(&List.wrap(Map.get(&1, "employees")))
    |> Enum.uniq()
    |> Map.new(fn id -> {id, Orders.short_name(prefix, id)} end)
  end

  defp employees_text(order, names) do
    order
    |> Map.get("employees")
    |> List.wrap()
    |> Enum.map(&Map.get(names, &1, ""))
    |> Enum.join(", ")
  end

  # The printed number of a line: the plain counter value of the register row, padded, and the
  # letters of the series ("03-К"). A draft has no register row, so it has no number.
  defp line_number(definition, numbers, row_id) when is_map(definition) and is_binary(row_id) do
    case Map.get(numbers, row_id) do
      n when is_integer(n) ->
        padded = n |> Integer.to_string() |> String.pad_leading(definition.padding, "0")

        if definition.suffix in [nil, ""], do: padded, else: padded <> "-" <> definition.suffix

      _ ->
        ""
    end
  end

  defp line_number(_definition, _numbers, _row_id), do: ""

  # The letters of the series, as the company writes them ("Л/С", "К", "П"): the suffix of the
  # number definition of the series.
  defp letters(definition) when is_map(definition) do
    case Map.get(definition, :suffix) do
      suffix when is_binary(suffix) -> suffix
      _ -> ""
    end
  end

  defp letters(_definition), do: ""

  # The wording of the kind: the message catalog of the print forms holds it (the wording the
  # screens use). A kind the catalog does not name prints its key.
  defp kind_text(kind, lang), do: catalog_text("hr_order_register.kind.", kind, lang)

  # The wording of the state: the same catalog, the same wording as the screen shows
  # ("Черновик", "Утверждён", ...). A state the catalog does not name prints its key.
  defp state_text(state, lang), do: catalog_text("hr_order_register.state.", state, lang)

  # One value of the print catalog: the wording of the screen for that value, in the language of
  # the print. A value the catalog does not name prints its own key.
  defp catalog_text(prefix, value, lang) do
    catalog = FormPrint.catalog()
    key = prefix <> to_string(value)

    case catalog[key] do
      %{"ru" => ru, "kk" => kk} -> if lang == "kk", do: kk, else: ru
      _ -> to_string(value)
    end
  end

  # The printed number: the plain number of the register row, padded, and the letters of the series.
  defp printed_number(prefix, %{"series" => series, "register_row_id" => row_id})
       when is_binary(row_id) do
    with {:ok, type} <- OrderKinds.register_type(series),
         {:ok, definition} <- NumberSequences.fetch_binding(type, prefix),
         n when is_integer(n) <- NumberSequences.number_value(type, row_id, prefix) do
      padded = n |> Integer.to_string() |> String.pad_leading(definition.padding, "0")

      {:ok,
       "№ " <>
         if(definition.suffix in [nil, ""], do: padded, else: padded <> "-" <> definition.suffix)}
    else
      _ -> {:error, :print_not_available}
    end
  end

  defp printed_number(_prefix, _order), do: {:error, :print_not_available}

  # The company of the order: the legal entity of the unit of its employees (the module depends on
  # `org`). No card, no unit or no company gives an empty company, so the form prints blank there.
  defp company(prefix, order) do
    order["employees"]
    |> List.wrap()
    |> Enum.find_value(%{}, fn id ->
      with {:ok, card} <- ReadApi.lookup(prefix, id, [@card]),
           {:ok, employee} <- ReadApi.lookup(prefix, card["org_employee_id"], [@employee]),
           {:ok, unit} <- ReadApi.lookup(prefix, employee["org_unit_id"], [@unit]),
           {:ok, company} <- ReadApi.lookup(prefix, unit["legal_entity_id"], [@company]) do
        company
      else
        _ -> nil
      end
    end)
  end

  # The Company signer valid on the order date (H1 `signer_on/3`). No signer for that date prints a
  # blank signature line; nothing is invented.
  defp signer(prefix, order, company) do
    case Signers.signer_on(prefix, company["record_id"], order["order_date"]) do
      {:ok, period} -> period
      {:error, _} -> %{}
    end
  end

  # The cancelled order of a cancelling order: its printed number and its date.
  defp cited(prefix, %{"kind" => "cancellation", "cancels_order_id" => id}) when is_binary(id) do
    case Orders.get(prefix, id) do
      {:ok, order} ->
        number =
          case printed_number(prefix, order) do
            {:ok, number} -> number
            {:error, _} -> ""
          end

        %{number: number, date: date(order["order_date"])}

      {:error, _} ->
        %{number: "", date: ""}
    end
  end

  defp cited(_prefix, _order), do: %{number: "", date: ""}

  # The lines of the bonus order: the number of the line, the short name of the employee and the
  # amount as it was typed (the form rounds it to two decimals).
  defp lines(prefix, %{"kind" => "bonus", "body" => %{"lines" => lines}}) when is_list(lines) do
    lines
    |> Enum.with_index(1)
    |> Enum.map(fn {line, no} ->
      %{
        "no" => Integer.to_string(no),
        "employee" => employee_name(prefix, line),
        "amount" => text(Map.get(line, "amount"))
      }
    end)
  end

  defp lines(_prefix, _order), do: []

  # The short name of the employee of a line (the card id of the line, never an IIN).
  defp employee_name(prefix, line) when is_map(line),
    do: Orders.short_names(prefix, [Map.get(line, "employee_id")])

  defp employee_name(_prefix, _line), do: ""

  defp reason_of(%{"body" => %{"reason" => reason}}), do: reason
  defp reason_of(_order), do: ""

  # --- the hiring order (T-4437, H3 B6) ---------------------------------------------------------

  # The values the hiring layout names and the other layouts do not: the place of the order, the
  # employee, the position and the unit of the body, the start date and the probation in Russian
  # words, the salary in figures and in words, the legal basis and the acquaintance word. The
  # date of the hiring order is in Russian words as well (design section 6, "Russian words"); the
  # orders of the other kinds keep the date of their own layout (H2).
  defp hiring(prefix, %{"kind" => "hiring"} = order, lang) do
    body = Map.get(order, "body") || %{}
    card = card_of(prefix, order)

    %{
      "place" => text(order["place"]),
      "order_date" => date_words(order["order_date"]),
      "employee" => full_name(card),
      "position" => name_of(prefix, body["position_id"], @position),
      "unit" => name_of(prefix, body["unit_id"], @unit),
      "start_date" => date_words(body["start_date"]),
      "salary" => salary_text(body["salary"]),
      "salary_words" => amount_words(body["salary"]),
      "probation" => probation(body),
      "legal_basis" => text(order["legal_basis"]),
      "acquaintance" => acquaintance(card, lang)
    }
  end

  defp hiring(_prefix, _order, _lang), do: %{}

  defp card_of(prefix, order) do
    with [id | _] <- List.wrap(order["employees"]),
         {:ok, card} <- ReadApi.lookup(prefix, id, [@card]) do
      card
    else
      _ -> %{}
    end
  end

  # The salary in figures: the stored amount as a plain text. The store keeps the amount as it
  # was written (a JSON number, a decimal or a text amount), so every form of it is printed.
  defp salary_text(%Decimal{} = value), do: Decimal.to_string(value, :normal)
  defp salary_text(value) when is_binary(value), do: value
  defp salary_text(value) when is_integer(value), do: Integer.to_string(value)

  defp salary_text(value) when is_float(value),
    do: Decimal.to_string(Decimal.from_float(value), :normal)

  defp salary_text(_value), do: ""

  # The salary in Russian words. The salary is stored with two decimals (a tiyn is a hundredth of
  # a tenge), so the words state the whole tenge in words and the tiyn in digits: the words and
  # the figures above them state the SAME amount. A fraction is never rounded away --
  # `Letflow.Words.amount_in_words/1` refuses a fraction of a tenge, so the tenge is truncated
  # (never rounded up) and the tiyn that was cut off is printed after it.
  defp amount_words(value) do
    case decimal(value) do
      nil ->
        ""

      amount ->
        case whole_and_tiyn(amount) do
          {:ok, whole, tiyn} ->
            case Words.amount_in_words(whole) do
              {:ok, words} -> words_with_tiyn(words, tiyn)
              {:error, _} -> ""
            end

          :error ->
            ""
        end
    end
  end

  # The amount as its whole tenge and its tiyn (a hundredth of a tenge). An amount finer than a
  # tiyn cannot be stated in words, so it is refused and the words stay blank: nothing is
  # invented and no amount is rounded.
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
  defp words_with_tiyn(words, 0), do: words

  defp words_with_tiyn(words, tiyn) do
    words <> " тенге " <> String.pad_leading(Integer.to_string(tiyn), 2, "0") <> " тиын"
  end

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

  # The probation of the body: the two dates in Russian words.
  defp probation(body) do
    [body["probation_from"], body["probation_to"]]
    |> Enum.map(&date_words/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.join(" - ")
  end

  # The acquaintance word in the gender of the card (A-30). The wording of the word is the
  # template's text (the message catalog), so the tenant's own copy carries it.
  defp acquaintance(card, lang) do
    with {:ok, word} <-
           Words.gender_form(
             card["gender"],
             word_of("hr_order_hire.acquaintance_male", lang),
             word_of("hr_order_hire.acquaintance_female", lang)
           ) do
      word
    else
      _ -> ""
    end
  end

  # The date of the form of the other kinds: DD.MM.YYYY, the Russian convention of the printed
  # forms (the hiring order prints its date in Russian words, design section 6).
  defp date(value) when is_binary(value) and byte_size(value) <= 10 do
    case Date.from_iso8601(value) do
      {:ok, day} ->
        pad(day.day) <> "." <> pad(day.month) <> "." <> Integer.to_string(day.year)

      _ ->
        ""
    end
  end

  defp date(_value), do: ""

  defp pad(value) when value < 10, do: "0" <> Integer.to_string(value)
  defp pad(value), do: Integer.to_string(value)
end
