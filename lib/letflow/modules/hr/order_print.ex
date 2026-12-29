defmodule Letflow.Modules.Hr.OrderPrint do
  @moduledoc """
  T-4428 (HR slice H2, build task B5; design `docs/bp/hr/h2-order-engine.md` 4.2, 4.3, 5.1 and
  6): the printed form of an order -- the filled one and the empty one.

  A form is DATA: `priv/print_forms/hr_order_*.json` are the KZ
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
  signer of the order (`Letflow.Modules.Hr.DocumentSigner.printed/5`, T-5366). No masking, encryption,
  reveal action or read log (D-277, postponed). Invented data only (D-261).

  ## The printed register of a series (T-4592)

  `hr_order_register` is the third KZ default layout of the module: the register of one series is a
  printable list (the number, the date, the kind and the employees of every order of the series --
  never an IIN and never a document number, `docs/bp/hr/controls.md` section 5). The rows are the
  filtered list of the screen (the tab of the series, the state and the year), so the printed
  register and the screen show the same orders. The header carries the letters of the series and the
  year of the filter.

  The register carries a NOTE under its rows: it says whether the printed rows are all the orders
  the filter selected, or only the first `n` of them (the list of the server reads at most
  `Letflow.Modules.Hr.Orders.list_cap/0` orders; the screen says the same when its list is cut).
  A register that stops silently at the cap would look like a complete one.

  T-4459 (HR slice H5, build task H5-4; design `docs/bp/hr/h5-vacation.md` section 1 and 8) adds
  the layout of the LEAVE order (`priv/print_forms/hr_order_leave.json`, the К series, one
  employee) and its data: the place of the order, the employee with the position and the unit, the
  type of the leave, the span and the counted days (stored at the approval), the typed pay month
  and the acquaintance word in the gender of the card. The legal basis of the order is the wording
  of the template (the design's D10: it is template text and stays UNVERIFIED), so the tenant's
  own copy carries it.

  T-4453 (HR slice H4, build task H4-3; design `docs/bp/hr/h4-dismissal.md` section 1) adds the two
  layouts of the DISMISSAL order, one per type of the order's body. The basis document is the
  application or the notice the body names; the amount line is left out when a filled order
  carries no amount (D2). The legal sentences are template text and stay UNVERIFIED (D8).

  T-4775 (HR slice H8, build task H8-1; design `docs/bp/hr/h8-order-transfer.md` 3.6) adds the
  layout of the TRANSFER order (`priv/print_forms/hr_order_transfer.json`, the К series, one
  employee) and its data: the names of the new unit and of the new position (never their ids)
  and the date the move begins. The company of the order is the legal entity of the unit the
  employee is in today (the OLD unit: the move has not happened yet).
  """

  alias Letflow.Documents.CompanyFacts
  alias Letflow.Documents.FormPrint
  alias Letflow.Modules.Hr.PrintValues
  alias Letflow.Modules.Hr.OrderKinds
  alias Letflow.Modules.Hr.Orders
  alias Letflow.Modules.Hr.DocumentSigner
  alias Letflow.Modules.Hr.TimeOrders
  alias Letflow.Modules.ReadApi
  alias Letflow.NumberSequences
  alias Letflow.Words

  import Letflow.Modules.Hr.PrintValues,
    only: [
      date_words: 2,
      days_text: 1,
      full_name: 1,
      count_words: 2,
      name_of: 3,
      no_pay_clause?: 1,
      position_name: 3,
      position_of: 3,
      salary_text: 1,
      salary_words: 2,
      text: 1,
      type_name: 2,
      unit_of: 2,
      word_of: 2
    ]

  @card "hr_employee_card"
  @employee "org_employee"
  @unit "org_unit"
  @company "org_legal_entity"
  @register_form "hr_order_register"
  # `FormPrint.clean/1` cuts every cell at 500 characters, so the employees of one order are split
  # over as many rows as they need.
  @cell_chars 500

  @doc """
  The form and the data of the EMPTY print of a kind: the layout with every value blank (the empty
  form changes nothing, design 5.1). `{:ok, form, data}` or `{:error, :unknown_order_kind}`.
  """
  @spec empty_data(term(), term()) :: {:ok, String.t(), map()} | {:error, :unknown_order_kind}
  def empty_data(kind, type \\ nil) do
    with {:ok, form} <- OrderKinds.print_form(kind, type), do: {:ok, form, %{}}
  end

  @doc """
  The form and the data of the FILLED print of an order: `{:ok, form, data}`.

  The data carries the values the layout names: the company name and BIN, the printed number, the
  order date, the basis, the reason (the bonus reason or the reason of the cancellation), the short
  names of the employees, the number and the date of the cancelled order (a cancelling order), the
  lines of the bonus order (the employee and the amount), the body fields of the three time kinds
  (T-4591: dates and hours, the overtime date, hours and multiplier, the trip with its count of
  calendar days) and the signer (the name and the title).
  The hiring order adds its own values (the place, the employee, the position, the unit, the start
  date, the salary, the probation and the acquaintance word).

  `lang` is the language of the print ("ru" or "kk"): the wording of the acquaintance word comes
  from the message catalog of that language. `words` is the language of the dates and numbers
  written in words: the plain print keeps the Russian words whatever `lang` is, and a company
  template's `name.kk` / `name.ru` build the data with `words` set to that language.

  Refusals: `{:error, :unknown_order_kind}` (a kind without a print form) and
  `{:error, :print_not_available}` (the order has no number of its series yet).
  """
  @spec data(String.t(), map(), String.t(), String.t()) ::
          {:ok, String.t(), map()} | {:error, term()}
  def data(prefix, order, lang \\ "ru", words \\ "ru")
      when is_binary(prefix) and is_map(order) do
    with {:ok, form} <- OrderKinds.print_form(order["kind"], type_of(order)),
         {:ok, number} <- printed_number(prefix, order),
         company_data = company(prefix, order),
         signer_data =
           DocumentSigner.printed(
             prefix,
             company_data["record_id"],
             order["order_date"],
             order,
             lang
           ),
         cited_data = cited(prefix, order),
         hiring_data = hiring(prefix, order, lang, words),
         leave_data =
           Map.merge(leave(prefix, order, lang, words), dismissal(prefix, order, lang, words)),
         transfer_data = transfer(prefix, order, lang) do
      {:ok, form,
       CompanyFacts.of(prefix, company_data, lang)
       |> Map.merge(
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
             "signer" => signer_data["name"],
             "signer_name" => signer_data["name"],
             "signer_position" => signer_data["title"],
             "signer_preamble" => signer_data["preamble"],
             "signer_basis" => signer_data["basis"]
           },
           Map.merge(hiring_data, time_data(order))
         )
       )
       |> Map.merge(Map.merge(leave_data, transfer_data))}
    end
  end

  @doc """
  The template names the order forms supply beside their layouts
  (`Letflow.Modules.Module.print_names/1`): the personal facts of the one employee of an order.
  The printed register names no one employee. `nil` for a form that is not an order.
  """
  @spec print_names(String.t()) :: Letflow.Modules.Module.print_names() | nil
  def print_names(@register_form), do: nil

  def print_names("hr_order_" <> _),
    do: %{
      employee: PrintValues.employee_names(),
      document: DocumentSigner.names(),
      older: []
    }

  def print_names(_form), do: nil

  @doc """
  The personal facts of the employee of an order that names exactly ONE employee, else none.

  `data/4` never carries them: the director's print of an order waiting for signature
  (`:HrOrdersSignRead`) reads no card. Only the print of a caller who reads the card
  (`:HrAccess`) merges them into its data.
  """
  @spec personal_facts(String.t(), map()) :: map()
  def personal_facts(prefix, %{"employees" => [id]}) when is_binary(prefix) do
    case ReadApi.lookup(prefix, id, [@card]) do
      {:ok, card} -> PrintValues.employee_facts(card)
      _ -> %{}
    end
  end

  def personal_facts(_prefix, _order), do: %{}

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
  names no year). The note under the rows says whether the rows are all the orders the filter
  selected or only the first `n` of them: `truncated` is the flag of the list of the server.

  `{:ok, form, data}`; the form is the KZ default template `hr_order_register`, the
  wording is `priv/print_forms/messages.json`. `{:error, :unknown_series}` for a series the module
  does not know.
  """
  @spec register_data(String.t(), [map()], map(), String.t(), boolean()) ::
          {:ok, String.t(), map()} | {:error, term()}
  def register_data(prefix, orders, filters, lang, truncated \\ false)
      when is_binary(prefix) and is_list(orders) and is_map(filters) and is_binary(lang) and
             is_boolean(truncated) do
    case OrderKinds.register_type(Map.get(filters, "series")) do
      {:ok, type} ->
        definition = series_definition(type, prefix)
        numbers = NumberSequences.numbers_values(type, register_rows(orders), prefix)
        names = short_names(prefix, orders)

        lines =
          orders
          |> Enum.with_index(1)
          |> Enum.flat_map(fn {order, no} ->
            [first | rest] = employee_cells(order, names)

            line = %{
              "no" => Integer.to_string(no),
              "number" => line_number(definition, numbers, Map.get(order, "register_row_id")),
              "date" => date(Map.get(order, "order_date")),
              "kind" => kind_text(Map.get(order, "kind"), lang),
              "employees" => first,
              "state" => state_text(Map.get(order, "state"), lang)
            }

            [line | Enum.map(rest, &continuation_line/1)]
          end)

        {:ok, @register_form,
         %{
           "series" => letters(definition),
           "year" => text(Map.get(filters, "year")),
           "lines" => lines,
           "note" => register_note(truncated, lang)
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

  # The short names of the employees of the register: one batched read of all the named cards.
  defp short_names(prefix, orders) do
    ids = Enum.flat_map(orders, &List.wrap(Map.get(&1, "employees")))
    Orders.short_names_by_id(prefix, ids)
  end

  # The employees cells of one order, never empty: the short names joined, a new cell before the
  # text would pass `@cell_chars`. No name is split and none is dropped.
  defp employee_cells(order, names) do
    order
    |> Map.get("employees")
    |> List.wrap()
    |> Enum.map(&Map.get(names, &1, ""))
    |> Enum.chunk_while(
      nil,
      fn
        name, nil ->
          {:cont, name}

        name, cell ->
          joined = cell <> ", " <> name

          if String.length(joined) < @cell_chars,
            do: {:cont, joined},
            else: {:cont, cell <> ",", name}
      end,
      fn
        nil -> {:cont, nil}
        cell -> {:cont, cell, nil}
      end
    )
    |> case do
      [] -> [""]
      cells -> cells
    end
  end

  # A further row of the same order: only the employees cell carries text.
  defp continuation_line(cell) do
    %{"no" => "", "number" => "", "date" => "", "kind" => "", "employees" => cell, "state" => ""}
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

  # The note under the rows: the register says whether it holds all the orders the filter selected
  # or only the first ones. The number of the cap is the one the list of the server reads (the
  # screen shows the same number when its list is cut); the wording of the catalog carries the
  # placeholder `{n}` for it.
  defp register_note(truncated, lang) do
    key = if truncated, do: "note.truncated", else: "note.all"

    catalog_text("hr_order_register.", key, lang)
    |> String.replace("{n}", Integer.to_string(Orders.list_cap()))
  end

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

  # The body values of the three time kinds (T-4591). A tick prints "+" in every language.
  defp time_data(%{"kind" => "weekend_work", "body" => %{} = body}) do
    dates =
      body["dates"]
      |> List.wrap()
      |> Enum.with_index(1)
      |> Enum.map(fn {d, no} ->
        %{"no" => Integer.to_string(no), "date" => date(d["date"]), "hours" => text(d["hours"])}
      end)

    %{
      "dates" => dates,
      "consent" => if(body["consent"] == true, do: "+", else: ""),
      "pay_note" => text(body["pay_note"])
    }
  end

  defp time_data(%{"kind" => "overtime", "body" => %{} = body}) do
    %{
      "work_date" => date(body["date"]),
      "work_hours" => text(body["hours"]),
      "pay_multiplier" => text(body["pay_multiplier"])
    }
  end

  defp time_data(%{"kind" => "business_trip", "body" => %{} = body}) do
    days = TimeOrders.trip_calendar_days(body)

    %{
      "destination" => text(body["destination"]),
      "purpose" => text(body["purpose"]),
      "trip_from" => date(body["from"]),
      "trip_to" => date(body["to"]),
      "trip_days" => if(days, do: Integer.to_string(days), else: ""),
      "daily_rate" => text(body["daily_rate"]),
      "expense_lines" => text(body["expense_lines"])
    }
  end

  defp time_data(_order), do: %{}

  defp reason_of(%{"body" => %{"reason" => reason}}), do: reason
  defp reason_of(_order), do: ""

  # --- the hiring order (T-4437, H3 B6) ---------------------------------------------------------

  # The values the hiring layout names and the other layouts do not: the place of the order, the
  # employee, the position and the unit of the body, the start date and the probation in words,
  # the salary in figures and in words, the legal basis and the acquaintance word. The date of
  # the hiring order is in words as well (design section 6, "Russian words"); the orders of the
  # other kinds keep the date of their own layout (H2). The words are those of `words`.
  defp hiring(prefix, %{"kind" => "hiring"} = order, lang, words) do
    body = Map.get(order, "body") || %{}
    card = card_of(prefix, order)

    %{
      "place" => text(order["place"]),
      "order_date" => date_words(order["order_date"], words),
      "employee" => full_name(card),
      "position" => position_name(prefix, body["position_id"], lang),
      "unit" => name_of(prefix, body["unit_id"], @unit),
      "start_date" => date_words(body["start_date"], words),
      "salary" => salary_text(body["salary"]),
      "salary_words" => salary_words(body["salary"], words),
      "probation" => probation(body, words),
      "legal_basis" => text(order["legal_basis"]),
      "acquaintance" => acquaintance(card, lang)
    }
  end

  defp hiring(_prefix, _order, _lang, _words), do: %{}

  # --- the leave order (T-4459, H5-4) ---------------------------------------------------------

  # The values the leave layout names and the other layouts do not: the place of the order, the
  # employee with the position and the unit, the type of the leave, the span and the counted days
  # (stored at the approval, D3), the typed pay month and the acquaintance word in the gender of
  # the card (A-30). The basis of the order is its own basis (the application the order is based
  # on, the order form prefills it), like the basis of every other order. A draft that was not
  # approved yet has no counted day and prints blank there; nothing is invented.
  defp leave(prefix, %{"kind" => "leave"} = order, lang, words) do
    body = Map.get(order, "body") || %{}
    card = card_of(prefix, order)

    %{
      "place" => text(order["place"]),
      "employee" => full_name(card),
      "position" => position_of(prefix, card, lang),
      "unit" => unit_of(prefix, card),
      "leave_type" => type_name(body["leave_type"], lang),
      "date_from" => date_words(body["date_from"], words),
      "date_to" => date_words(body["date_to"], words),
      "days" => days_text(body["counted_days"]),
      "pay_month" => text(body["pay_month"]),
      "no_pay_clause" => no_pay_clause?(body["leave_type"]),
      "acquaintance" => leave_acquaintance(card, lang)
    }
  end

  defp leave(_prefix, _order, _lang, _words), do: %{}

  # The acquaintance word in the gender of the card, in the wording of the leave template.
  defp leave_acquaintance(card, lang) do
    with {:ok, word} <-
           Words.gender_form(
             card["gender"],
             word_of("hr_order_leave.acquaintance_male", lang),
             word_of("hr_order_leave.acquaintance_female", lang)
           ) do
      word
    else
      _ -> ""
    end
  end

  # --- the dismissal order (T-4453, H4-3) -------------------------------------------------------

  defp type_of(%{"body" => %{"type" => type}}), do: type
  defp type_of(_order), do: nil

  defp dismissal(prefix, %{"kind" => "dismissal", "body" => %{} = body} = order, lang, words) do
    basis = basis_document(prefix, body["application_id"] || body["notice_id"])
    amount = body["compensation_amount"]

    %{
      "place" => text(order["place"]),
      "employee" => full_name(card_of(prefix, order)),
      "position" => position_name(prefix, body["position_id"], lang),
      "unit" => name_of(prefix, body["unit_id"], @unit),
      "termination_date" => date_words(body["last_working_day"], words),
      "contract_number" => text(body["contract_number"]),
      "contract_date" => date_words(body["contract_date"], words),
      "compensation_days" => days_text(body["compensation_days"]),
      "compensation_days_words" => count_words(body["compensation_days"], words),
      "compensation_amount" => salary_text(amount),
      "compensation_amount_words" => salary_words(amount, words),
      "no_amount" => salary_text(amount) == "",
      "basis_date" => date_words(basis["document_date"], words),
      "basis_number" => notice_number(prefix, basis),
      "no_basis_document" => basis == %{},
      "no_basis_text" => text(order["basis"]) == ""
    }
  end

  defp dismissal(_prefix, _order, _lang, _words), do: %{}

  # --- the transfer order (T-4775, H8-1) ------------------------------------------------------

  # The values the transfer layout names and the other layouts do not (design 3.6): the names of
  # the new unit and of the new position (never their ids) and the date the move begins. The
  # employee of the order is the order's own `employees` (the short names), and the company is
  # the legal entity of the unit the employee is in today -- the OLD unit, because the move has
  # not happened yet.
  defp transfer(prefix, %{"kind" => "transfer", "body" => %{} = body}, lang) do
    %{
      "new_unit" => name_of(prefix, body["new_unit_id"], @unit),
      "new_position" => position_name(prefix, body["new_position_id"], lang),
      "from_date" => date(body["from_date"])
    }
  end

  defp transfer(_prefix, _order, _lang), do: %{}

  defp basis_document(prefix, id) when is_binary(id) do
    case ReadApi.lookup(prefix, id, ["hr_dismissal_document"]) do
      {:ok, document} -> document
      _ -> %{}
    end
  end

  defp basis_document(_prefix, _id), do: %{}

  defp notice_number(prefix, %{"register_row_id" => row}) when is_binary(row),
    do: NumberSequences.number_for("hr_notice_register", row, prefix) || ""

  defp notice_number(_prefix, _document), do: ""

  defp card_of(prefix, order) do
    with [id | _] <- List.wrap(order["employees"]),
         {:ok, card} <- ReadApi.lookup(prefix, id, [@card]) do
      card
    else
      _ -> %{}
    end
  end

  # The salary in figures and in words is the helper of the shared value module
  # (`Letflow.Modules.Hr.PrintValues`, T-4438): the contract prints the salary the same way.

  # The probation of the body: the two dates in words.
  defp probation(body, words) do
    [body["probation_from"], body["probation_to"]]
    |> Enum.map(&date_words(&1, words))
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
