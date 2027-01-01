defmodule Letflow.Modules.Hr.Router do
  @moduledoc """
  T-4405 (HR slice H1, build task B2): the routes of module `hr`, mounted by
  `Letflow.Routers.Modules` at `/api/v1/modules/hr`.

  | Route | Permission | Ok |
  |---|---|---|
  | `GET /employees` (query `surname`, `iin`, `code` (exact), `surname_prefix` (the start of the surname, for the picker of the employee, SR-15), `archived=true` to include archived cards, `limit`, `cursor`) | `:HrAccess` | 200 `{"items", "next_cursor"}` |
  | `POST /employees` (org employee + card, one transaction, `Letflow.Modules.Hr.Cards`) | `:HrAccess` | 201 card, `warnings` |
  | `GET /employees/:id` (card record id) | `:HrAccess` | 200 card; 404 unknown id |
  | `PATCH /employees/:id` (the changed card fields) | `:HrAccess` | 200 card; 404 unknown id; 422 `card_read_only`, `field_invalid`, `field_not_allowed` |
  | `GET /employees/:id/history` (the change log) | `:HrAccess` | 200 `{"items": [...]}`; 404 unknown id |

  T-4408 (HR slice H1, build task B5) adds the Company signer with a date range:

  | Route | Permission | Ok |
  |---|---|---|
  | `GET /signers` (query `legal_entity_id`, optional) | `:HrAccess` | 200 `{"items": [...]}` |
  | `POST /signers` (body `legal_entity_id`, `name`, `title`, `valid_from`, and optional `valid_to`, `employee_id`, `title_kk`, `basis`, `basis_number`, `basis_date`, `preamble_kk`, `preamble_ru`, `main`) | `:HrAccess` | 201 the new period; 422 `signer_start_taken`, `signer_period_overlap`, `legal_entity_inactive`, `field_invalid`, `field_not_allowed`; 404 `legal_entity_not_found` |

  T-5311 (REQ-948) adds the change of a period of the company of the caller:

  | Route | Permission | Ok |
  |---|---|---|
  | `GET /signers?card_id=&date=&author=` (T-5366) | `:HrAccess` | the signers a document of that employee may name, `default_id`, `company_id` |
  | `PATCH /signers/:id` (body `name`, `title`, `valid_to` and the optional fields of the add) | `:HrAccess` | 200 the changed period; 422 `signer_period_overlap`, `signer_start_taken`, `signer_period_in_use`, `field_invalid`, `field_not_allowed`; 404 for an id that is not a period of this tenant |

  T-4434 (H3 B5) adds the tax-deduction ticks of the card:

  | Route | Ok |
  |---|---|
  | `PUT /employees/:id/deductions` (body: the nine ticks and the date of the statement) | 200 the card; 404 for any id that is not a card of this tenant |

  T-4437 (H3 B6) adds the print of the two card documents of the hiring (the application and the
  tax-deduction statement), filled and empty:

  | Route | Ok |
  |---|---|
  | `GET /employees/:id/print` (query `form`, `format` `pdf`/`docx`, `lang` `ru`/`kk`) | 200 the printed form; 404 for any id that is not a card of this tenant; 422 `invalid_form`, `invalid_format`, `invalid_lang` |
  | `GET /employees/print-empty` (query `form`, `format`, `lang`) | 200 the empty form of the card document; 422 `invalid_form`, `invalid_format`, `invalid_lang` |

  T-5464 (the follow-up of T-5358) adds the read of the languages that come out of ONE file
  (the labour contract is one Word file with a Kazakh and a Russian column), so the print asks
  no language for it:

  | Route | Ok |
  |---|---|
  | `GET /employees/print-languages` | 200 `{"forms": {form: [language]}}`: the languages of every card document that share one file, an empty list for a form that prints a file per language |

  T-4425 (H2 B2) adds the draft order routes, all `:HrAccess` (the Chief HR Officer list):

  | Route | Ok |
  |---|---|
  | `GET /orders?series=&state=&year=` | 200 `{"items": [...], "truncated": bool}`; an approved order carries its `number` |
  | `POST /orders` | 201 the order |
  | `GET /orders/:id` | 200 the order (with its `number` once approved); 404 for any id that is not an order of this tenant (INV-5) |
  | `PATCH /orders/:id` | 200 the order; 422 `order_not_draft` |
  | `DELETE /orders/:id` | 204; 422 `order_not_draft` |
  | `GET /orders/:id/history` | 200 `{"items": [...], "truncated": bool}` (the facts of the order's life); 404 for any id that is not an order of this tenant (INV-5) |

  T-4426 (H2 B3): `POST /orders/:id/approve` (Execute and approve, mode one person) answers 200 with
  the order and its formatted `number`; 422 `order_not_draft`, `order_date_outside_period`,
  `kind_not_postable`, and for a `dismissal` order the refusals of its rules R1 to R6 (T-4452).
  T-4431 (B7): with a stored `hr` approval route (mode by process roles) the same route EXECUTES a draft
  (200 the order, state `executed`) and then takes the stage's decision (body `decision` `approve` or
  `reject`, default `approve`; 200 the approved order, or the draft again after a rejection); 422
  `order_not_executed`, `invalid_decision`, `approval_not_pending` and the stage's `approval_route_*` refusals.

  T-4427 (H2 B4): `POST /orders/:id/cancel` (body `reason`, `basis`, optional `order_date`) creates
  the cancelling draft, 201; 422 `order_not_cancellable`. Approving that draft through
  `/approve` cancels the cited order, reverses its kind and logs its number in the gap log.

  T-4826 (H2; the gap analysis P-02, BP-HR-23) adds the history of one order:
  `GET /orders/:id/history` answers 200 `{"items": [...], "truncated": bool}` with the facts of the
  order's life (the row is the fact, the actor, the display name of the actor and the instant), and
  404 for any id that is not an order of this tenant (INV-5, INV-10).

  T-4428 (H2 B5) adds the print of an order and the two states after the approval:

  | Route | Ok |
  |---|---|
  | `POST /orders/:id/print` (query `format` `pdf`/`docx`, `lang` `ru`/`kk`) | 200 the printed form (`application/pdf` or the `.docx`); the state becomes `printed` and the number is fixed; 404 for any id that is not an order of this tenant; 422 `order_not_approved`, `print_not_available`, `invalid_format`, `invalid_lang` |
  | `POST /orders/:id/close` | 200 the order; the state becomes `closed`; 422 `order_not_printed` |
  | `GET /orders/print-empty?kind=` (query `format`, `lang`; `type` for the kind `dismissal`) | 200 the empty form of the kind; 422 `unknown_order_kind`, `invalid_format`, `invalid_lang` |

  The print of the filled order and the empty form use the KZ default templates of the kinds
  (`hr_order_bonus`, `hr_order_cancel`, `hr_order_hire`); a `.docx` of a tenant that has an own
  active copy of the template is filled from that copy (0089 S3), and a template that no longer
  passes the check is printed in the standard layout instead (200; REQ-943): the answer carries
  `x-letflow-template-layout: standard-fallback` and `x-letflow-own-template: outdated`, and one audit
  row names the caller. A copy that cannot be checked (the scanner is down) is a 500 with no bytes.
  The two card documents of the hiring have their own templates (`hr_app_hire`, `hr_tax_ded`) and
  their own two print routes above.

  T-4592 adds the print of the REGISTER of one series, all `:HrAccess`:

  | Route | Ok |
  |---|---|
  | `GET /orders/print-register?series=` (query `series` `ls`/`k`/`p`, `state`, `year`, `format` `pdf`/`docx`, `lang` `ru`/`kk`) | 200 the printed register (the filtered list of the orders of the series, one line per order: the number, the date, the kind and the employees; the KZ default template `hr_order_register`); 422 `field_invalid` (the series, the state or the year is not one the module knows), `invalid_format`, `invalid_lang` |

  The register holds no IIN and no document number (`docs/bp/hr/controls.md` section 5, "Printed
  registers"); a draft has no number yet, so its line carries none.

  A caller without `:HrAccess` is refused at the request edge (403) with the same answer for every
  id, so an id is no oracle. 422 codes: `unknown_order_kind`, `employees_invalid`, `field_invalid`,
  `field_not_allowed`, `dates_required`, `date_is_working_day`, `hours_invalid`, `consent_required`,
  `period_invalid`, `destination_required` (T-4591, the body of the time kinds), `timesheet_month_closed` (T-4697: the approval or the cancelling order of a time order with a day in a closed month), `unit_inactive`,
  `position_inactive`, `position_not_in_unit`, `transfer_no_change` (T-4775: the data checks of the
  transfer order), `order_not_draft`, `order_not_approved`, `order_not_printed`,
  `print_not_available`, `card_read_only` (a dismissed card is read-only:
  `docs/bp/hr/h1-module-shell.md` section 5, В9). The order routes also answer 404 for
  `unit_not_found` and `position_not_found` (T-4775: a unit or a position that is not there, or
  that belongs to another tenant, is the plain 404 of a record that does not exist).

  T-4430 (H2 W2, BP-HR-24) adds the numbering of the HR series, guarded by `:HrAccess` (the Chief
  HR Officer; the administrator's `GET /number-sequences` is guarded by `:NumberSequencesManage`,
  which he does not hold):

  | Route | Ok |
  |---|---|
  | `GET /series` | 200 `{"series": [{"series", "key", "letters", "period", "counter", "next_number"}], "gap_log": [...]}` |

  T-4443 (H7-2) adds the director's read, guarded by `:HrOrdersSignRead` (granted to a role
  through the tenant overlay, never by an administrator's catch-all): `GET /orders-for-signature`
  (approved and printed orders, oldest first), `GET /orders-for-signature/:id` (the printed
  fields only) and `POST /orders-for-signature/:id/print` (the printed form; the state is NOT
  changed; one print log line). Every refusal answers the plain 404 (INV-5).

  T-4436 (H3 B3) adds the hiring process (`Letflow.Modules.Hr.HiringProcess`) and the probation
  mark, all `:HrAccess`:

  | Route | Ok |
  |---|---|
  | `GET /hirings` (`?mine=true`: only the open hirings the caller started) | 200 `{"items": [...], "truncated": bool}` |
  | `POST /hirings` | 201 a new hiring, step 1 open; 409 `definition_not_active` |
  | `GET /hirings/:id` | 200 the hiring; 404 for any id that is not a hiring of this tenant |
  | `POST /hirings/:id/steps/:step/complete` | 200 the hiring; 422 `step_not_current`, `step_evidence_missing`, `already_hiring` |
  | `POST /hirings/:id/steps/:step/not-needed` (body `reason`) | 200 the hiring; 422 `step_required`, `field_invalid` |
  | `POST /hirings/:id/cancel` (body `reason`, T-4587) | 200 the hiring, state `cancelled`, its draft documents deleted; 422 `field_invalid`, `hiring_not_open`, `hiring_order_approved` (`order_id`: cancel that order by a cancelling order) |
  | `POST /employees/:id/archive` (body `reason`, required) and `POST /employees/:id/restore` (T-4742; no delete) | 200 the card; 404 unknown or foreign id; 422 `reason_required`, `reason_too_long`, `already_archived`, `not_archived`, `card_read_only` (a dismissed card is read-only, like on every other write path of the card) |
  | `POST /employees/:id/probation-passed` | 200 the card; 422 `not_working`, `no_probation`, `already_passed` |

  T-4451 (H4-1) adds the basis documents of a dismissal (`Letflow.Modules.Hr.DismissalDocuments`),
  all `:HrAccess`; the dismissal order itself is `POST /orders` with kind `dismissal`:

  | Route | Ok |
  |---|---|
  | `POST /dismissal-documents` (body `kind` `application`/`notice`, `employee_id`, ...) | 201 the draft; 422 `not_working`, `no_probation`, `already_passed`, `dismissal_open`, `employees_invalid`, `field_invalid`, `field_not_allowed` |
  | `GET /dismissal-documents/:id` | 200 the document; 404 for any id that is not one of this tenant |
  | `POST /dismissal-documents/:id/approve` | 200 the document, a notice with its `number`; 422 `document_not_draft`, `order_date_outside_period` |
  | `DELETE /dismissal-documents/:id` | 204 (a draft); 422 `document_not_draft` |
  | `POST /dismissal-documents/:id/cancel` | 200 the cancelled document; 422 `document_not_approved`, `dismissal_open` |

  T-4457 (H5-2) adds the leave application (`Letflow.Modules.Hr.Leave`), all `:HrAccess`; the
  leave order goes through the order routes above (kind `leave`):

  | Route | Ok |
  |---|---|
  | `POST /leave-applications` | 201 a draft (or, with `not_needed_reason`, one marked not needed) |
  | `GET /leave-applications/:id` | 200 it; 404 for any id that is not an application of this tenant |
  | `PATCH /leave-applications/:id` | 200 the changed draft |
  | `POST /leave-applications/:id/approve` | 200 the approved application with its count |
  | `DELETE /leave-applications/:id` | 204 the draft is deleted; 422 `application_not_draft` |

  T-4836 (the gap analysis P-12) adds the approval of a contract, `:HrAccess`:

  | Route | Ok |
  |---|---|
  | `GET /employees/:id/contracts` and `POST /employees/:id/contracts` (REQ-941 part 2: the contract form of the card) | 200 the contract, its register number and state and its assignment row (GET writes nothing); POST 201 when the register row is created, 200 otherwise; 404 for any id that is not a card of this tenant; 422 `field_invalid`, `field_not_allowed`, `card_read_only`, `contract_already_posted` (the 422 of a field names it in `field`) |
  | `POST /contracts/:id/approve` | 200 a summary of the contract with its `number`, one row posted to the contract register; 404 for any id that is not a contract of this tenant; 422 `contract_already_approved` |

  T-4441 (H3 B10) adds the two registers of the hiring, all `:HrAccess`; they are read-only
  reports (the rows are written by the approve event of their document, never by hand):

  | Route | Ok |
  |---|---|
  | `GET /registers/contracts` (query `from`, `to` — the period of the contract date) | 200 `{"items": [...], "truncated": bool}`; 422 `field_invalid` |
  | `GET /registers/assignments` (query `from`, `to` — the period the assignment overlaps) | 200 `{"items": [...], "truncated": bool}`; 422 `field_invalid` |

  T-4458 (H5-3) adds the leave balance register of a card (`Letflow.Modules.Hr.LeaveMovements`),
  all `:HrAccess`:

  | Route | Ok |
  |---|---|
  | `GET /employees/:id/leave-balance` (query `as_of`, `accrual=months`) | 200 `{"employee_card_id", "balance", "movements", "as_of", "earned", "recalculated_balance"}`; 404 for any id that is not a card of this tenant; 422 `field_invalid` |
  | `POST /employees/:id/leave-balance/corrections` (body `days`, `reason`) | 201 the new movement; 422 `reason_required`, `reason_too_long`, `days_invalid`, `field_not_allowed` |

  `balance` is the STORED balance (the sum of the movements of the register);
  `recalculated_balance` adds the earned days, computed on read to `as_of` (T-4593).

  `:HrOfficersManage` is gone with the Chief HR Officer list (T-4555, owner D-276 point 1,
  14 Dec 2026): the HR module follows the normal model, so `:HrAccess` is granted to a ROLE
  through the tenant overlay (`Letflow.Api.TenantGrants`), and every user who holds that role
  gets the HR routes. The tenant is `scoped_opts[:prefix]` only (INV-1); no route takes a tenant
  identifier and a `tenant_id` in the body is never read (INV-10). The HR routes of B3 to B5 check
  `:HrAccess`, which a user holds through a role that carries the grant.

  T-4776 (HR slice 9, H9-1) adds the working calendar of a year, all `:HrAccess`:

  | Route | Ok |
  |---|---|
  | `GET /working-calendar?year=` | 200 `{"items": [...], "year": n, "source": "company"｜"country", "schedule": {...}, "today": "YYYY-MM-DD"}`; 422 `field_invalid` |
  | `GET /working-calendar/:id` | 200 the day; 404 for any id that is not a day of this tenant (INV-5) |
  | `GET /working-calendar/:id/history` | 200 the change log of that day (`{"items": [...], "truncated": false}`); 404 for any id that is not a day of this tenant and for a day that was deleted (INV-5) |
  | `POST /working-calendar/:year/take-over` | 200 the year; 422 `calendar_year_taken`, `field_invalid` |
  | `POST /working-calendar` | 201 the day (the other half of a swap carries its `pair_id` and is read through `GET /working-calendar/:id`); 422 `calendar_year_not_taken`, `calendar_kind_unknown`, `calendar_name_required`, `calendar_name_too_long`, `calendar_day_exists`, `calendar_transfer_dates_required`, `calendar_transfer_same_date`, `field_invalid`, `field_not_allowed` |
  | `PATCH /working-calendar/:id` | 200 the day; 404 for an unknown id; 422 `calendar_day_cancelled`, `calendar_day_exists`, `calendar_transfer_dates_required`, `calendar_transfer_same_date`, `field_invalid`, `field_not_allowed` |
  | `POST /working-calendar/:id/cancel` | 200 the day, state `cancelled`; 422 `calendar_day_cancelled` |
  | `DELETE /working-calendar/:id` | 204 (the row, or both rows of a swap); 422 `calendar_day_in_use` |

  The print routes of H9-2 (`/working-calendar/print` and `/working-calendar/print-empty`) come
  with the template `hr_working_calendar`; they are declared BEFORE `GET /working-calendar/:id`.
  The FILLED print writes the print log line (the control of the slice, `docs/bp/hr/controls.md`
  section 5); the EMPTY print is the same sheet with the cells empty -- it carries the year, the
  company and the head, but no day of the calendar (no date, no letter, no name) -- and writes no
  print log line.
  """

  use Letflow.Api.AuthorizedRouter

  require Logger

  alias Letflow.Api.Response
  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.PrintHeaders
  alias Letflow.Documents.PrintLanguages
  alias Letflow.Modules.Hr.CalendarPrint
  alias Letflow.Modules.Hr.Cards
  alias Letflow.Modules.Hr.ContractForm
  alias Letflow.Modules.Hr.CardPrint
  alias Letflow.Modules.Hr.DismissalDocuments
  alias Letflow.Modules.Hr.Hiring
  alias Letflow.Modules.Hr.HiringProcess
  alias Letflow.Modules.Hr.Leave
  alias Letflow.Modules.Hr.LeaveMovements
  alias Letflow.Modules.RouterKit
  alias Letflow.Modules.Hr.OrderKinds
  alias Letflow.Modules.Hr.OrderPrint
  alias Letflow.Modules.Hr.Orders
  alias Letflow.Modules.Hr.Registers
  alias Letflow.Modules.Hr.SignatureOrders
  alias Letflow.Modules.Hr.Series
  alias Letflow.Modules.Hr.Timesheets
  alias Letflow.Modules.Hr.TimesheetPrint
  alias Letflow.Modules.Hr.DocumentSigner
  alias Letflow.Modules.Hr.Signers
  alias Letflow.Modules.Hr.WorkingCalendar

  @not_found [
    :not_found,
    :unit_not_found,
    :position_not_found,
    :user_not_found,
    :legal_entity_not_found
  ]

  # T-4406 (B3): the employee card. `:HrAccess` is held through a role that carries the grant
  # (T-4555); the tenant administrator without that grant is refused (403) and an unknown id is
  # the same 404 as a foreign one.
  authz_get "/employees", :HrAccess do
    params = Plug.Conn.fetch_query_params(conn).query_params

    case Cards.list(prefix(conn), params) do
      {:ok, page} -> Response.ok(conn, page)
      {:error, :invalid_filter} -> RouterKit.unprocessable(conn, "invalid_filter", %{})
    end
  end

  authz_post "/employees", :HrAccess do
    attrs = if is_map(conn.body_params), do: conn.body_params, else: %{}

    case Ecto.UUID.cast(conn.assigns.auth_context.user_id) do
      {:ok, actor} ->
        result = Cards.create(prefix(conn), attrs, %{actor_id: actor})
        RouterKit.render(conn, result, 201, "hr", @not_found)

      :error ->
        Response.send_problem(conn, Letflow.Api.Error.forbidden("not permitted"))
    end
  end

  # T-5464: which languages of a form come out of ONE file. The labour contract is one Word
  # file with a Kazakh and a Russian column (T-5358), so its print asks no language; a form
  # that prints a file per language keeps the language asked. The server says it, so the
  # screen carries no list of form names.
  authz_get "/employees/print-languages", :HrAccess, scope: :tenant_wide do
    Response.ok(conn, %{
      "forms" => PrintLanguages.capabilities(prefix(conn), CardPrint.forms(), ["ru", "kk"])
    })
  end

  authz_get "/employees/print-empty", :HrAccess, scope: :tenant_wide do
    query = Plug.Conn.fetch_query_params(conn).query_params

    with {:ok, format} <- print_format(query["format"]),
         {:ok, lang} <- print_lang(query["lang"]),
         {:ok, form, data} <- CardPrint.empty_data(query["form"]),
         {:ok, bin, marks} <-
           FormPrint.build_marked(form, data, lang, format,
             tenant: prefix(conn),
             actor_id: conn.assigns.auth_context.user_id
           ) do
      send_form(conn, bin, format, form <> "_empty", marks)
    else
      {:error, reason} -> print_error(conn, reason)
    end
  end

  authz_get "/employees/:id", :HrAccess do
    case Cards.read(prefix(conn), conn.params["id"]) do
      {:ok, card} -> Response.ok(conn, card)
      {:error, :not_found} -> Response.not_found(conn)
    end
  end

  # T-4437 (H3 B6): the print of a card document -- the hiring application and the tax-deduction
  # statement. `form` names the KZ default layout, `format` is `pdf` (the default) or `docx`,
  # `lang` is `ru` (the default) or `kk`. The state of the card is not touched. An id that is not
  # a card of this tenant is the same 404 as an unknown one (INV-5).
  authz_get "/employees/:id/print", :HrAccess, scope: :tenant_wide do
    query = Plug.Conn.fetch_query_params(conn).query_params

    with {:ok, format} <- print_format(query["format"]),
         {:ok, lang} <- print_lang(query["lang"]),
         {:ok, form, data} <- CardPrint.data(query["form"], prefix(conn), id, lang),
         {:ok, bin, marks} <-
           FormPrint.build_marked(form, data, lang, format,
             tenant: prefix(conn),
             actor_id: conn.assigns.auth_context.user_id,
             localize: &localized(CardPrint.data(query["form"], prefix(conn), id, &1, &1), data)
           ) do
      conn
      |> signer_warning(query["form"], id)
      |> send_form(bin, format, form, marks)
    else
      {:error, reason} -> print_error(conn, reason)
    end
  end

  # T-4407 (B4): change a card and read its change history (design 4.2, 4.3). The card is the
  # record's own versioned document: the change is one record version and the history is that
  # record's event history, read by the HR route to the HR role only.
  authz_patch "/employees/:id", :HrAccess, scope: :tenant_wide do
    attrs = if is_map(conn.body_params), do: conn.body_params, else: %{}

    case Ecto.UUID.cast(conn.assigns.auth_context.user_id) do
      {:ok, actor} ->
        result = Cards.update(prefix(conn), conn.params["id"], attrs, %{actor_id: actor})
        RouterKit.render(conn, result, 200, "hr", @not_found)

      :error ->
        Response.send_problem(conn, Letflow.Api.Error.forbidden("not permitted"))
    end
  end

  authz_get "/employees/:id/history", :HrAccess, scope: :tenant_wide do
    case Cards.history(prefix(conn), conn.params["id"]) do
      {:ok, page} -> Response.ok(conn, page)
      {:error, :not_found} -> Response.not_found(conn)
    end
  end

  # T-4434 (H3 B5): the tax-deduction ticks of the card. The body IS the statement: the nine ticks
  # (`tax_deduction_1` .. `tax_deduction_9`) and the date (`tax_deduction_statement_date`). A
  # dismissed card is read-only (422 `card_read_only`); an unknown or foreign id is the same 404
  # as for any other card (INV-5, INV-10).
  authz_put "/employees/:id/deductions", :HrAccess, scope: :tenant_wide do
    attrs = if is_map(conn.body_params), do: conn.body_params, else: %{}

    case Ecto.UUID.cast(conn.assigns.auth_context.user_id) do
      {:ok, actor} ->
        result = Cards.set_deductions(prefix(conn), conn.params["id"], attrs, %{actor_id: actor})
        RouterKit.render(conn, result, 200, "hr", @not_found)

      :error ->
        Response.send_problem(conn, Letflow.Api.Error.forbidden("not permitted"))
    end
  end

  # T-4458 (H5-3): the leave balance register of a card: the stored balance (the sum of the
  # movements) and the movements themselves; T-4593 adds the earned days computed to `as_of` and
  # the recalculated balance.
  authz_get "/employees/:id/leave-balance", :HrAccess, scope: :tenant_wide do
    query = Plug.Conn.fetch_query_params(conn).query_params

    case LeaveMovements.read(prefix(conn), conn.params["id"], query) do
      {:ok, balance} -> Response.ok(conn, balance)
      {:error, :not_found} -> Response.not_found(conn)
      {:error, reason} -> order_error(conn, reason)
    end
  end

  # T-4458 (H5-3): a correction of the balance (R7): a reason and a signed number of days that is
  # neither zero nor more than two decimals. A correction is never changed: a second one is a
  # second movement of the register.
  authz_post "/employees/:id/leave-balance/corrections", :HrAccess, scope: :tenant_wide do
    case LeaveMovements.correct(prefix(conn), conn.params["id"], params(conn), opts(conn)) do
      {:ok, movement} -> Response.created(conn, movement)
      {:error, reason} -> order_error(conn, reason)
    end
  end

  # T-4408 (HR slice H1 B5): the Company signer with a date range (design 4.4). The periods of
  # one company never overlap; adding a signer from a date closes the open period the day
  # before, in one write. A company that is not one of this tenant is the same 404 as an unknown
  # one (INV-5, INV-10).
  authz_get "/signers", :HrAccess, scope: :tenant_wide do
    params = Plug.Conn.fetch_query_params(conn).query_params

    case signer_list(prefix(conn), params, conn.assigns.auth_context.user_id) do
      {:ok, page} -> Response.ok(conn, page)
      {:error, :invalid_filter} -> RouterKit.unprocessable(conn, "invalid_filter", %{})
    end
  end

  authz_post "/signers", :HrAccess, scope: :tenant_wide do
    attrs = if is_map(conn.body_params), do: conn.body_params, else: %{}

    case Ecto.UUID.cast(conn.assigns.auth_context.user_id) do
      {:ok, actor} ->
        result = Signers.create(prefix(conn), attrs, %{actor_id: actor})
        RouterKit.render(conn, result, 201, "hr", @not_found)

      :error ->
        Response.send_problem(conn, Letflow.Api.Error.forbidden("not permitted"))
    end
  end

  # T-5311 (REQ-948): the change of a period of the company of the caller -- the name, the title and
  # the end of the period. The company and the start of a period never change. A period that an
  # order of the company names is not changed: a printed order is a snapshot (422
  # `signer_period_in_use`).
  authz_patch "/signers/:id", :HrAccess, scope: :tenant_wide do
    result = Signers.update(prefix(conn), conn.params["id"], params(conn), opts(conn))
    RouterKit.render(conn, result, 200, "hr", @not_found)
  end

  authz_get "/orders", :HrAccess, scope: :tenant_wide do
    case Orders.list(prefix(conn), conn.query_params) do
      {:ok, %{items: items, truncated: truncated}} ->
        Response.ok(conn, %{"items" => items, "truncated" => truncated})

      {:error, reason} ->
        order_error(conn, reason)
    end
  end

  authz_post "/orders", :HrAccess, scope: :tenant_wide do
    case Orders.create(prefix(conn), params(conn), opts(conn)) do
      {:ok, order} -> Response.created(conn, Leave.order_view(prefix(conn), order))
      {:error, reason} -> order_error(conn, reason)
    end
  end

  # T-4428 (H2 B5): the print of an order. The EMPTY form is declared BEFORE `GET /orders/:id`,
  # so the literal path is not read as an order id (Plug matches the routes in the order they are
  # declared).
  authz_get "/orders/print-empty", :HrAccess, scope: :tenant_wide do
    query = Plug.Conn.fetch_query_params(conn).query_params

    with {:ok, format} <- print_format(query["format"]),
         {:ok, lang} <- print_lang(query["lang"]),
         {:ok, form, data} <- OrderPrint.empty_data(query["kind"], query["type"]),
         {:ok, bin, marks} <-
           FormPrint.build_marked(form, data, lang, format,
             tenant: prefix(conn),
             actor_id: conn.assigns.auth_context.user_id
           ) do
      send_form(conn, bin, format, form <> "_empty", marks)
    else
      {:error, reason} -> print_error(conn, reason)
    end
  end

  # T-4592: the print of the REGISTER of one series -- the filtered list of the orders of the
  # series (the tab of the screen), one line per order. The series is required (the register is
  # one series); the state and the year are the filters of the screen. The KZ default template is
  # `hr_order_register`, the wording is `priv/print_forms/messages.json`. The route is declared
  # BEFORE `GET /orders/:id`, so the literal path is not read as an order id.
  #
  # The list of the server reads at most `Orders.list_cap/0` orders; the register says in its note
  # when it holds only the first of them, so a cut register does not look like a complete one.
  authz_get "/orders/print-register", :HrAccess, scope: :tenant_wide do
    query = Plug.Conn.fetch_query_params(conn).query_params

    with {:ok, format} <- print_format(query["format"]),
         {:ok, lang} <- print_lang(query["lang"]),
         {:ok, series} <- print_series(query["series"]),
         filters = register_filters(series, query),
         {:ok, %{items: orders, truncated: truncated}} <- Orders.list(prefix(conn), filters),
         {:ok, form, data} <-
           OrderPrint.register_data(prefix(conn), orders, filters, lang, truncated),
         {:ok, bin, marks} <-
           FormPrint.build_marked(form, data, lang, format,
             tenant: prefix(conn),
             actor_id: conn.assigns.auth_context.user_id,
             localize:
               &localized(
                 OrderPrint.register_data(prefix(conn), orders, filters, &1, truncated),
                 data
               )
           ) do
      send_form(conn, bin, format, "register_" <> series, marks)
    else
      {:error, reason} -> print_error(conn, reason)
    end
  end

  authz_get "/orders/:id", :HrAccess, scope: :tenant_wide do
    case Orders.get(prefix(conn), id) do
      {:ok, order} ->
        [order] = Orders.with_numbers(prefix(conn), [order])
        view = Leave.order_view(prefix(conn), order)
        Response.ok(conn, DocumentSigner.with_name(prefix(conn), view))

      {:error, :not_found} ->
        Response.not_found(conn)
    end
  end

  authz_patch "/orders/:id", :HrAccess, scope: :tenant_wide do
    case Orders.update(prefix(conn), id, params(conn), opts(conn)) do
      {:ok, order} -> Response.ok(conn, Leave.order_view(prefix(conn), order))
      {:error, reason} -> order_error(conn, reason)
    end
  end

  authz_delete "/orders/:id", :HrAccess, scope: :tenant_wide do
    case Orders.delete(prefix(conn), id, opts(conn)) do
      {:ok, _order} -> Response.no_content(conn)
      {:error, reason} -> order_error(conn, reason)
    end
  end

  # T-4826 (H2; the gap analysis P-02, BP-HR-23): the history of one order -- the facts of its
  # life (created, changed, executed, approved, printed, closed, cancelled, deleted), oldest
  # first. The history is the record's own versioned history, so a deleted draft keeps it.
  # 404 for any id that is not an order of this tenant (INV-5, INV-10).
  authz_get "/orders/:id/history", :HrAccess, scope: :tenant_wide do
    case Orders.history(prefix(conn), conn.params["id"]) do
      {:ok, page} -> Response.ok(conn, page)
      {:error, :not_found} -> Response.not_found(conn)
    end
  end

  # T-4442 (H7-1): `GET /employees/:id/documents` (`:HrAccess`): 200 `{"items", "truncated",
  # "unlinked_kinds"}`, the orders where the card is the employee or a line; 404 for any id that is
  # not a card of this tenant (INV-5, INV-10).
  authz_get "/employees/:id/documents", :HrAccess, scope: :tenant_wide do
    case Orders.for_employee(prefix(conn), id) do
      {:ok, %{items: items, truncated: truncated}} ->
        Response.ok(conn, %{
          "items" => items,
          "truncated" => truncated,
          "unlinked_kinds" => Letflow.Modules.Hr.Settings.unlinked_kinds(prefix(conn))
        })

      {:error, :not_found} ->
        Response.not_found(conn)
    end
  end

  authz_post "/orders/:id/approve", :HrAccess, scope: :tenant_wide do
    case Orders.approve(prefix(conn), id, approve_opts(conn)) do
      {:ok, order} ->
        if order["state"] == "approved", do: hiring_step_done(conn, order)
        Response.ok(conn, order)

      {:error, reason} ->
        order_error(conn, reason)
    end
  end

  authz_post "/orders/:id/cancel", :HrAccess, scope: :tenant_wide do
    case Orders.cancel(prefix(conn), id, params(conn), opts(conn)) do
      {:ok, order} -> Response.created(conn, order)
      {:error, reason} -> order_error(conn, reason)
    end
  end

  # T-4413 (H6-2): the month sheet routes, all `:HrAccess`. The year and month come from the path;
  # `Timesheets` refuses a month outside 1..12 (422 `invalid_month`). 422 codes: `timesheet_month_closed`,
  # `reason_required`, `reason_too_long`, `day_outside_employment`, `hours_invalid`, `field_invalid`,
  # `month_not_ended`, `calendar_missing`, `timesheet_conflict`, `time_code_missing`, `month_not_closed`.
  authz_get "/timesheets/:year/:month", :HrAccess, scope: :tenant_wide do
    with_month(conn, fn y, m -> Timesheets.sheet(prefix(conn), y, m, opts(conn)) end, 200)
  end

  authz_post "/timesheets/:year/:month/corrections", :HrAccess, scope: :tenant_wide do
    with_month(
      conn,
      fn y, m -> Timesheets.correct(prefix(conn), y, m, params(conn), opts(conn)) end,
      201
    )
  end

  authz_delete "/timesheets/:year/:month/corrections/:id", :HrAccess, scope: :tenant_wide do
    with_month(
      conn,
      fn y, m -> Timesheets.uncorrect(prefix(conn), y, m, conn.params["id"], opts(conn)) end,
      204
    )
  end

  authz_post "/timesheets/:year/:month/close", :HrAccess, scope: :tenant_wide do
    with_month(conn, fn y, m -> Timesheets.close(prefix(conn), y, m, opts(conn)) end, 200)
  end

  authz_post "/timesheets/:year/:month/reopen", :HrAccess, scope: :tenant_wide do
    with_month(
      conn,
      fn y, m -> Timesheets.reopen(prefix(conn), y, m, params(conn), opts(conn)) end,
      200
    )
  end

  authz_get "/timesheets/:year/:month/history", :HrAccess, scope: :tenant_wide do
    with_month(conn, fn y, m -> Timesheets.history(prefix(conn), y, m) end, 200)
  end

  # T-4415 (H6-5): the print of the month sheet and its EMPTY form (A-4). `format` is `pdf` (the
  # default) or `docx`, `lang` is `ru` (the default) or `kk`. The sheet is printed as it stands:
  # a closed month prints its frozen sheet. The EMPTY form holds the employees of the month and
  # the empty cells (the sheet is filled by hand). The grid of the sheet is rendered by the
  # platform, so the print reads the KZ default layout and not an own copy of the template.
  authz_get "/timesheets/print-empty", :HrAccess, scope: :tenant_wide do
    query = Plug.Conn.fetch_query_params(conn).query_params

    with {:ok, format} <- print_format(query["format"]),
         {:ok, lang} <- print_lang(query["lang"]),
         {:ok, year} <- print_year(query["year"]),
         {:ok, month} <- print_month(query["month"]),
         {:ok, form, data} <-
           TimesheetPrint.empty_data(prefix(conn), year, month, lang, opts(conn)),
         {:ok, bin} <- FormPrint.build(form, data, lang, format) do
      send_form(conn, bin, format, "hr_timesheet_empty")
    else
      {:error, reason} -> timesheet_print_error(conn, reason)
    end
  end

  authz_get "/timesheets/:year/:month/print", :HrAccess, scope: :tenant_wide do
    query = Plug.Conn.fetch_query_params(conn).query_params

    with {y, ""} <- Integer.parse(String.slice(conn.params["year"] || "", 0, 6)),
         {m, ""} <- Integer.parse(String.slice(conn.params["month"] || "", 0, 4)),
         {:ok, format} <- print_format(query["format"]),
         {:ok, lang} <- print_lang(query["lang"]),
         {:ok, form, data} <- TimesheetPrint.data(prefix(conn), y, m, lang, opts(conn)),
         {:ok, bin} <- FormPrint.build(form, data, lang, format) do
      send_form(conn, bin, format, "hr_timesheet")
    else
      {:error, reason} -> timesheet_print_error(conn, reason)
      _ -> Response.unprocessable(conn, "invalid_month")
    end
  end

  # T-4428 (H2 B5): the print of the FILLED order. The form is built first, so a print that
  # cannot be rendered leaves the order as it was; then the order becomes `printed` (the number
  # is fixed, design 5.1). `format` is `pdf` (the default) or `docx`, `lang` is `ru` (the default)
  # or `kk`. A `.docx` of a tenant with an own active copy of the template is filled from that
  # copy (0089 S3).
  authz_post "/orders/:id/print", :HrAccess, scope: :tenant_wide do
    query = Plug.Conn.fetch_query_params(conn).query_params

    with {:ok, format} <- print_format(query["format"]),
         {:ok, lang} <- print_lang(query["lang"]),
         {:ok, order} <- Orders.get(prefix(conn), id),
         :ok <- Orders.printable(order),
         {:ok, form, printed} <- OrderPrint.data(prefix(conn), order, lang),
         # The caller reads the cards (`:HrAccess`), so the print may carry the personal facts.
         personal = OrderPrint.personal_facts(prefix(conn), order),
         data = Map.merge(printed, personal),
         {:ok, bin, marks} <-
           FormPrint.build_marked(form, data, lang, format,
             tenant: prefix(conn),
             actor_id: conn.assigns.auth_context.user_id,
             localize:
               &Map.merge(localized(OrderPrint.data(prefix(conn), order, &1, &1), data), personal)
           ),
         {:ok, _printed} <- Orders.print(prefix(conn), id, opts(conn)) do
      send_form(conn, bin, format, file_stem(data), marks)
    else
      {:error, reason} -> print_error(conn, reason)
    end
  end

  # T-4428 (H2 B5): the mark after the paper signature: the order becomes `closed`.
  authz_post "/orders/:id/close", :HrAccess, scope: :tenant_wide do
    case Orders.close(prefix(conn), id, opts(conn)) do
      {:ok, order} -> Response.ok(conn, order)
      {:error, reason} -> order_error(conn, reason)
    end
  end

  # T-4430 (H2 W2, BP-HR-24): the numbering of the HR series for the Chief HR Officer: the last used
  # number of every series, the next one and the gap log of the HR series. The administrator's route
  # `GET /number-sequences` is guarded by `:NumberSequencesManage`, which the officer does not hold;
  # this route is guarded by `:HrAccess` and names the three HR series only.
  authz_get "/series", :HrAccess, scope: :tenant_wide do
    data = Series.list(prefix(conn))
    Response.ok(conn, %{"series" => Map.get(data, :series), "gap_log" => Map.get(data, :gap_log)})
  end

  # T-4443 (H7-2): the director's read of the orders waiting for signature (`:HrOrdersSignRead`,
  # granted to a role through the tenant overlay since T-4555; the per-user list
  # `hr_order_signers` is gone). Every refusal, the missing
  # permission at the edge included, is the plain 404 of a record that does not exist (INV-5).
  authz_get "/orders-for-signature", :HrOrdersSignRead, scope: :tenant_wide do
    {:ok, %{items: items, truncated: truncated}} = SignatureOrders.list(prefix(conn))
    Response.ok(conn, %{"items" => items, "truncated" => truncated})
  end

  authz_get "/orders-for-signature/:id", :HrOrdersSignRead, scope: :tenant_wide do
    query = Plug.Conn.fetch_query_params(conn).query_params

    with {:ok, lang} <- print_lang(query["lang"]),
         {:ok, order} <- SignatureOrders.get(prefix(conn), id, lang) do
      Response.ok(conn, order)
    else
      {:error, :not_found} -> Response.not_found(conn)
      {:error, {:invalid, reason}} -> Response.unprocessable(conn, reason)
      {:error, reason} -> order_error(conn, reason)
    end
  end

  # The director's print: the same template as `POST /orders/:id/print`, but the state of the order
  # is NOT changed; the print log line is written once the form has been built.
  authz_post "/orders-for-signature/:id/print", :HrOrdersSignRead, scope: :tenant_wide do
    query = Plug.Conn.fetch_query_params(conn).query_params

    with {:ok, format} <- print_format(query["format"]),
         {:ok, lang} <- print_lang(query["lang"]),
         {:ok, form, data, order} <- SignatureOrders.print(prefix(conn), id, lang),
         {:ok, bin, marks} <-
           FormPrint.build_marked(form, data, lang, format,
             tenant: prefix(conn),
             actor_id: conn.assigns.auth_context.user_id,
             localize: &localized(SignatureOrders.print(prefix(conn), id, &1, &1), data)
           ),
         :ok <-
           SignatureOrders.log_print(
             prefix(conn),
             order,
             conn.assigns.auth_context.user_id,
             conn.assigns[:trace_id]
           ) do
      send_form(conn, bin, format, file_stem(data), marks)
    else
      {:error, :not_found} -> Response.not_found(conn)
      {:error, reason} -> print_error(conn, reason)
    end
  end

  # T-4750: the kinds of the register the caller may create, with the start of each one. The
  # "New order" menu of the register is built from this list, so it cannot drift from the kinds the
  # module knows (the registry owns the start of every kind). A kind the caller may not create is
  # not in the list; a kind with no start in the web yet is in it with its reason, and the web shows
  # it disabled.
  authz_get "/order-kinds", :HrAccess, scope: :tenant_wide do
    kinds = OrderKinds.creatable_kinds(&Letflow.Plugs.Authorize.permits?(conn, &1))
    Response.ok(conn, %{"items" => kinds})
  end

  # T-4436 (H3 B3): the hiring process and the probation mark.
  authz_get "/hirings", :HrAccess, scope: :tenant_wide do
    opts =
      if Plug.Conn.fetch_query_params(conn).query_params["mine"] == "true",
        do: [mine: conn.assigns.auth_context.user_id],
        else: []

    {:ok, %{items: items, truncated: truncated}} = HiringProcess.list(prefix(conn), opts)
    Response.ok(conn, %{"items" => items, "truncated" => truncated})
  end

  authz_post "/hirings", :HrAccess, scope: :tenant_wide do
    case HiringProcess.start(prefix(conn), conn.assigns.auth_context.user_id) do
      {:ok, hiring} -> Response.created(conn, hiring)
      {:error, reason} -> hiring_error(conn, reason)
    end
  end

  authz_get "/hirings/:id", :HrAccess, scope: :tenant_wide do
    case HiringProcess.get(prefix(conn), id) do
      {:ok, hiring} -> Response.ok(conn, hiring)
      {:error, reason} -> hiring_error(conn, reason)
    end
  end

  authz_post "/hirings/:id/steps/:step/complete", :HrAccess, scope: :tenant_wide do
    finish_step(conn, &HiringProcess.complete/5)
  end

  authz_post "/hirings/:id/steps/:step/not-needed", :HrAccess, scope: :tenant_wide do
    finish_step(conn, &HiringProcess.not_needed/5)
  end

  authz_post "/hirings/:id/cancel", :HrAccess, scope: :tenant_wide do
    user = conn.assigns.auth_context.user_id

    case HiringProcess.cancel(prefix(conn), id, conn.body_params, user) do
      {:ok, hiring} -> Response.ok(conn, hiring)
      {:error, reason} -> hiring_error(conn, reason)
    end
  end

  # T-4742 (SR-15, D-283/D-284): archive and restore of a card. There is no delete route: the
  # owner answer В9 of 7 Dec 2026 keeps every card (docs/bp/hr/README.md, A-21).
  authz_post "/employees/:id/archive", :HrAccess, scope: :tenant_wide do
    body = if is_map(conn.body_params), do: conn.body_params, else: %{}

    case Ecto.UUID.cast(conn.assigns.auth_context.user_id) do
      {:ok, actor} ->
        result = Cards.archive(prefix(conn), id, Map.get(body, "reason"), actor)
        RouterKit.render(conn, result, 200, "hr", @not_found)

      :error ->
        Response.send_problem(conn, Letflow.Api.Error.forbidden("not permitted"))
    end
  end

  authz_post "/employees/:id/restore", :HrAccess, scope: :tenant_wide do
    case Ecto.UUID.cast(conn.assigns.auth_context.user_id) do
      {:ok, actor} ->
        result = Cards.restore(prefix(conn), id, actor)
        RouterKit.render(conn, result, 200, "hr", @not_found)

      :error ->
        Response.send_problem(conn, Letflow.Api.Error.forbidden("not permitted"))
    end
  end

  authz_post "/employees/:id/probation-passed", :HrAccess, scope: :tenant_wide do
    case Cards.mark_probation_passed(prefix(conn), id, conn.assigns.auth_context.user_id) do
      {:ok, card} -> Response.ok(conn, card)
      {:error, reason} -> hiring_error(conn, reason)
    end
  end

  # T-4451 (H4-1): the application and the notice of a dismissal.
  authz_post "/dismissal-documents", :HrAccess, scope: :tenant_wide do
    case DismissalDocuments.create(prefix(conn), params(conn), conn.assigns.auth_context.user_id) do
      {:ok, document} -> Response.created(conn, document)
      {:error, reason} -> order_error(conn, reason)
    end
  end

  # T-4457 (H5-2): the leave application.
  authz_post "/leave-applications", :HrAccess, scope: :tenant_wide do
    case Leave.create(prefix(conn), params(conn), opts(conn)) do
      {:ok, application} -> Response.created(conn, application)
      {:error, reason} -> order_error(conn, reason)
    end
  end

  authz_get "/dismissal-documents/:id", :HrAccess, scope: :tenant_wide do
    case DismissalDocuments.get(prefix(conn), id) do
      {:ok, document} -> Response.ok(conn, DocumentSigner.with_name(prefix(conn), document))
      {:error, :not_found} -> Response.not_found(conn)
    end
  end

  authz_get "/leave-applications/:id", :HrAccess, scope: :tenant_wide do
    case Leave.get(prefix(conn), id) do
      {:ok, application} -> Response.ok(conn, application)
      {:error, :not_found} -> Response.not_found(conn)
    end
  end

  # REQ-941 part 2 (SR-21): the contract form of the card. The read writes nothing; the save writes the
  # contract, its register row, the assignment row, the card and one audit line in one transaction.
  authz_get "/employees/:id/contracts", :HrAccess, scope: :tenant_wide do
    case ContractForm.get(prefix(conn), conn.params["id"]) do
      {:ok, view} -> Response.ok(conn, view)
      {:error, :not_found} -> Response.not_found(conn)
    end
  end

  authz_post "/employees/:id/contracts", :HrAccess, scope: :tenant_wide do
    case ContractForm.save(
           prefix(conn),
           conn.params["id"],
           conn.body_params,
           conn.assigns.auth_context.user_id
         ) do
      {:ok, summary, :created} ->
        Response.created(conn, summary)

      {:ok, summary, :updated} ->
        Response.ok(conn, summary)

      {:error, {:field_invalid, key}} ->
        RouterKit.unprocessable(conn, "field_invalid", %{"field" => key})

      {:error, {:field_not_allowed, key}} ->
        RouterKit.unprocessable(conn, "field_not_allowed", %{"field" => key})

      {:error, reason} ->
        order_error(conn, reason)
    end
  end

  authz_post "/contracts/:id/approve", :HrAccess, scope: :tenant_wide do
    case Hiring.approve_contract(prefix(conn), id, conn.assigns.auth_context.user_id) do
      {:ok, contract} -> Response.ok(conn, contract)
      {:error, reason} -> order_error(conn, reason)
    end
  end

  authz_post "/dismissal-documents/:id/approve", :HrAccess, scope: :tenant_wide do
    case DismissalDocuments.approve(prefix(conn), id, conn.assigns.auth_context.user_id) do
      {:ok, document} -> Response.ok(conn, document)
      {:error, reason} -> order_error(conn, reason)
    end
  end

  authz_patch "/leave-applications/:id", :HrAccess, scope: :tenant_wide do
    case Leave.update(prefix(conn), id, params(conn), opts(conn)) do
      {:ok, application} -> Response.ok(conn, application)
      {:error, reason} -> order_error(conn, reason)
    end
  end

  authz_delete "/dismissal-documents/:id", :HrAccess, scope: :tenant_wide do
    case DismissalDocuments.delete(prefix(conn), id, conn.assigns.auth_context.user_id) do
      {:ok, _document} -> Response.no_content(conn)
      {:error, reason} -> order_error(conn, reason)
    end
  end

  authz_delete "/leave-applications/:id", :HrAccess, scope: :tenant_wide do
    case Leave.delete(prefix(conn), id, opts(conn)) do
      :ok -> Response.no_content(conn)
      {:error, reason} -> order_error(conn, reason)
    end
  end

  authz_post "/dismissal-documents/:id/cancel", :HrAccess, scope: :tenant_wide do
    case DismissalDocuments.cancel(prefix(conn), id, conn.assigns.auth_context.user_id) do
      {:ok, document} -> Response.ok(conn, document)
      {:error, reason} -> order_error(conn, reason)
    end
  end

  authz_post "/leave-applications/:id/approve", :HrAccess, scope: :tenant_wide do
    case Leave.approve(prefix(conn), id, opts(conn)) do
      {:ok, application} -> Response.ok(conn, application)
      {:error, reason} -> order_error(conn, reason)
    end
  end

  # T-4441 (H3 B10): the two registers of the hiring (the contract register and the assignment
  # register). Both are read-only reports; the filter is a period (`from`, `to`).
  authz_get "/registers/contracts", :HrAccess, scope: :tenant_wide do
    case Registers.contracts(prefix(conn), conn.query_params) do
      {:ok, %{items: items, truncated: truncated}} ->
        Response.ok(conn, %{"items" => items, "truncated" => truncated})

      {:error, reason} ->
        register_error(conn, reason)
    end
  end

  authz_get "/registers/assignments", :HrAccess, scope: :tenant_wide do
    case Registers.assignments(prefix(conn), conn.query_params) do
      {:ok, %{items: items, truncated: truncated}} ->
        Response.ok(conn, %{"items" => items, "truncated" => truncated})

      {:error, reason} ->
        register_error(conn, reason)
    end
  end

  # T-4776 (HR slice 9, H9-1): the working calendar of a year -- the company's own rows over the
  # country default of the country pack (design `docs/bp/hr/h9-working-calendar.md` sections 3.5,
  # 4 and 5). All `:HrAccess`, the permission of the Chief HR Officer; no route takes a tenant
  # identifier (INV-10) and the tenant is the prefix of the token (INV-1).
  #
  # The year is the filter of the list, not a record: `GET /working-calendar?year=` answers the
  # effective days of the year and the state of the year (the country's rows while the company
  # has not opened it, the company's own rows after the take-over).
  #
  # The print routes of H9-2 (`/working-calendar/print` and `/working-calendar/print-empty`) must
  # be declared BEFORE `GET /working-calendar/:id`, or the literal path is read as a day id.
  authz_get "/working-calendar", :HrAccess, scope: :tenant_wide do
    query = Plug.Conn.fetch_query_params(conn).query_params

    case WorkingCalendar.list(prefix(conn), query) do
      {:ok, page} -> Response.ok(conn, page)
      {:error, reason} -> calendar_error(conn, reason)
    end
  end

  # T-4832 (HR slice 9, build task H9-2): the print of the working calendar of a year and its
  # EMPTY form (A-4). `year` names the year, `format` is `pdf` (the default) or `docx`, `lang` is
  # `ru` (the default) or `kk`. The routes are declared BEFORE `GET /working-calendar/:id`, or the
  # literal path is read as a day id. The FILLED print is refused for a year with no days
  # (`calendar_year_empty`); the EMPTY print is never refused for it. The FILLED print writes the
  # print log line (the control of the slice, `docs/bp/hr/controls.md` section 5); the EMPTY print
  # carries the year, the company and the head, but no day of the calendar (no date, no letter, no
  # name), and writes no print log line.
  authz_get "/working-calendar/print", :HrAccess, scope: :tenant_wide do
    query = Plug.Conn.fetch_query_params(conn).query_params

    with {:ok, format} <- print_format(query["format"]),
         {:ok, lang} <- print_lang(query["lang"]),
         {:ok, form, data} <- CalendarPrint.data(prefix(conn), query["year"], lang),
         {:ok, bin, marks} <-
           FormPrint.build_marked(form, data, lang, format,
             tenant: prefix(conn),
             actor_id: conn.assigns.auth_context.user_id,
             localize: &localized(CalendarPrint.data(prefix(conn), query["year"], &1), data)
           ),
         :ok <-
           CalendarPrint.log_print(
             prefix(conn),
             data["year"],
             Atom.to_string(format),
             conn.assigns.auth_context.user_id,
             conn.assigns[:trace_id]
           ) do
      send_form(conn, bin, format, "hr_working_calendar", marks)
    else
      {:error, reason} -> calendar_print_error(conn, reason)
    end
  end

  authz_get "/working-calendar/print-empty", :HrAccess, scope: :tenant_wide do
    query = Plug.Conn.fetch_query_params(conn).query_params

    with {:ok, format} <- print_format(query["format"]),
         {:ok, lang} <- print_lang(query["lang"]),
         {:ok, form, data} <- CalendarPrint.empty_data(prefix(conn), query["year"], lang),
         {:ok, bin, marks} <-
           FormPrint.build_marked(form, data, lang, format,
             tenant: prefix(conn),
             actor_id: conn.assigns.auth_context.user_id,
             localize: &localized(CalendarPrint.empty_data(prefix(conn), query["year"], &1), data)
           ) do
      send_form(conn, bin, format, "hr_working_calendar_empty", marks)
    else
      {:error, reason} -> calendar_print_error(conn, reason)
    end
  end

  authz_get "/working-calendar/:id", :HrAccess, scope: :tenant_wide do
    case WorkingCalendar.read(prefix(conn), conn.params["id"]) do
      {:ok, day} -> Response.ok(conn, day)
      {:error, :not_found} -> Response.not_found(conn)
    end
  end

  # T-5312 (REQ-956, build row H9-5): the change log of a day of the calendar (design
  # `docs/bp/hr/h9-working-calendar.md` sections 3.3 and 4 D7). The lines are the tenant's own
  # audit chain, read newest first; the day is read FIRST, so an id that is not a day of this
  # tenant and a day that was DELETED answer the same plain 404 (INV-5). The read writes nothing.
  authz_get "/working-calendar/:id/history", :HrAccess, scope: :tenant_wide do
    case WorkingCalendar.history(prefix(conn), conn.params["id"]) do
      {:ok, page} -> Response.ok(conn, page)
      {:error, :not_found} -> Response.not_found(conn)
    end
  end

  # The take-over of the country default: the country's rows of the year become the company's own
  # days and the year becomes the company's own. The second take-over of the same year is refused
  # (`calendar_year_taken`).
  authz_post "/working-calendar/:year/take-over", :HrAccess, scope: :tenant_wide do
    case WorkingCalendar.take_over(prefix(conn), conn.params["year"], opts(conn)) do
      {:ok, year} -> Response.ok(conn, year)
      {:error, reason} -> calendar_error(conn, reason)
    end
  end

  # The create of a day: one row, or the two linked rows of a swap (the day that becomes a day off
  # and the weekend day that is worked instead).
  authz_post "/working-calendar", :HrAccess, scope: :tenant_wide do
    case WorkingCalendar.create(prefix(conn), params(conn), opts(conn)) do
      {:ok, day} -> Response.created(conn, day)
      {:error, reason} -> calendar_error(conn, reason)
    end
  end

  # The correction of a day. A cancelled row is not edited (`calendar_day_cancelled`).
  authz_patch "/working-calendar/:id", :HrAccess, scope: :tenant_wide do
    case WorkingCalendar.update(prefix(conn), conn.params["id"], params(conn), opts(conn)) do
      {:ok, day} -> Response.ok(conn, day)
      {:error, reason} -> calendar_error(conn, reason)
    end
  end

  # The cancel of a day: the row stays with the state `cancelled`.
  authz_post "/working-calendar/:id/cancel", :HrAccess, scope: :tenant_wide do
    case WorkingCalendar.cancel(prefix(conn), conn.params["id"], opts(conn)) do
      {:ok, day} -> Response.ok(conn, day)
      {:error, reason} -> calendar_error(conn, reason)
    end
  end

  # The delete of a row of the company's own calendar: refused for a year with a closed timesheet
  # month (`calendar_day_in_use`).
  authz_delete "/working-calendar/:id", :HrAccess, scope: :tenant_wide do
    case WorkingCalendar.delete(prefix(conn), conn.params["id"], opts(conn)) do
      {:ok, :deleted} -> Response.no_content(conn)
      {:error, reason} -> calendar_error(conn, reason)
    end
  end

  authz_unmatched(:ordinary)

  # T-5451 (INV-8): PostgreSQL stores no NUL byte, so a body that carries one anywhere (a card's or
  # an order's text) is refused with 422 `field_invalid` instead of failing the write with a 500.
  # `dispatch` runs after the authorization plug: a caller without the permission still gets 403.
  def dispatch(conn, opts) do
    case Letflow.Api.Validation.nul_field(conn.body_params) do
      nil -> super(conn, opts)
      field -> RouterKit.unprocessable(conn, "field_invalid", %{"field" => field})
    end
  end

  defp finish_step(conn, fun) do
    %{"id" => id, "step" => step} = conn.params

    case fun.(prefix(conn), id, step, params(conn), conn.assigns.auth_context.user_id) do
      {:ok, hiring} -> Response.ok(conn, hiring)
      {:error, reason} -> hiring_error(conn, reason)
    end
  end

  defp hiring_error(conn, :not_found), do: Response.not_found(conn)

  defp hiring_error(conn, :definition_not_active),
    do: Response.send_problem(conn, Letflow.Api.Error.conflict("definition_not_active"))

  defp hiring_error(conn, {:hiring_order_approved, order_id}),
    do: RouterKit.unprocessable(conn, "hiring_order_approved", %{"order_id" => order_id})

  defp hiring_error(conn, :cancel_contention),
    do: Response.send_problem(conn, Letflow.Api.Error.conflict("cancel_contention"))

  defp hiring_error(conn, {:field_invalid, _key}),
    do: Response.unprocessable(conn, "field_invalid")

  defp hiring_error(conn, reason)
       when reason in ~w(step_not_current step_evidence_missing step_required already_hiring not_working no_probation already_passed hiring_not_open)a,
       do: Response.unprocessable(conn, Atom.to_string(reason))

  defp hiring_error(conn, _server_fault), do: Response.internal_error(conn)

  defp with_month(conn, fun, ok_status) do
    with {y, ""} <- Integer.parse(String.slice(conn.params["year"] || "", 0, 6)),
         {m, ""} <- Integer.parse(String.slice(conn.params["month"] || "", 0, 4)) do
      case fun.(y, m) do
        {:ok, body} ->
          if ok_status == 201, do: Response.created(conn, body), else: Response.ok(conn, body)

        :ok ->
          Response.no_content(conn)

        {:error, reason} ->
          timesheet_error(conn, reason)
      end
    else
      _ -> Response.unprocessable(conn, "invalid_month")
    end
  end

  defp timesheet_error(conn, :not_found), do: Response.not_found(conn)

  defp timesheet_error(conn, {:field_invalid, _k}),
    do: Response.unprocessable(conn, "field_invalid")

  defp timesheet_error(conn, {code, detail})
       when code in [:timesheet_conflict, :time_code_missing],
       do: RouterKit.unprocessable(conn, Atom.to_string(code), %{"detail" => detail})

  defp timesheet_error(conn, code)
       when code in ~w(invalid_month timesheet_month_closed reason_required reason_too_long day_outside_employment hours_invalid month_not_ended calendar_missing month_not_closed)a,
       do: Response.unprocessable(conn, Atom.to_string(code))

  defp timesheet_error(conn, _server_fault), do: Response.internal_error(conn)

  # The approval of a hiring order completes step 3 of the hiring of its card (design section 3).
  defp hiring_step_done(conn, %{"kind" => "hiring", "employees" => [card_id]}),
    do: HiringProcess.order_approved(prefix(conn), card_id, conn.assigns.auth_context.user_id)

  defp hiring_step_done(_conn, _order), do: :ok

  defp params(conn), do: if(is_map(conn.body_params), do: conn.body_params, else: %{})

  defp opts(conn), do: %{actor_id: conn.assigns.auth_context.user_id}

  # B7: the body may carry `decision` (mode by process roles); the credential kind reaches the stage.
  defp approve_opts(conn) do
    decision =
      case conn.body_params do
        %{"decision" => d} -> d
        _ -> "approve"
      end

    Map.merge(opts(conn), %{
      decision: decision,
      credential: Map.get(conn.assigns.auth_context, :credential)
    })
  end

  defp order_error(conn, :not_found), do: Response.not_found(conn)

  defp order_error(conn, :invalid_decision), do: Response.unprocessable(conn, "invalid_decision")

  defp order_error(conn, :order_not_executed),
    do: Response.unprocessable(conn, "order_not_executed")

  defp order_error(conn, :approval_not_pending),
    do: Response.unprocessable(conn, "approval_not_pending")

  defp order_error(conn, reason)
       when reason in [
              :approval_route_interactive_only,
              :approval_route_not_approver,
              :approval_route_starter,
              :approval_already_decided,
              :approval_route_changed
            ],
       do: Response.unprocessable(conn, Atom.to_string(reason))

  defp order_error(conn, :unknown_order_kind),
    do: Response.unprocessable(conn, "unknown_order_kind")

  defp order_error(conn, :employees_invalid),
    do: Response.unprocessable(conn, "employees_invalid")

  defp order_error(conn, :order_not_draft), do: Response.unprocessable(conn, "order_not_draft")

  defp order_error(conn, :order_date_outside_period),
    do: Response.unprocessable(conn, "order_date_outside_period")

  defp order_error(conn, :order_not_cancellable),
    do: Response.unprocessable(conn, "order_not_cancellable")

  defp order_error(conn, :contract_not_approved),
    do: Response.unprocessable(conn, "contract_not_approved")

  defp order_error(conn, :contract_already_approved),
    do: Response.unprocessable(conn, "contract_already_approved")

  defp order_error(conn, :contract_already_posted),
    do: Response.unprocessable(conn, "contract_already_posted")

  defp order_error(conn, :card_read_only), do: Response.unprocessable(conn, "card_read_only")

  defp order_error(conn, :already_working),
    do: Response.unprocessable(conn, "already_working")

  defp order_error(conn, :order_not_approved),
    do: Response.unprocessable(conn, "order_not_approved")

  defp order_error(conn, :order_not_printed),
    do: Response.unprocessable(conn, "order_not_printed")

  # T-4775 (HR slice H8, build task H8-1; design `docs/bp/hr/h8-order-transfer.md` 3.3): the
  # refusals of the data checks of a transfer order. A unit or a position that is not there (or
  # that belongs to another tenant) is the plain 404 of a record that does not exist (INV-5,
  # INV-10); a retired one, a position of another unit and a transfer that changes nothing are
  # 422.
  defp order_error(conn, :unit_not_found), do: Response.not_found(conn)

  defp order_error(conn, :position_not_found), do: Response.not_found(conn)

  defp order_error(conn, reason)
       when reason in ~w(unit_inactive position_inactive position_not_in_unit transfer_no_change)a,
       do: Response.unprocessable(conn, Atom.to_string(reason))

  defp order_error(conn, :print_not_available),
    do: Response.unprocessable(conn, "print_not_available")

  defp order_error(conn, code)
       when code in ~w(dates_required date_is_working_day hours_invalid consent_required period_invalid destination_required timesheet_month_closed)a,
       do: Response.unprocessable(conn, Atom.to_string(code))

  defp order_error(conn, :kind_not_postable),
    do: Response.unprocessable(conn, "kind_not_postable")

  # T-4451 (H4-1): the refusals of a dismissal (rules R1 to R5) and of its basis documents.
  defp order_error(conn, reason)
       when reason in ~w(not_working no_probation already_passed probation_over date_before_assignment dismissal_open basis_missing document_not_draft document_not_approved)a,
       do: Response.unprocessable(conn, Atom.to_string(reason))

  # T-4457 (H5-2): the refusals of a leave application and of its order.
  defp order_error(conn, reason)
       when reason in ~w(employee_not_working leave_dates_invalid leave_before_start leave_days_zero leave_overlap application_not_done application_not_draft)a,
       do: Response.unprocessable(conn, Atom.to_string(reason))

  # T-4458 (H5-3): the refusals of a balance correction (R7).
  defp order_error(conn, reason)
       when reason in ~w(reason_required reason_too_long days_invalid)a,
       do: Response.unprocessable(conn, Atom.to_string(reason))

  defp order_error(conn, {:calendar_missing, year}),
    do: RouterKit.unprocessable(conn, "calendar_missing", %{"year" => year})

  defp order_error(conn, {:field_invalid, _key}),
    do: Response.unprocessable(conn, "field_invalid")

  defp order_error(conn, {:field_not_allowed, _key}),
    do: Response.unprocessable(conn, "field_not_allowed")

  defp order_error(conn, _server_fault), do: Response.internal_error(conn)

  # T-4441 (H3 B10): the registers answer a bad filter with the plain 422 of the module.
  defp register_error(conn, {:field_invalid, _key}),
    do: Response.unprocessable(conn, "field_invalid")

  # -- the working calendar (T-4776, H9-1) ------------------------------------------------------

  # The reason codes of the calendar's writes (design section 5.4). A refusal writes nothing.
  defp calendar_error(conn, :not_found), do: Response.not_found(conn)

  defp calendar_error(conn, {:field_invalid, key}),
    do: RouterKit.unprocessable(conn, "field_invalid", %{"field" => key})

  defp calendar_error(conn, {:field_not_allowed, key}),
    do: RouterKit.unprocessable(conn, "field_not_allowed", %{"field" => key})

  defp calendar_error(conn, reason) when is_atom(reason),
    do: RouterKit.unprocessable(conn, Atom.to_string(reason), %{})

  defp calendar_error(conn, _other), do: Response.internal_error(conn)

  # -- the print of an order (T-4428, H2 B5) -----------------------------------------------------

  defp print_format(nil), do: {:ok, :pdf}
  defp print_format("pdf"), do: {:ok, :pdf}
  defp print_format("docx"), do: {:ok, :docx}
  defp print_format(_), do: {:error, {:invalid, "invalid_format"}}

  # The data of one print read again in another language, for the `name.kk` and `name.ru` marks
  # of a company's own template (0089, owner direction of 27 Dec 2026). The same source, the same
  # tenant and caller; if it cannot be read again, the data of the print serves.
  # T-5366: with `card_id` (the employee card of a document) the list is the signers a document
  # of that employee's company dated `date` may name, with the default of them. `author` is the
  # creator an existing document holds, empty when it holds none; a new document sends no `author`
  # and is the caller's.
  defp signer_list(prefix, %{"card_id" => card_id} = params, caller) when is_binary(card_id) do
    company = DocumentSigner.company_of(prefix, [card_id])

    author = Map.get(params, "author", caller)
    choices = DocumentSigner.choices(prefix, company["record_id"], params["date"], author)

    {:ok, Map.put(choices, "company_id", company["record_id"])}
  end

  defp signer_list(prefix, params, _caller), do: Signers.list(prefix, params)

  defp localized({:ok, _form, data}, _printed), do: data
  defp localized({:ok, _form, data, _order}, _printed), do: data
  defp localized(_, printed), do: printed

  defp print_lang(nil), do: {:ok, "ru"}
  defp print_lang(lang) when lang in ["ru", "kk"], do: {:ok, lang}
  defp print_lang(_), do: {:error, {:invalid, "invalid_lang"}}

  # The series of the printed register: one of the series of the module. The register is one
  # series, so the series is required; a bad one is refused like a bad filter of the list. The
  # list of the series is the module's own (`OrderKinds.series/0`), so a series added there is
  # printable without a change here.
  defp print_series(series) when is_binary(series) do
    if series in OrderKinds.series(),
      do: {:ok, series},
      else: {:error, {:field_invalid, "series"}}
  end

  defp print_series(_series), do: {:error, {:field_invalid, "series"}}

  # The filters of the printed register: the series of the tab, and the state and the year of the
  # screen when they are named.
  defp register_filters(series, query) do
    %{"series" => series}
    |> put_filter("state", query["state"])
    |> put_filter("year", query["year"])
  end

  defp put_filter(filters, _key, value) when value in [nil, ""], do: filters
  defp put_filter(filters, key, value), do: Map.put(filters, key, value)

  # The month of the EMPTY print: the query carries the year and the month (the day columns of
  # the grid follow the month).
  defp print_year(value) when is_binary(value) do
    case Integer.parse(String.slice(value, 0, 6)) do
      {year, ""} when year in 2000..2100 -> {:ok, year}
      _ -> {:error, :invalid_month}
    end
  end

  defp print_year(_value), do: {:error, :invalid_month}

  defp print_month(value) when is_binary(value) do
    case Integer.parse(String.slice(value, 0, 4)) do
      {month, ""} when month in 1..12 -> {:ok, month}
      _ -> {:error, :invalid_month}
    end
  end

  defp print_month(_value), do: {:error, :invalid_month}

  defp print_type(:pdf), do: {"application/pdf", "pdf"}

  defp print_type(:docx),
    do: {"application/vnd.openxmlformats-officedocument.wordprocessingml.document", "docx"}

  # The file name of the printed form: the number of the order (the plain part, before the letters
  # of the series and the "№" sign) and the extension.
  defp file_stem(%{"number" => number}) when is_binary(number) do
    case Regex.run(~r/[0-9A-Za-z]+/, number) do
      [part] -> part
      _ -> "order"
    end
  end

  defp file_stem(_data), do: "order"

  # `marks` (REQ-943) are the two answer headers of a tenant print; the two timesheet routes print
  # the platform layout only and pass none.
  # T-5366: the warning of the signer of a contract or a notice travels with the printed file.
  defp signer_warning(conn, form, id) do
    case CardPrint.signer_warnings(form, prefix(conn), id) do
      [] -> conn
      list -> Plug.Conn.put_resp_header(conn, "x-letflow-hr-signer-warning", Enum.join(list, ";"))
    end
  end

  defp send_form(conn, bin, format, name, marks \\ nil) do
    {type, ext} = print_type(format)
    safe = name |> to_string() |> String.replace(~r/[^A-Za-z0-9._-]/, "_")
    conn = if is_map(marks), do: PrintHeaders.put(conn, marks), else: conn

    conn
    |> Plug.Conn.put_resp_content_type(type, nil)
    |> Plug.Conn.put_resp_header("content-disposition", ~s(attachment; filename="#{safe}.#{ext}"))
    |> Plug.Conn.put_resp_header("cache-control", "no-store")
    |> Plug.Conn.send_resp(200, bin)
  end

  defp print_error(conn, {:invalid, reason}), do: Response.unprocessable(conn, reason)

  defp print_error(conn, :invalid_form), do: Response.unprocessable(conn, "invalid_form")

  defp print_error(conn, {:field_invalid, _key}),
    do: Response.unprocessable(conn, "field_invalid")

  # A series the module does not know: the register of it cannot be built. The list of the screen
  # refuses it first, so this clause is the backstop of the print (INV-8: a typed answer, never a
  # crash).
  defp print_error(conn, :unknown_series), do: Response.unprocessable(conn, "field_invalid")

  defp print_error(conn, :unsupported_glyph),
    do: Response.unprocessable(conn, "print_unsupported_character")

  defp print_error(conn, :pdf_own_template),
    do: Response.unprocessable(conn, "pdf_own_template")

  # T-5472: the converter gave no PDF; the reader is offered the Word file.
  defp print_error(conn, reason)
       when reason in [:pdf_busy, :pdf_unavailable, :pdf_not_possible],
       do: Response.unprocessable(conn, Atom.to_string(reason))

  defp print_error(conn, {:render_failed, rules}) do
    Logger.error("hr order print render failed: " <> Enum.map_join(rules, ",", &inspect/1))
    Response.internal_error(conn)
  end

  # The refusals of the order itself (`:not_found`, `:order_not_approved`, `:unknown_order_kind`)
  # and anything else is a fault of the server.
  defp print_error(conn, reason), do: order_error(conn, reason)

  # The refusals of the print of the month sheet (T-4415): the month, the format, the language and
  # the render of the grid.
  defp timesheet_print_error(conn, :invalid_month),
    do: Response.unprocessable(conn, "invalid_month")

  defp timesheet_print_error(conn, :unsupported_glyph),
    do: Response.unprocessable(conn, "print_unsupported_character")

  defp timesheet_print_error(conn, {:render_failed, rules}) do
    Logger.error("hr timesheet print render failed: " <> Enum.map_join(rules, ",", &inspect/1))
    Response.internal_error(conn)
  end

  defp timesheet_print_error(conn, reason), do: print_error(conn, reason)

  # The refusals of the print of the working calendar (T-4832): the year with no days (the
  # FILLED print only), the format, the language and the year itself. The shape is the shape of
  # the calendar's own refusals (`RouterKit.unprocessable/3`): the code is the `reason` of the
  # body, so the reader of the calendar reads one refusal shape.
  defp calendar_print_error(conn, :calendar_year_empty),
    do: RouterKit.unprocessable(conn, "calendar_year_empty", %{})

  defp calendar_print_error(conn, {:invalid, reason}),
    do: RouterKit.unprocessable(conn, reason, %{})

  defp calendar_print_error(conn, {:field_invalid, key}),
    do: RouterKit.unprocessable(conn, "field_invalid", %{"field" => key})

  # The refusal of the PDF while the company's own copy of the template is usable for the language
  # of the print (0089 D6 as amended on 27 Dec 2026, T-5368): the PDF would carry the platform text
  # and the Word file the company's own, so a person could sign the wrong document. The shape is
  # the shape of the calendar's own refusals: the code is the `reason` of the body, like
  # `calendar_year_empty` above and like the same code in the stock and assets modules.
  defp calendar_print_error(conn, :pdf_own_template),
    do: RouterKit.unprocessable(conn, "pdf_own_template", %{})

  defp calendar_print_error(conn, reason)
       when reason in [:pdf_busy, :pdf_unavailable, :pdf_not_possible],
       do: RouterKit.unprocessable(conn, Atom.to_string(reason), %{})

  defp calendar_print_error(conn, reason), do: print_error(conn, reason)

  defp prefix(conn), do: Keyword.fetch!(conn.assigns.scoped_opts, :prefix)
end
