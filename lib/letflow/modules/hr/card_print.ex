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
  the position and the unit the application wishes and its dates. The FILLED print of the
  statement carries the company and its BIN, the employee and the IIN, the date of the statement,
  the nine deduction ticks of the card and the signer. The EMPTY print carries no employee data
  and no number (design 5.1): the layout with every value blank.

  Nothing is invented: a value the platform does not hold prints blank. The wording of the nine
  deduction lines is not in this repository (the card type says so), so the default template names
  them by their number and the tenant's own copy carries the wording. No masking, encryption,
  reveal action or read log (D-277, postponed). Invented data only (D-261).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Documents.FormPrint
  alias Letflow.Entities.Record.Latest
  alias Letflow.Modules.Hr.Signers
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo
  alias Letflow.Words

  @card "hr_employee_card"
  @application "hr_hiring_application"
  @employee "org_employee"
  @unit "org_unit"
  @position "org_position"
  @company "org_legal_entity"
  @forms ["hr_app_hire", "hr_tax_ded"]

  @doc "The forms of a card document, sorted."
  @spec forms() :: [String.t()]
  def forms, do: @forms

  @doc "The form and the data of the EMPTY print: the layout with every value blank."
  @spec empty_data(term()) :: {:ok, String.t(), map()} | {:error, :invalid_form}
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
        "hr_app_hire" -> {:ok, form, application(prefix, card, lang)}
        "hr_tax_ded" -> {:ok, form, statement(prefix, card, lang)}
        _ -> {:error, :invalid_form}
      end
    end
  end

  # --- the hiring application -------------------------------------------------------------------

  defp application(prefix, card, lang) do
    application = application_of(prefix, card["record_id"])
    company = company(prefix, card)
    signer = signer(prefix, company, application["application_date"])

    %{
      "org_name" => text(company["name"]),
      "director" => text(signer["name"]),
      "employee" => full_name(card),
      "position" => name_of(prefix, application["wished_position_id"], @position),
      "unit" => name_of(prefix, application["wished_unit_id"], @unit),
      "start_date" => date(application["wished_start_date"]),
      "application_date" => date(application["application_date"]),
      "applicant" => full_name(card),
      "applicant_position" => name_of(prefix, application["wished_position_id"], @position)
    }
    |> Map.put("citizen", citizen(card, lang))
  end

  # --- the tax-deduction statement ---------------------------------------------------------------

  defp statement(prefix, card, lang) do
    company = company(prefix, card)
    signer = signer(prefix, company, card["tax_deduction_statement_date"])

    %{
      "org_name" => text(company["name"]),
      "org_bin" => text(company["bin"]),
      "employee" => full_name(card),
      "iin" => text(card["iin"]),
      "statement_date" => date(card["tax_deduction_statement_date"]),
      "citizen" => citizen(card, lang),
      "signer" => text(signer["name"]),
      "signer_position" => text(signer["title"])
    }
    |> Map.merge(ticks(card))
  end

  # The nine ticks of the card: a ticked line prints "X", an unticked one prints blank.
  defp ticks(card) do
    Map.new(1..9, fn n ->
      key = "tax_deduction_" <> Integer.to_string(n)
      {key, if(card[key] == true, do: "X", else: "")}
    end)
  end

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

  defp name_of(prefix, id, type) when is_binary(id) do
    case ReadApi.lookup(prefix, id, [type]) do
      {:ok, record} -> text(record["name"])
      _ -> ""
    end
  end

  defp name_of(_prefix, _id, _type), do: ""

  defp full_name(card) do
    [card["surname"], card["name"], card["patronymic"]]
    |> Enum.filter(&is_binary/1)
    |> Enum.join(" ")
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

  defp word_of(key, lang) do
    case FormPrint.catalog()[key] do
      %{"ru" => ru, "kk" => kk} -> if lang == "kk", do: kk, else: ru
      _ -> ""
    end
  end

  # The date of the form: DD.MM.YYYY, the Russian convention of the printed forms.
  defp date(value) when is_binary(value) and byte_size(value) <= 10 do
    case Date.from_iso8601(value) do
      {:ok, day} -> pad(day.day) <> "." <> pad(day.month) <> "." <> Integer.to_string(day.year)
      _ -> ""
    end
  end

  defp date(_value), do: ""

  defp pad(value) when value < 10, do: "0" <> Integer.to_string(value)
  defp pad(value), do: Integer.to_string(value)

  defp text(value) when is_binary(value), do: value
  defp text(_value), do: ""
end
