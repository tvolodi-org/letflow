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
  and in Russian words and the typed pay month. The application printed is the newest draft or
  approved one of the card (by application date, then by creation time); a leave marked not
  needed is no application, and a card without one prints the empty form.

  T-4453 (HR slice H4, build task H4-3; design `docs/bp/hr/h4-dismissal.md` section 1) adds the two
  basis documents of a dismissal: the employee's APPLICATION (`hr_app_dismissal`) and the
  employer's NOTICE of a negative probation result (`hr_notice_dismissal`, with its grounds and,
  once approved, its number). The document printed is the newest draft or approved one of its
  kind for the card; a card without one prints the form prefilled with the employee only.

  T-4438 (HR slice H3, build task B7; design `docs/bp/hr/h3-hiring.md` section 6) adds the two
  forms of the card that the hiring order and the application do not carry: the labour contract
  (the shipped Word template `priv/print_templates/hr_contract.docx`) and the personal sheet
  (`priv/print_forms/hr_pers_sheet.json`).

  The FILLED print of the CONTRACT is built from the LABOUR CONTRACT REGISTER ROW of the employee
  (REQ-942, SR-21): the number of that row (the number the register screen shows, so a row
  without a number prints an empty cell), the date of the contract, the kind of the contract
  (open-ended or fixed-term, in the wording of the template), the dates of the work in Russian
  words, the position and the unit of the row (NOT of the assignment row: a printed contract
  shows the terms that were agreed, not the place of work today), the salary in figures and in
  Russian words (the helper of the shared value module, so the words and the figures state the
  SAME amount), the probation and the place of work of the row (the company's address in the
  language of the column when the row types none). The identity of the employee (the
  name, the IIN and the identity document as ordinary fields, D-277) is the card's, and the
  company and its BIN and the signer are the card's as well. The print NEVER falls back to the
  contract document: a card whose contract is not in the register prints the form with empty
  contract terms, and a row that was posted before the register carried the terms prints its
  number and its dates and no salary, no position, no probation and no typed place of work. The place
  where the contract is concluded is the optional `conclusion_place` of the register row and prints
  blank when the row names none. The per-language names of the city (`place.kk` and `place.ru`,
  T-5528) print the place typed on the contract, else the city of the company in the language of
  the column (`contract_place_kk` / `contract_place_ru` of the company record), else nothing. The
  citizenship and the registration and residence addresses are the
  card's, and so are the personal e-mail and the bank of the employee. The legal address, the bank and
  the contact e-mail are the company record's (T-5357). The term (clause 6.1, `term_length`, whole
  years only and in Russian only when the number agrees with "год"), the term in words (a template
  name) and the automatic renewal (`renewal_range`, the same term after the last day, clause 6.3.1)
  are derived from the dates of a fixed-term row. The `prolongation_range` slots of clauses 6.3.2 and
  6.3.3 name later periods and stay blank. A fact the platform does not hold prints blank: nothing is
  invented. In this contract only, an empty company
  country, post code, address or signer's preamble prints the line to fill in (T-5528).

  The FILLED print of the PERSONAL SHEET is the card itself (the personal sheet is not a
  document with a state: it is the employee card filled step by step, `docs/bp/hr/entities.md`
  section 1.8): the personnel number (the code of the org employee), the name fields, the
  gender, the birth data, the citizenship, the identity document, the IIN, the addresses, the
  family data, the education, the two flags, the position and the unit of the org structure and
  the status of the card.

  The wording of the contract clauses is the wording of the owner's reference contract, taken
  verbatim in Russian and in Kazakh (REQ-960 slice 1), so the Kazakh copy of every key of the
  form is official and the kk output carries no draft notice of the catalog.

  T-5085 (SR-19): four fields of the card (the citizenship, the kind of the identity document, its
  issuer and the education) are picked from the platform dictionaries, so the card stores the CODE of the
  value. The print shows the NAME of that code in the language of the print; a code no dictionary holds
  (an old free-text value) prints as it is.
  """

  import Ecto.Query, only: [from: 2]

  import Letflow.Modules.Hr.PrintValues,
    only: [
      count_words: 2,
      date_words: 2,
      days_text: 1,
      full_name: 1,
      name_of: 3,
      no_pay_clause?: 1,
      material_liability: 3,
      position_name: 3,
      position_of: 3,
      salary_text: 1,
      salary_words: 2,
      text: 1,
      type_name: 2,
      unit_of: 2,
      word_of: 2
    ]

  alias Letflow.Dictionaries
  alias Letflow.Documents.CompanyFacts
  alias Letflow.Modules.Hr.ContractClauses
  alias Letflow.Modules.Hr.DocumentSigner
  alias Letflow.Modules.Hr.LeaveMovements
  alias Letflow.Modules.Hr.PrintValues
  alias Letflow.Entities.Record.Latest
  alias Letflow.Modules.Hr.Leave
  alias Letflow.Modules.Hr.Registers
  alias Letflow.Modules.Hr.Signers
  alias Letflow.Modules.ReadApi
  alias Letflow.NumberSequences
  alias Letflow.Repo
  alias Letflow.Words

  @card "hr_employee_card"
  @application "hr_hiring_application"
  @leave_application "hr_leave_application"
  @contract_register "hr_contract_register"
  @employee "org_employee"
  @unit "org_unit"
  @company "org_legal_entity"
  @forms ~w(hr_app_dismissal hr_app_hire hr_app_leave hr_contract hr_notice_dismissal
            hr_pers_sheet hr_tax_ded)

  # The names of the labour contract beyond its layout (T-5364): the offered ones and the older
  # ones that still fill a company's own template.
  @contract_document ~w(probation_months probation_months_words term_words renewal_start_date
                        renewal_end_date renewal2_start_date renewal2_end_date
                        material_liability signer_name signer_position signer_preamble
                        signer_basis)
  # The labour contract is a shipped Word template (T-5358): the names that print an empty line
  # when unset, and its two signature blocks. The company's country, post code and address and the
  # signer's preamble are among them (T-5528): empty, they would print ", , ," and "в лице ,".
  # Only in this contract: every other form keeps printing them empty.
  @contract_fields ~w(org_name org_bin number contract_date place kind employee position unit
                      iin id_doc_kind id_doc_number id_doc_issuer id_doc_issue_date citizenship
                      registration_address start_date end_date salary salary_words probation
                      work_place annual_leave_days company_country company_post_code
                      company_legal_address signer_preamble)
  @contract_signatures [
    %{"key" => "employee", "parts" => ["name", "position"]},
    %{"key" => "employer", "parts" => ["name", "position"]}
  ]
  @contract_older ~w(employer employer_position employee_position employer_address employer_bank
                     employer_email employee_email employee_bank residence_address term_length
                     renewal_range prolongation_range)
  # The data names of the card documents that are facts of the employee: the field picker lists
  # them in the Employee group.
  @person_names ~w(employee iin id_doc_kind id_doc_number id_doc_issuer id_doc_issue_date
                   citizenship registration_address)

  @doc """
  The template names the card documents supply beside their layouts
  (`Letflow.Modules.Module.print_names/1`); `nil` for a form this module does not print.
  """
  @spec print_names(String.t()) :: Letflow.Modules.Module.print_names() | nil
  def print_names("hr_contract") do
    %{
      employee: @person_names ++ PrintValues.employee_names(),
      document: @contract_document ++ ContractClauses.names(),
      older: @contract_older,
      fields: @contract_fields,
      signatures: @contract_signatures,
      sentences: ContractClauses.names() ++ ["material_liability"]
    }
  end

  def print_names("hr_notice_dismissal") do
    %{employee: PrintValues.employee_names(), document: DocumentSigner.names(), older: []}
  end

  def print_names(form) when form in @forms,
    do: %{employee: PrintValues.employee_names(), document: [], older: []}

  def print_names(_form), do: nil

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
  def empty_data("hr_contract"), do: {:ok, "hr_contract", blank_contract()}
  def empty_data(form) when form in @forms, do: {:ok, form, %{}}
  def empty_data(_form), do: {:error, :invalid_form}

  @doc """
  What the filled print of the contract or the dismissal notice of the card warns about its signer
  (`Letflow.Modules.Hr.DocumentSigner.warnings/4`); `[]` for every other form or an unknown card.
  """
  @spec signer_warnings(term(), String.t(), term()) :: [String.t()]
  def signer_warnings(form, prefix, id) when form in ["hr_contract", "hr_notice_dismissal"] do
    case card(prefix, id) do
      {:ok, card} ->
        {date, document} =
          case form do
            "hr_contract" ->
              row = register_row(prefix, card["record_id"])
              {row && row["contract_date"], row}

            _ ->
              notice = dismissal_document(prefix, card, "notice")
              {notice["document_date"], notice}
          end

        DocumentSigner.warnings(prefix, company(prefix, card)["record_id"], date, document)

      _ ->
        []
    end
  end

  def signer_warnings(_form, _prefix, _id), do: []

  @doc """
  The form and the data of the FILLED print of a card document: `{:ok, form, data}`.

  The card is read FIRST: an id that is not a card of this tenant is the same 404 as an unknown
  one (INV-5), whatever the form says. Then the form: a form this module does not print is
  `{:error, :invalid_form}` (422).

  `lang` is the language of the print ("ru" or "kk"): the wording of the citizen word comes from
  the message catalog of that language. `words` is the language of the dates and numbers written
  in words on the card documents other than the contract (the contract writes them in `lang`):
  the plain print keeps the Russian words whatever `lang` is, and a company template's `name.kk`
  / `name.ru` build the data with `words` set to that language.
  """
  @spec data(term(), String.t(), term(), String.t(), String.t()) ::
          {:ok, String.t(), map()} | {:error, term()}
  def data(form, prefix, id, lang \\ "ru", words \\ "ru") when is_binary(prefix) do
    with {:ok, card} <- card(prefix, id),
         {:ok, form, data} <- card_data(form, prefix, card, lang, words) do
      # The facts of the company and of the employee, for every card document: the caller of a
      # card document reads the card (`:HrAccess`).
      company_facts = CompanyFacts.of(prefix, company(prefix, card), lang)
      facts = Map.merge(company_facts, PrintValues.employee_facts(card))

      {:ok, form, older_localized(merged(data, facts))}
    end
  end

  # The facts of the company carry their own per-language values ("localized", a language =>
  # name => value); a form that adds a value of its own in a language (the city of the contract,
  # T-5528) adds it beside them, never over them.
  defp merged(data, facts) do
    localized =
      Map.merge(
        Map.get(facts, "localized", %{}),
        Map.get(data, "localized", %{}),
        fn _code, mine, theirs -> Map.merge(mine, theirs) end
      )

    data
    |> Map.merge(facts)
    |> Map.put("localized", localized)
  end

  # The older name of the legal address follows the language of `.kk` / `.ru` like the offered one.
  defp older_localized(%{"employer_address" => _, "localized" => localized} = data) do
    localized =
      Map.new(localized, fn
        {code, %{"company_legal_address" => address} = values} ->
          {code, Map.put(values, "employer_address", address)}

        other ->
          other
      end)

    %{data | "localized" => localized}
  end

  defp older_localized(data), do: data

  defp card_data(form, prefix, card, lang, words) do
    case form do
      "hr_app_hire" -> {:ok, form, application(prefix, card, lang, words)}
      "hr_app_leave" -> {:ok, form, leave_application(prefix, card, lang, words)}
      "hr_app_dismissal" -> {:ok, form, dismissal_application(prefix, card, lang, words)}
      "hr_notice_dismissal" -> {:ok, form, dismissal_notice(prefix, card, lang, words)}
      "hr_tax_ded" -> {:ok, form, statement(prefix, card, lang, words)}
      "hr_contract" -> {:ok, form, contract(prefix, card, lang)}
      "hr_pers_sheet" -> {:ok, form, personal_sheet(prefix, card, lang, words)}
      _ -> {:error, :invalid_form}
    end
  end

  # --- the hiring application -------------------------------------------------------------------

  defp application(prefix, card, lang, words) do
    application = application_of(prefix, card["record_id"])
    company = company(prefix, card)
    signer = signer(prefix, company, application["application_date"])

    %{
      "org_name" => text(company["name"]),
      "director" => text(signer["name"]),
      "employee" => full_name(card),
      "position" => position_name(prefix, application["wished_position_id"], lang),
      "unit" => name_of(prefix, application["wished_unit_id"], @unit),
      "start_date" => date_words(application["wished_start_date"], words),
      "application_date" => date_words(application["application_date"], words),
      # The signature line of the applicant carries the name alone: the applicant does not hold
      # the wished position yet, so the position is not written under the line.
      "applicant" => full_name(card)
    }
  end

  # --- the leave application (T-4459, H5-4) -----------------------------------------------------

  # The leave application of the card: the newest draft or approved one that is not deleted. Its count is not
  # stored on a draft, so the read is the one of the leave slice (`Leave.get/2`), which computes
  # the count of the days and names the holidays it did not count.
  defp leave_application(prefix, card, lang, words) do
    application = leave_view(prefix, card["record_id"])
    company = company(prefix, card)
    signer = signer(prefix, company, application["application_date"])
    days = count_of(application)

    %{
      "org_name" => text(company["name"]),
      "director" => text(signer["name"]),
      "employee" => full_name(card),
      "position" => position_of(prefix, card, lang),
      "unit" => unit_of(prefix, card),
      "leave_type" => type_name(application["leave_type"], lang),
      "date_from" => date_words(application["date_from"], words),
      "date_to" => date_words(application["date_to"], words),
      "days" => days_text(days),
      "days_words" => count_words(days, words),
      "pay_month" => text(application["pay_month"]),
      "no_pay_clause" => no_pay_clause?(application["leave_type"]),
      "applicant" => full_name(card),
      "application_date" => date_words(application["application_date"], words)
    }
  end

  # The newest leave application of the card, read as the leave slice reads it.
  defp leave_view(prefix, card_id) do
    q =
      from(r in Latest,
        where:
          r.entity_type == ^@leave_application and not r.deleted and
            fragment("?->>'employee_id' = ?", r.field_values, ^card_id) and
            fragment("?->>'state' in ('draft', 'approved')", r.field_values),
        order_by: [
          desc: fragment("?->>'application_date'", r.field_values),
          desc: r.inserted_at,
          asc: r.record_id
        ],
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

  # --- the basis documents of a dismissal (T-4453, H4-3) ----------------------------------------

  defp dismissal_application(prefix, card, lang, words) do
    document = dismissal_document(prefix, card, "application")

    Map.merge(dismissal_common(prefix, card, document, lang), %{
      "director" => text(signer_of(prefix, card, document)["name"]),
      "applicant" => full_name(card),
      "application_date" => date_words(document["document_date"], words)
    })
  end

  defp dismissal_notice(prefix, card, lang, words) do
    document = dismissal_document(prefix, card, "notice")

    signer =
      DocumentSigner.printed(
        prefix,
        company(prefix, card)["record_id"],
        document["document_date"],
        document,
        lang
      )

    grounds =
      document["grounds"]
      |> List.wrap()
      |> Enum.with_index(1)
      |> Enum.map(fn {line, no} -> %{"no" => Integer.to_string(no), "ground" => text(line)} end)

    Map.merge(dismissal_common(prefix, card, document, lang), %{
      "number" => notice_number(prefix, document),
      "notice_date" => date_words(document["document_date"], words),
      "postal_address" => text(document["postal_address"]),
      "personal_email" => text(document["personal_email"]),
      "subject" => text(document["title"]),
      "no_subject" => text(document["title"]) == "",
      "legal_basis" => text(document["legal_basis"]),
      "no_legal_basis" => text(document["legal_basis"]) == "",
      "grounds" => grounds,
      "signer" => signer["name"],
      "signer_name" => signer["name"],
      "signer_position" => signer["title"],
      "signer_preamble" => signer["preamble"],
      "signer_basis" => signer["basis"]
    })
  end

  defp dismissal_common(prefix, card, document, lang) do
    company = company(prefix, card)

    position =
      if document["position_id"],
        do: position_name(prefix, document["position_id"], lang),
        else: position_of(prefix, card, lang)

    unit =
      if document["unit_id"],
        do: name_of(prefix, document["unit_id"], @unit),
        else: unit_of(prefix, card)

    %{
      "org_name" => text(company["name"]),
      "org_bin" => text(company["bin"]),
      "employee" => full_name(card),
      "position" => position,
      "unit" => unit,
      "place" => text(document["place"]),
      "free_text" => text(document["free_text"]),
      "no_free_text" => text(document["free_text"]) == ""
    }
  end

  defp signer_of(prefix, card, document),
    do: signer(prefix, company(prefix, card), document["document_date"])

  defp notice_number(prefix, %{"register_row_id" => row}) when is_binary(row),
    do: NumberSequences.number_for("hr_notice_register", row, prefix) || ""

  defp notice_number(_prefix, _document), do: ""

  # The newest draft or approved document of the kind for the card, or an empty map.
  defp dismissal_document(prefix, card, kind) do
    q =
      from(r in Latest,
        where:
          r.entity_type == "hr_dismissal_document" and not r.deleted and
            fragment("?->>'employee_id' = ?", r.field_values, ^card["record_id"]) and
            fragment("?->>'kind' = ?", r.field_values, ^kind) and
            fragment("?->>'state' in ('draft', 'approved')", r.field_values),
        order_by: [
          desc: fragment("?->>'document_date'", r.field_values),
          desc: r.inserted_at,
          asc: r.record_id
        ],
        limit: 1,
        select: r.field_values
      )

    Repo.one(q, prefix: prefix) || %{}
  end

  # --- the tax-deduction statement ---------------------------------------------------------------

  defp statement(prefix, card, lang, words) do
    company = company(prefix, card)

    %{
      "org_name" => text(company["name"]),
      "org_bin" => text(company["bin"]),
      "employee" => full_name(card),
      "iin" => text(card["iin"]),
      "statement_date" => date_words(card["tax_deduction_statement_date"], words),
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

  # The empty print of the contract: every clause of the file with its value slots empty, in each
  # language of the file.
  defp blank_contract do
    shape = %{fixed_term?: true, probation?: true}

    # the one clause name the file writes without a language suffix is at the top level too
    %{
      "notice_clause_number" =>
        ContractClauses.sentences("ru", %{}, shape)["notice_clause_number"],
      "localized" => Map.new(["ru", "kk"], &{&1, ContractClauses.sentences(&1, %{}, shape)})
    }
  end

  # --- the labour contract (T-4438, H3 B7; REQ-942, SR-21) --------------------------------------

  # The labour contract of the card is the LABOUR CONTRACT REGISTER ROW of the employee (REQ-942):
  # the number, the date, the kind, the dates of the work, the position, the unit, the salary, the
  # probation and the place of work of that row. The identity of the employee is the card's, the
  # company and its BIN and the signer are the card's as well. The print NEVER falls back to the
  # contract document: a card whose contract is not in the register prints the form with empty
  # contract terms, and a row posted before the register carried the terms prints its number and
  # its dates and no terms: nothing is invented.
  defp contract(prefix, card, lang) do
    row = register_row(prefix, card["record_id"])
    terms = row || %{}
    company = company(prefix, card)

    signer =
      DocumentSigner.printed(prefix, company["record_id"], terms["contract_date"], row, lang)

    position = position_name(prefix, terms["position_id"], lang)
    term = contract_term(terms, lang)

    data = %{
      "org_name" => text(company["name"]),
      "org_bin" => text(company["bin"]),
      "number" => contract_number(prefix, row),
      "contract_date" => date_words(terms["contract_date"], lang),
      # The city where the contract is concluded is the optional `conclusion_place` of the register
      # row (REQ-960 slice 2); a row that names none prints it blank: nothing is invented. The
      # per-language names (`place.kk` / `place.ru`) fall back to the city of the company (T-5528).
      "place" => text(terms["conclusion_place"]),
      "kind" => kind_word(terms, lang),
      "employee" => full_name(card),
      "employee_position" => position,
      "position" => position,
      # The owner's sentence, only for a contract posted with the mark of its position (T-5367).
      "material_liability" => material_liability(terms["materially_liable"], position, lang),
      "unit" => name_of(prefix, terms["unit_id"], @unit),
      "iin" => text(card["iin"]),
      "id_doc_kind" => dictionary_name(prefix, "legal_document_types", card["id_doc_kind"], lang),
      "id_doc_number" => text(card["id_doc_number"]),
      "id_doc_issuer" =>
        dictionary_name(prefix, "state_organizations", card["id_doc_issuer"], lang),
      "id_doc_issue_date" => date_words(card["id_doc_issue_date"], lang),
      "start_date" => date_words(terms["start_date"], lang),
      "end_date" => date_words(terms["end_date"], lang),
      "salary" => salary_text(terms["salary"]),
      "salary_words" => salary_words(terms["salary"], lang),
      "probation" => probation(terms, lang),
      "probation_months" => probation_months(terms),
      "probation_months_words" => count_words(probation_months_count(terms), lang),
      "work_place" => work_place(terms["work_place"], company, lang),
      "citizenship" => dictionary_name(prefix, "countries", card["citizenship"], lang),
      "registration_address" => text(card["registration_address"]),
      "residence_address" => text(card["residence_address"]),
      # The requisites of both parties (REQ-960 clause wording): the company record and the card.
      "employer_address" => text(company["legal_address"]),
      "employer_bank" =>
        requisites([company["bank_account"], company["bank_name"], company["bank_bik"]]),
      "employer_email" => text(company["contact_email"]),
      "employee_email" => text(card["personal_email"]),
      "employee_bank" => requisites([card["bank_account"], card["bank_name"], card["bank_bik"]]),
      # The term and the automatic renewal, derived from the dates of a fixed-term row. The
      # renewal period fills clause 6.3.1 only: the slots of 6.3.2 and 6.3.3 name LATER periods,
      # which no date of the row states, so they stay blank.
      "term_length" => term.length,
      "term_words" => term.words,
      "renewal_start_date" => term.renewal_start,
      "renewal_end_date" => term.renewal_end,
      "renewal2_start_date" => term.renewal2_start,
      "renewal2_end_date" => term.renewal2_end,
      "renewal_range" => term.range,
      "prolongation_range" => "",
      "employer" => signer["name"],
      "employer_position" => signer["title"],
      "signer_name" => signer["name"],
      "signer_position" => signer["title"],
      "signer_preamble" => signer["preamble"],
      "signer_basis" => signer["basis"],
      "annual_leave_days" => annual_leave_days(prefix, row)
    }

    # The clauses that state a TERM are printed only for a fixed-term row, and the clauses that
    # state a PROBATION only for a row that carries a probation (REQ-960 slice 1). A card without
    # a register row has no contract at all, so it prints every clause with its slots empty.
    data
    |> Map.merge(ContractClauses.sentences(lang, data, clause_shape(terms, row)))
    |> Map.put("localized", places(terms, company))
  end

  # The city of the contract in the language of each column (T-5528): the place typed on this
  # contract, else the city of the company in that language, else nothing. The plain name (`place`)
  # keeps its own meaning: the place typed on the contract. The values sit under the name of
  # their language like every other per-language value ("localized").
  defp places(terms, company) do
    typed = text(terms["conclusion_place"])

    Map.new(["kk", "ru"], fn code ->
      city = text(company["contract_place_" <> code])
      {code, %{"place" => if(typed == "", do: city, else: typed)}}
    end)
  end

  # The place of work of the contract: the place typed on the contract, else the company's address
  # in the language of the column (its single address when that language has none). The file ends
  # the sentence itself, so a closing full stop of the value is dropped.
  defp work_place(typed, company, lang) do
    [typed, company["legal_address_" <> lang], company["legal_address"]]
    |> Enum.map(&String.replace(text(&1), ~r/[\s.]+\z/u, ""))
    |> Enum.find("", &(&1 != ""))
  end

  # The paid annual leave of the contract: fixed on the register row at approval, else (a row
  # approved before T-5358, or no row) the company setting of today or the country minimum.
  defp annual_leave_days(prefix, row) do
    case row && row["annual_leave_days"] do
      days when is_integer(days) -> Integer.to_string(days)
      _ -> Integer.to_string(LeaveMovements.annual_days(prefix))
    end
  end

  defp clause_shape(_terms, nil), do: %{fixed_term?: true, probation?: true}

  defp clause_shape(terms, _row),
    do: %{
      fixed_term?: terms["kind"] == "fixed_term",
      probation?: probation_months_count(terms) != nil
    }

  # The account, the bank and the BIK of one party, what of the three is held.
  defp requisites(values),
    do: values |> Enum.map(&text/1) |> Enum.reject(&(&1 == "")) |> Enum.join(", ")

  # The term of a fixed-term row, in the words of the print language. `range` fills the clause
  # 6.3.1 "... на срок с {{renewal_range}}" ("X по Y"; the Kazakh clause takes the two dates with a
  # dash). `length` fills the clause 6.1 "сроком на {{term_length}} год". An open-ended contract, or one without two dates, has no term: nothing is printed.
  defp contract_term(%{"kind" => "fixed_term"} = terms, lang) do
    case PrintValues.term(terms["start_date"], terms["end_date"], lang) do
      {:ok, term} ->
        from = date_words(term.renewal_start, lang)
        to = date_words(term.renewal_end, lang)
        join = if lang == "kk", do: " – ", else: " по "

        %{
          length: term_length(term.years, lang),
          words: term.words,
          renewal_start: from,
          renewal_end: to,
          renewal2_start: date_words(term.renewal2_start, lang),
          renewal2_end: date_words(term.renewal2_end, lang),
          range: from <> join <> to
        }

      :none ->
        no_term()
    end
  end

  defp contract_term(_terms, _lang), do: no_term()

  defp no_term,
    do: %{
      length: "",
      words: "",
      renewal_start: "",
      renewal_end: "",
      renewal2_start: "",
      renewal2_end: "",
      range: ""
    }

  # The number of the clause 6.1, whose unit word is fixed: "жыл" agrees with every number, "год"
  # only with a number that ends in 1 (not 11). Any other term (parts of a year, or 2 years in
  # Russian) prints the slot blank rather than a broken sentence.
  defp term_length(nil, _lang), do: ""
  defp term_length(years, "kk"), do: Integer.to_string(years)

  defp term_length(years, _lang) do
    if rem(years, 10) == 1 and rem(years, 100) != 11, do: Integer.to_string(years), else: ""
  end

  # The length of the probation of the row: the months in figures and in words (the wording of
  # the clause 1.5 of the reference contract names both). A row without a probation carries
  # nothing: nothing is invented.
  defp probation_months_count(terms) do
    case terms["probation_months"] do
      n when is_integer(n) and n > 0 ->
        n

      s when is_binary(s) ->
        case Integer.parse(s) do
          {n, ""} when n > 0 -> n
          _ -> nil
        end

      _ ->
        nil
    end
  end

  defp probation_months(terms) do
    case probation_months_count(terms) do
      nil -> ""
      n -> Integer.to_string(n)
    end
  end

  # The number of the printed contract: the number of its register row, the number the register
  # screen shows (`Letflow.Modules.Hr.Registers.contract_number/2`). A row without a number prints
  # an empty cell: nothing is invented.
  defp contract_number(_prefix, nil), do: ""

  defp contract_number(prefix, row) do
    case Registers.contract_number(prefix, row["record_id"]) do
      "" -> ""
      number -> "№ " <> number
    end
  end

  # The kind of the contract in the wording of the template (the tenant's own copy carries it).
  defp kind_word(%{"kind" => "fixed_term"}, lang),
    do: word_of("hr_contract.kind_fixed_term", lang)

  defp kind_word(%{"kind" => "open_ended"}, lang),
    do: word_of("hr_contract.kind_open_ended", lang)

  defp kind_word(_contract, _lang), do: ""

  # The probation of the contract: the two dates in the words of the print language.
  defp probation(contract, lang) do
    [contract["probation_from"], contract["probation_to"]]
    |> Enum.map(&date_words(&1, lang))
    |> Enum.reject(&(&1 == ""))
    |> Enum.join(" - ")
  end

  # --- the personal sheet (T-4438, H3 B7) --------------------------------------------------------

  # The personal sheet is the card itself (the entities page 1.8: it is not a document with a
  # state, it is the employee card filled step by step), so it carries the fields of the card and
  # the two names of the org structure.
  defp personal_sheet(prefix, card, lang, words) do
    employee = employee_of(prefix, card["org_employee_id"])

    %{
      "personnel_number" => text(employee["code"]),
      "surname" => text(card["surname"]),
      "name" => text(card["name"]),
      "patronymic" => text(card["patronymic"]),
      "gender" => gender_word(card, lang),
      "birth_date" => date_words(card["birth_date"], words),
      "birth_place" => text(card["birth_place"]),
      "citizenship" => dictionary_name(prefix, "countries", card["citizenship"], lang),
      "id_doc_kind" => dictionary_name(prefix, "legal_document_types", card["id_doc_kind"], lang),
      "id_doc_number" => text(card["id_doc_number"]),
      "id_doc_issuer" =>
        dictionary_name(prefix, "state_organizations", card["id_doc_issuer"], lang),
      "id_doc_issue_date" => date_words(card["id_doc_issue_date"], words),
      "iin" => text(card["iin"]),
      "registration_address" => text(card["registration_address"]),
      "residence_address" => text(card["residence_address"]),
      "family_data" => text(card["family_data"]),
      "education" => dictionary_name(prefix, "education_levels", card["education"], lang),
      "pensioner" => flag(card["pensioner"], lang),
      "disability" => flag(card["disability"], lang),
      "position" => position_name(prefix, employee["position_id"], lang),
      "unit" => name_of(prefix, employee["org_unit_id"], @unit),
      "status" => status_word(card, lang)
    }
  end

  # The name of a value of a platform dictionary in the language of the print (T-5085, SR-19): the card
  # stores the CODE of the value (the citizenship, the kind of the identity document, its issuer and the
  # education), the print shows the NAME of that code. A code no dictionary holds (an old free-text value)
  # prints as it is: nothing is invented.
  defp dictionary_name(prefix, dictionary, code, lang) do
    with code when is_binary(code) and code != "" <- code,
         {:ok, value} <- Dictionaries.get(prefix, dictionary, code) do
      Map.get(value.names, lang) || Map.get(value.names, "ru") || Map.get(value.names, "en") ||
        code
    else
      _ -> text(code)
    end
  end

  # The gender of the card in the wording of the template (A-30).
  defp gender_word(card, lang) do
    with {:ok, word} <-
           Words.gender_form(
             card["gender"],
             word_of("hr_pers_sheet.gender_male", lang),
             word_of("hr_pers_sheet.gender_female", lang)
           ) do
      word
    else
      _ -> ""
    end
  end

  # A flag of the card: "yes" or "no" in the wording of the template.
  defp flag(true, lang), do: word_of("hr_pers_sheet.yes", lang)
  defp flag(false, lang), do: word_of("hr_pers_sheet.no", lang)
  defp flag(_value, _lang), do: ""

  # The status of the card in the wording of the template.
  defp status_word(%{"status" => "candidate"}, lang),
    do: word_of("hr_pers_sheet.status_candidate", lang)

  defp status_word(%{"status" => "working"}, lang),
    do: word_of("hr_pers_sheet.status_working", lang)

  defp status_word(%{"status" => "dismissed"}, lang),
    do: word_of("hr_pers_sheet.status_dismissed", lang)

  defp status_word(_card, _lang), do: ""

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

  # The labour contract register row of the employee: the newest one that is not deleted, by the
  # contract date (the order of the register list, `Letflow.Modules.Hr.Registers.contracts/2`), so
  # the print shows the row the register screen shows.
  defp register_row(prefix, card_id) when is_binary(card_id) do
    q =
      from(r in Latest,
        where:
          r.entity_type == ^@contract_register and not r.deleted and
            fragment("?->>'employee_id' = ?", r.field_values, ^card_id),
        order_by: [desc: fragment("?->>'contract_date'", r.field_values), asc: r.record_id],
        limit: 1
      )

    case Repo.one(q, prefix: prefix) do
      nil -> nil
      row -> with_author(prefix, Map.merge(row.field_values, %{"record_id" => row.record_id}))
    end
  end

  defp register_row(_prefix, _card_id), do: nil

  # A row that stored no signer follows the list, and the default of the list is the creator of the
  # contract (T-5366): the row does not carry them, the contract does.
  defp with_author(prefix, %{"signer_snapshot" => %{"none" => true}, "contract_id" => id} = row) do
    case ReadApi.lookup(prefix, id, ["hr_contract"]) do
      {:ok, %{"drafted_by" => author}} -> Map.put(row, "drafted_by", author)
      _ -> row
    end
  end

  defp with_author(_prefix, row), do: row

  # The org employee of the card: the personnel number and the two names of the org structure.
  defp employee_of(prefix, id) when is_binary(id) do
    case ReadApi.lookup(prefix, id, [@employee]) do
      {:ok, employee} -> employee
      _ -> %{}
    end
  end

  defp employee_of(_prefix, _id), do: %{}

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
