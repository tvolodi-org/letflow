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

  Nothing is invented: a value the platform does not hold prints blank. The company name and BIN are
  the legal entity of the unit of the order's employees; the signer's name and title are the Company
  signer valid on the order date (`Letflow.Modules.Hr.Signers.signer_on/3`). No masking, encryption,
  reveal action or read log (D-277, postponed). Invented data only (D-261).
  """

  alias Letflow.Modules.Hr.OrderKinds
  alias Letflow.Modules.Hr.Orders
  alias Letflow.Modules.Hr.Signers
  alias Letflow.Modules.Hr.TimeOrders
  alias Letflow.Modules.ReadApi
  alias Letflow.NumberSequences

  @card "hr_employee_card"
  @employee "org_employee"
  @unit "org_unit"
  @company "org_legal_entity"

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
  lines of the bonus order (the employee and the amount), the body fields of the three time kinds
  (T-4591: dates and hours, the overtime date, hours and multiplier, the trip with its count of
  calendar days) and the signer (the name and the title).

  Refusals: `{:error, :unknown_order_kind}` (a kind without a print form) and
  `{:error, :print_not_available}` (the order has no number of its series yet).
  """
  @spec data(String.t(), map()) :: {:ok, String.t(), map()} | {:error, term()}
  def data(prefix, order) when is_binary(prefix) and is_map(order) do
    with {:ok, form} <- OrderKinds.print_form(order["kind"]),
         {:ok, number} <- printed_number(prefix, order),
         company_data = company(prefix, order),
         signer_data = signer(prefix, order, company_data),
         cited_data = cited(prefix, order) do
      {:ok, form,
       Map.merge(time_data(order), %{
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
       })}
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

  # The date of the form: DD.MM.YYYY, the Russian convention of the printed forms.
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

  defp text(value) when is_binary(value), do: value
  defp text(_value), do: ""
end
