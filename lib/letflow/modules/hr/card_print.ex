defmodule Letflow.Modules.Hr.CardPrint do
  @moduledoc """
  T-4437 (HR slice H3, build task B6; design `docs/bp/hr/h3-hiring.md` section 6): the printed
  forms of the CARD documents of the hiring -- the hiring application and the tax-deduction
  statement.

  A form is DATA: `priv/print_forms/hr_app_hire.json` and `hr_tax_ded.json` are the KZ default
  layouts (the country pack lists them), the wording is `priv/print_forms/messages.json`. The
  platform renders them (`Letflow.Documents.FormPrint.build/5`); the `.docx` of a tenant that has
  an own active copy of the template is filled from that copy (0089 S3).

  The FILLED print of the application carries the company, its director, the employee of the card,
  the position and the unit the application wishes and its dates in Russian words ("02 февраля
  2026 года", design section 6). The signature line of the applicant carries the name alone: the
  applicant does not hold the wished position yet, so no position stands under the line. The
  FILLED print of the statement carries the company and its BIN, the employee and the IIN, the date
  of the statement in Russian words and the nine
  deduction ticks of the card (a ticked line prints a ticked box, an unticked one an empty box);
  the statement is the EMPLOYEE's own document (annex 1 of the order of the Ministry of Finance:
  "a statement of an individual on tax deductions"), so the employee signs it and the company is
  the addressee. The EMPTY print carries no employee data and no number (design 5.1): the layout
  with every value blank.

  Nothing is invented: a value the platform does not hold prints blank. The wording of the nine
  deduction lines is not in this repository (the card type says so), so the default template names
  them by their number and the tenant's own copy carries the wording. No masking, encryption,
  reveal action or read log (D-277, postponed). Invented data only (D-261).

  T-4459 (HR slice H5, build task H5-4) adds the third card document: the LEAVE application
  (`priv/print_forms/hr_app_leave.json`). It carries the company and its director, the employee
  with the position and the unit, the type of the leave, the span, the counted days in figures
  and in Russian words and the typed pay month. The application printed is the newest one of the
  card that is not deleted (a card holds one leave application per leave); a card without one
  prints the empty form.
  """

  import Ecto.Query, only: [from: 2]

  import Letflow.Modules.Hr.PrintValues,
    only: [
      date_words: 1,
      days_text: 1,
      days_words: 1,
      full_name: 1,
      name_of: 3,
      position_of: 2,
      text: 1,
      type_name: 2,
      unit_of: 2,
      word_of: 2
    ]

  alias Letflow.Entities.Record.Latest
  alias Letflow.Modules.Hr.Leave
  alias Letflow.Modules.Hr.Signers
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo
  alias Letflow.Words

  @card "hr_employee_card"
  @application "hr_hiring_application"
  @leave_application "hr_leave_application"
  @employee "org_employee"
  @unit "org_unit"
  @position "org_position"
  @company "org_legal_entity"
  @forms ["hr_app_hire", "hr_app_leave", "hr_tax_ded"]

  # The box of a deduction line: the line is ticked by the employee, so the mark is the form's own
  # furniture and not the data of the card.
  @box_off "☐"
  @box_on "☑"

  @doc "The forms of a card document, sorted."
  @spec forms() :: [String.t()]
  def forms, do: @forms

  @doc """
  The form and the data of the EMPTY print: the layout with every value blank.

  The statement carries the nine EMPTY boxes of its deduction lines: the box belongs to the form
  (the employee ticks it by hand), so it is not the data of a card.
  """
  @spec empty_data(term()) :: {:ok, String.t(), map()} | {:error, :invalid_form}
  def empty_data("hr_tax_ded"), do: {:ok, "hr_tax_ded", empty_boxes()}
  def empty_data(form) when form in @forms, do: {:ok, form, %{}}
  def empty_data(_form), do: {:error, :invalid_form}

  @doc """
  The form and the data of the FILLED print of a card document: `{:ok, form, data}`.

  The card is read FIRST: an id that is not a card of this tenant is the same 404 as an unknown
  one (INV-5), whatever the form says. Then the form: a form this module does not print is
  `{:error, :invalid_form}` (422).

  `lang` is the language of the print ("ru" or "kk"): the wording of the citizen word comes from
  the message catalog of that language.
  """
  @spec data(term(), String.t(), term(), String.t()) ::
          {:ok, String.t(), map()} | {:error, term()}
  def data(form, prefix, id, lang \\ "ru") when is_binary(prefix) do
    with {:ok, card} <- card(prefix, id) do
      case form do
        "hr_app_hire" -> {:ok, form, application(prefix, card)}
        "hr_app_leave" -> {:ok, form, leave_application(prefix, card, lang)}
        "hr_tax_ded" -> {:ok, form, statement(prefix, card, lang)}
        _ -> {:error, :invalid_form}
      end
    end
  end

  # --- the hiring application -------------------------------------------------------------------

  defp application(prefix, card) do
    application = application_of(prefix, card["record_id"])
    company = company(prefix, card)
    signer = signer(prefix, company, application["application_date"])

    %{
      "org_name" => text(company["name"]),
      "director" => text(signer["name"]),
      "employee" => full_name(card),
      "position" => name_of(prefix, application["wished_position_id"], @position),
      "unit" => name_of(prefix, application["wished_unit_id"], @unit),
      "start_date" => date_words(application["wished_start_date"]),
      "application_date" => date_words(application["application_date"]),
      # The signature line of the applicant carries the name alone: the applicant does not hold
      # the wished position yet, so the position is not written under the line.
      "applicant" => full_name(card)
    }
  end

  # --- the leave application (T-4459, H5-4) -----------------------------------------------------

  # The leave application of the card: the newest one that is not deleted. Its count is not
  # stored on a draft, so the read is the one of the leave slice (`Leave.get/2`), which computes
  # the count of the days and names the holidays it did not count.
  defp leave_application(prefix, card, lang) do
    application = leave_view(prefix, card["record_id"])
    company = company(prefix, card)
    signer = signer(prefix, company, application["application_date"])
    days = count_of(application)

    %{
      "org_name" => text(company["name"]),
      "director" => text(signer["name"]),
      "employee" => full_name(card),
      "position" => position_of(prefix, card),
      "unit" => unit_of(prefix, card),
      "leave_type" => type_name(application["leave_type"], lang),
      "date_from" => date_words(application["date_from"]),
      "date_to" => date_words(application["date_to"]),
      "days" => days_text(days),
      "days_words" => days_words(days),
      "pay_month" => text(application["pay_month"]),
      "applicant" => full_name(card),
      "application_date" => date_words(application["application_date"])
    }
  end

  # The newest leave application of the card, read as the leave slice reads it.
  defp leave_view(prefix, card_id) do
    q =
      from(r in Latest,
        where:
          r.entity_type == ^@leave_application and not r.deleted and
            fragment("?->>'employee_id' = ?", r.field_values, ^card_id),
        order_by: [desc: fragment("?->>'application_date'", r.field_values), asc: r.record_id],
        limit: 1
      )

    case Repo.one(q, prefix: prefix) do
      nil ->
        %{}

      row ->
        case Leave.get(prefix, row.record_id) do
          {:ok, view} -> view
          {:error, _} -> %{}
        end
    end
  end

  # The counted days of the application: a draft carries them under "count" (the read computes
  # them), an approved one carries them stored (D3).
  defp count_of(%{"count" => %{"days" => days}}), do: days
  defp count_of(%{"counted_days" => days}), do: days
  defp count_of(_application), do: nil

  # --- the tax-deduction statement ---------------------------------------------------------------

  defp statement(prefix, card, lang) do
    company = company(prefix, card)

    %{
      "org_name" => text(company["name"]),
      "org_bin" => text(company["bin"]),
      "employee" => full_name(card),
      "iin" => text(card["iin"]),
      "statement_date" => date_words(card["tax_deduction_statement_date"]),
      "citizen" => citizen(card, lang)
    }
    |> Map.merge(ticks(card))
  end

  # The nine ticks of the card: a ticked line prints a ticked box, an unticked one an empty box.
  defp ticks(card) do
    Map.new(1..9, fn n -> {"tax_deduction_" <> Integer.to_string(n), box(card, n)} end)
  end

  # The empty print carries the nine empty boxes: the box belongs to the form, not to the card.
  defp empty_boxes do
    Map.new(1..9, fn n -> {"tax_deduction_" <> Integer.to_string(n), @box_off} end)
  end

  defp box(card, n),
    do: if(card["tax_deduction_" <> Integer.to_string(n)] == true, do: @box_on, else: @box_off)

  # --- the reads --------------------------------------------------------------------------------

  defp card(prefix, id) do
    case ReadApi.lookup(prefix, id, [@card]) do
      {:ok, card} -> {:ok, card}
      _ -> {:error, :not_found}
    end
  end

  # The hiring application of the card: the newest one that is not deleted.
  defp application_of(prefix, card_id) do
    q =
      from(r in Latest,
        where:
          r.entity_type == ^@application and not r.deleted and
            fragment("?->>'employee_id' = ?", r.field_values, ^card_id),
        order_by: [desc: fragment("?->>'application_date'", r.field_values), asc: r.record_id],
        limit: 1
      )

    case Repo.one(q, prefix: prefix) do
      nil -> %{}
      row -> row.field_values
    end
  end

  # The company of the card: the legal entity of the unit of its employee.
  defp company(prefix, card) do
    with {:ok, employee} <- ReadApi.lookup(prefix, card["org_employee_id"], [@employee]),
         {:ok, unit} <- ReadApi.lookup(prefix, employee["org_unit_id"], [@unit]),
         {:ok, company} <- ReadApi.lookup(prefix, unit["legal_entity_id"], [@company]) do
      company
    else
      _ -> %{}
    end
  end

  # The Company signer valid on the date of the document; no signer prints a blank line.
  defp signer(prefix, company, date) do
    case Signers.signer_on(prefix, company["record_id"], date) do
      {:ok, period} -> period
      {:error, _} -> %{}
    end
  end

  # The citizen word in the gender of the card (A-30); the wording is the template's text.
  defp citizen(card, lang) do
    with {:ok, word} <-
           Words.gender_form(
             card["gender"],
             word_of("hr_tax_ded.citizen_male", lang),
             word_of("hr_tax_ded.citizen_female", lang)
           ) do
      word
    else
      _ -> ""
    end
  end
end
