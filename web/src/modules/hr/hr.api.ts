/**
 * hr.api — calls of the Company signer routes (HR slice H1, build row W3; BP-HR-04), of the order routes of
 *  slice H2 (build row W1; design `docs/bp/hr/h2-order-engine.md` 6; BP-HR-21 to BP-HR-23), of the hiring
 *  routes of slice H3 (build row B8; design `docs/bp/hr/h3-hiring.md` 7; BP-HR-31) and of the contract, the
 *  ticks and the probation of the hiring (build row B9; BP-HR-32, BP-HR-33). The Chief HR Officer list has no
 *  call any more (T-4555, owner D-276 point 1: the HR access is a role permission now, not a list of people).
 *  The orders: the register (a read with filters), one order, the history of one order (the facts of its
 *  life), the draft writes (create, edit, delete), the
 *  approval and the cancelling draft, and the print of an order (filled, or the empty form of a kind). The
 *  hirings: the list, one hiring, the start of a hiring, the completion of a step and the "not needed" of a
 *  step with its reason. The contract of a hiring (the body is the contract), the tax-deduction ticks of a
 *  card and the "probation passed" mark of a card.
 *  No call sends a tenant identifier: the server reads the tenant from the session, so the data of one
 *  company can never reach another (INV-10). */
import { client } from '@/api/client'
import type { StatusTone } from '@/components/ui/StatusPill'
import type { HrCard } from './hrEmployees.api'
import type { LeaveCount, LeaveWarning } from './hrLeave.api'
import type { PrintFormat, PrintLang } from './hrPrint'

const BASE = '/api/v1/modules/hr'

/** The id of a record in the path of a route (the id is a free string of the caller). */
const seg = (id: string) => encodeURIComponent(id)

/** The tone of the pill of an order state (HR slice H2, design 5.1): the word carries the meaning, the
 *  colour only supports it. The screens of the orders and the Documents tab of the employee card share it,
 *  so the state of an order looks the same wherever it is shown. */
export const HR_ORDER_TONES: Record<string, StatusTone> = {
  draft: 'neutral',
  executed: 'info',
  approved: 'success',
  printed: 'current',
  closed: 'neutral',
  cancelled: 'danger',
}

/** One signer period of one company (BP-HR-04). An empty `valid_to` means the period is open. */
export interface HrSignerPeriod {
  record_id: string
  legal_entity_id: string
  name: string
  title: string
  valid_from: string
  valid_to: string | null
  /** The employee card of the person (T-5366); a period added before has none. */
  employee_id?: string
  /** The position in Kazakh; `title` is the Russian one. */
  title_kk?: string
  basis?: HrSignerBasis
  basis_number?: string
  basis_date?: string
  preamble_kk?: string
  preamble_ru?: string
  /** False for a signer who is not the main one; a period without the value is a main one. */
  main?: boolean
}

export type HrSignerBasis = 'charter' | 'power_of_attorney'

/** The optional fields of a signer period, on the add and on the change. */
export interface HrSignerExtras {
  employee_id?: string
  title_kk?: string
  basis?: HrSignerBasis | ''
  basis_number?: string
  basis_date?: string
  preamble_kk?: string
  preamble_ru?: string
  main?: boolean
}

/** The values an approval stores on a document; `none` when the company had no signer. */
export interface HrSignerSnapshot {
  none?: boolean
  signer_id?: string
  name?: string
  title?: string
  title_kk?: string
  basis?: HrSignerBasis
  basis_number?: string
  basis_date?: string
  valid_to?: string
  valid_from?: string
  preamble_kk?: string
  preamble_ru?: string
}

/** The signers a document of one employee's company dated one day may name, and the default. */
export interface HrSignerChoices {
  company_id: string | null
  default_id: string | null
  items: Array<HrSignerPeriod & { expired: boolean }>
  /** The other periods of the company: a signer already chosen may be one of them. */
  others?: HrSignerChoices['items']
  /** The main signer of the date: who a document without a stored signer prints. */
  main_id?: string | null
}

/** T-5464: the languages of every card document that come out of ONE file. A form with an
 *  empty list prints a file per language, so its print asks the language. */
export interface HrPrintLanguages {
  forms: Record<string, string[]>
}

export interface HrSignerList {
  items: HrSignerPeriod[]
}

/** The body of a new signer: the company, the name, the title and the date the period starts. */
export interface HrSignerBody extends HrSignerExtras {
  valid_to?: string
  legal_entity_id: string
  name: string
  title: string
  valid_from: string
}

/** The body of a change of a period (REQ-948): the name, the title and the end of the period. An
 *  empty `valid_to` opens the period again. The company and the start of the period never change,
 *  so the server refuses them (422 `field_not_allowed`). */
export interface HrSignerChangeBody extends HrSignerExtras {
  name: string
  title: string
  valid_to: string
}

/** One order of the register. `number` is there only after the approval (the server adds it). */
export interface HrOrder {
  record_id: string
  signer_id?: string
  drafted_by?: string
  signer_snapshot?: HrSignerSnapshot
  /** The name of the stored signer, on a read: the screen shows it without the signer list. */
  signer_name?: string
  kind: string
  series: string
  state: string
  order_date: string
  basis?: string
  title?: string
  place?: string
  legal_basis?: string
  body?: Record<string, unknown>
  employees?: string[]
  number?: string
  cancels_order_id?: string
  cancelled_by_order_id?: string
  /** A draft leave order only: the server's count, balance and warnings (slice H5). */
  count?: LeaveCount | null
  balance?: string | null
  warnings?: LeaveWarning[]
}

/** The register of the orders: the newest first, `truncated` when more rows exist than the server read. */
export interface HrOrderList {
  items: HrOrder[]
  truncated: boolean
}

/** One fact of the life of an order (the route `GET /orders/:id/history`, T-4826; the gap analysis P-02):
 *  what happened -- `created`, `changed`, the state the order reached (`executed`, `approved`,
 *  `printed`, `closed`, `cancelled`) or `deleted` -- the actor of the fact and the instant of it.
 *  The name of the actor is nil for a system write and for a user that no longer exists: the screen
 *  shows the name or nothing, never a raw id. */
export interface HrOrderHistoryFact {
  event: string
  actor_id: string | null
  actor_display_name: string | null
  at: string
}

/** The facts of the life of one order, oldest first; `truncated` says that more exist than the server
 *  read (the server reads at most 200 of them). */
export interface HrOrderHistoryPage {
  items: HrOrderHistoryFact[]
  truncated: boolean
}

/** One row of the director's list of the orders waiting for signature (T-4699, `GET /orders-for-signature`):
 *  the first short name of the order's employees, "+N more" when there are more. Never an IIN. */
export interface HrSignOrderRow {
  id: string
  kind: string
  number: string | null
  order_date: string
  employee: string
  state: string
}

export interface HrSignOrderList {
  items: HrSignOrderRow[]
  truncated: boolean
}

/** The printed fields of one order, as the server narrows them for the director: nothing of the card. */
export type HrSignOrder = Record<string, unknown> & { id: string; kind: string; state: string; title?: string | null }


/** One kind of the register the caller may create (T-4750). The registry of the server owns the
 *  kinds and the start of each one, so the "New order" menu of the register cannot drift from them.
 *
 *  `start` is how the web opens the order of that kind: `draft` (the draft form of the kind),
 *  `hiring` (the hiring process), `employee_tab` (the officer chooses the employee, then that tab
 *  of the card opens) or `cancel_order` (the officer chooses the order to cancel, then its
 *  cancelling section opens). `available` is false for a kind with no start in the web yet: the menu
 *  shows it disabled with its `reason`. `types` names the types of a kind with one form per type
 *  (the dismissal): the menu offers one entry per type. `permission` is the atom that guards the
 *  creation of the kind: an entry the caller does not hold is not shown. */
export interface HrOrderKind {
  kind: string
  available: boolean
  reason?: string
  start?: 'draft' | 'hiring' | 'employee_tab' | 'cancel_order'
  tab?: string
  types?: string[]
  permission?: string
}

/** The kinds the caller may create: the entries of the "New order" menu of the register. */
export interface HrOrderKindList {
  items: HrOrderKind[]
}

/** The filters of the register: the series, the state and the year of the order date. */
export interface HrOrderFilters {
  series?: string
  state?: string
  year?: string
}

/** One HR series (Л/С, К or П): the last used number of the series and the number that follows it. */
export interface HrSeries {
  series: string
  key: string
  letters: string
  period: string
  counter: number
  next_number: number
}

/** One line of the gap log: a number of a cancelled order that stays used (or went back to its series). */
export interface HrGapLine {
  number: number
  formatted?: string
  series: string
  outcome: string
  inserted_at?: string
}

/** The numbering of the HR series: the three series and the gap log of the HR series. */
export interface HrSeriesList {
  series: HrSeries[]
  gap_log: HrGapLine[]
}

/** The filters of the printed register: the filters of the list and the language of the form. */
export interface HrRegisterPrint {
  series: string
  state?: string
  year?: string
  lang?: string
  /** Absent: the PDF. */
  format?: 'docx'
}

/** One step of a hiring: its state (`open`, `done`, `not_needed`, `pending`) and the reason of a step
 *  that was marked not needed. */
export interface HrHiringStep {
  step: string
  state: string
  reason?: string | null
}

/** What a cancelled hiring carries (T-4587): who cancelled it, when and why. `by_name` is the
 *  display name of the officer; `by` is the id the audit entry names (the screen shows the name and
 *  never a raw id). A hiring that was closed in another way carries no cancellation at all. */
export interface HrHiringCancellation {
  by: string | null
  by_name?: string | null
  at: string | null
  reason: string | null
}

/** One hiring process: the five steps in order, the state of the hiring and the step that is open. */
export interface HrHiring {
  id: string
  state: string
  steps: HrHiringStep[]
  next_step?: string | null
  employee_id?: string | null
  /** The record id of the labour contract of the card, when one is written (the approval reads it here). */
  contract_id?: string | null
  started_by?: string | null
  started_at: string
  cancellation?: HrHiringCancellation | null
}

/** The hirings, newest first; `truncated` says when more exist than the server read. */
export interface HrHiringList {
  items: HrHiring[]
  truncated: boolean
}

/** The summary of an approved contract: its number and the register row it was posted to. */
export interface HrContractApproved {
  record_id: string
  number: string | null
  state: string
  contract_date?: string
  register_row_id?: string
}

/** One row of the contract register (BP-HR-34): the number of the contract, the date, the employee,
 *  the kind of the contract, the dates of the work and the state. No IIN and no document number:
 *  the personal data of the card stays on the card. */
export interface HrContractRegisterRow {
  record_id: string
  number: string
  contract_date: string
  employee: string
  kind: string
  start_date: string
  end_date: string | null
  state: string
}

/** One row of the assignment register (BP-HR-34): the employee, the unit, the position, the dates of
 *  the assignment (`to_date` empty while the employee works) and the orders that opened and closed
 *  it. */
export interface HrAssignmentRegisterRow {
  record_id: string
  employee: string
  unit: string
  position: string
  from_date: string
  to_date: string | null
}

/** The rows of a register, newest first; `truncated` says when more exist than the server read. */
export interface HrRegisterList<TRow> {
  items: TRow[]
  truncated: boolean
}

/** The terms of a labour contract (REQ-941 part 3, SR-21, BP-HR-32): the twelve fields of the form of
 *  the employee card. The server owns the kind, the dates and the terms; the web sends nothing else --
 *  no employee id, no number, no state, no source (the server refuses any other key with 422
 *  `field_not_allowed`). */
export interface HrContractTerms {
  signer_id?: string
  kind: string
  contract_date: string
  start_date: string
  end_date: string
  unit_id: string
  position_id: string
  work_place: string
  conclusion_place: string
  salary: string
  probation_months: number
  probation_from: string
  probation_to: string
  probation_reason: string
}

/** The assignment row of the employee: the unit, the position and the date the assignment starts. */
export interface HrContractAssignment {
  record_id: string
  unit_id: string
  position_id: string
  from_date: string
}

/** The answer of the read of the contract of a card: the terms of the contract, the number of its
 *  labour contract register row, the state of that row and the assignment row of the employee. A card
 *  with no contract answers an empty contract and no number (the form is empty, not an error). */
export interface HrEmployeeContract {
  drafted_by?: string | null
  signer_snapshot?: HrSignerSnapshot | null
  /** The name of the stored signer, on a read: the screen shows it without the signer list. */
  signer_name?: string
  /** Where the contract register row came from. */
  source?: string
  employee_id: string
  contract: Partial<HrContractTerms> & { state?: string }
  contract_id: string | null
  number: string | null
  state: string | null
  register_row_id: string | null
  assignment: HrContractAssignment | null
}

/** The answer of the save of the contract of a card: the same summary and the id of the assignment row
 *  the write opened (a rewrite keeps the row it found). */
export interface HrEmployeeContractSummary extends HrEmployeeContract {
  assignment_row_id: string | null
}

/** The period of a register: `from` and `to` are ISO dates, empty for no bound. */
export interface HrRegisterFilters {
  from?: string
  to?: string
}

/** The card of a candidate: the names, the gender, the status and the personnel number. The create
 *  answers the `warnings` of the same names (A-31): the screen shows them, they are not a refusal. */
export interface HrCandidate {
  record_id: string
  surname?: string
  name?: string
  patronymic?: string
  gender?: string
  status?: string
  personnel_number?: string
  warnings?: string[]
}

export const hrApi = {
  /** The signer periods of one company (the panel of the legal-entity record reads the periods of the
   *  company it belongs to; the server filters them, so the panel never holds another company's). */
  signers: (legalEntityId: string) =>
    client.get<HrSignerList>(`${BASE}/signers`, { legal_entity_id: legalEntityId }),
  /** The signers a document of the employee of `cardId` dated `date` may name (T-5366). `author` is the
   *  creator an existing document holds, `''` when it holds none; a new document sends none and is
   *  the caller's. */
  signerChoices: (cardId: string, date: string, author?: string) =>
    client.get<HrSignerChoices>(`${BASE}/signers`, {
      card_id: cardId,
      date,
      ...(author !== undefined ? { author } : {}),
    }),
  /** Names a signer of a company from a date; the server closes the open period the day before. */
  createSigner: (body: HrSignerBody) => client.post<HrSignerPeriod>(`${BASE}/signers`, body),
  /** Changes a period of the company: the name, the title and the end of the period (REQ-948). */
  updateSigner: (id: string, body: HrSignerChangeBody) =>
    client.patch<HrSignerPeriod>(`${BASE}/signers/${seg(id)}`, body),
  /** The register. The server reads the filters it knows and refuses an unknown value (422 `field_invalid`). */
  orders: (filters: HrOrderFilters) =>
    client.get<HrOrderList>(`${BASE}/orders`, {
      series: filters.series,
      state: filters.state,
      year: filters.year,
    }),
  order: (id: string) => client.get<HrOrder>(`${BASE}/orders/${id}`),
  /** The facts of the life of one order (T-4826, the gap analysis P-02): the oldest first, with the
   *  actor and the instant of every fact. The history of a deleted draft keeps its delete event. */
  orderHistory: (id: string) => client.get<HrOrderHistoryPage>(`${BASE}/orders/${seg(id)}/history`),
  /** The kinds of the register the caller may create, with the start of each one (T-4750). The
   *  "New order" menu of the register is built from this list. */
  orderKinds: () => client.get<HrOrderKindList>(`${BASE}/order-kinds`),
  /** Creates a draft. The server takes the series and the state from the kind, never from the body. */
  createOrder: (attrs: Record<string, unknown>) => client.post<HrOrder>(`${BASE}/orders`, attrs),
  updateOrder: (id: string, attrs: Record<string, unknown>) =>
    client.patch<HrOrder>(`${BASE}/orders/${id}`, attrs),
  deleteOrder: (id: string) => client.delete<void>(`${BASE}/orders/${id}`),
  /** "Execute and approve" (mode one person): the number is given to the order here. */
  approveOrder: (id: string) => client.post<HrOrder>(`${BASE}/orders/${id}/approve`, {}),
  /** Creates the cancelling draft of an approved, printed or closed order. */
  cancelOrder: (id: string, attrs: { reason: string; basis: string; order_date?: string }) =>
    client.post<HrOrder>(`${BASE}/orders/${id}/cancel`, attrs),
  /** The numbering of the HR series: the last used number of every series and the gap log. */
  series: () => client.get<HrSeriesList>(`${BASE}/series`),
  /** Sets the last used number of a series. The reason is written to the audit log with the change.
   *  The route is the one of the number sequences (P-3), which the Chief HR Officer holds. */
  setCounter: (key: string, counter: number, reason: string) =>
    client.put<{ key: string; period: string; old: number; new: number }>(
      `/api/v1/number-sequences/${key}/counter`,
      { counter, reason },
    ),
  /** The filled form of an approved or printed order; the server moves the order to `printed`. */
  printOrder: (id: string, format: PrintFormat, lang: PrintLang) =>
    client.postFile(`${BASE}/orders/${encodeURIComponent(id)}/print?format=${format}&lang=${lang}`, {}),
  /** The empty form of a kind; it changes nothing. */
  printEmptyOrder: (kind: string, format: PrintFormat, lang: PrintLang, type?: string) =>
    client.getBlob(`${BASE}/orders/print-empty`, { kind, ...(type ? { type } : {}), format, lang }),
  /**
   * The printed register of one series: the filtered list of the orders of the series, one line per
   * order (the number, the date, the kind and the employees; never an IIN). The server sends the
   * file, so the call goes through `client.getBlob` (the bearer header is attached).
   */
  printRegister: (filters: HrRegisterPrint) =>
    client.getBlob(`${BASE}/orders/print-register`, {
      series: filters.series,
      state: filters.state,
      year: filters.year,
      lang: filters.lang,
      format: filters.format,
    }),
  /** The director's list: approved and printed orders, oldest first (needs `HrOrdersSignRead`). */
  signOrders: () => client.get<HrSignOrderList>(`${BASE}/orders-for-signature`),
  /** One order of that list with the printed fields only; a refusal is the 404 of a record that does not exist. */
  signOrder: (id: string, lang: PrintLang) =>
    client.get<HrSignOrder>(`${BASE}/orders-for-signature/${seg(id)}`, { lang }),
  /** The director's print: the same form, the state of the order is NOT changed. */
  printSignOrder: (id: string, format: PrintFormat, lang: PrintLang) =>
    client.postFile(`${BASE}/orders-for-signature/${seg(id)}/print?format=${format}&lang=${lang}`, {}),
  /** The hirings of the company, newest first. */
  hirings: () => client.get<HrHiringList>(`${BASE}/hirings`),
  /** The open hirings the caller started (BP-HR-73, `?mine=true`): the panel of the home page. */
  myOpenHirings: () => client.get<HrHiringList>(`${BASE}/hirings?mine=true`),
  /** One hiring with its five steps. */
  hiring: (id: string) => client.get<HrHiring>(`${BASE}/hirings/${id}`),
  /** Starts one hiring: the first step is open. The server refuses when the definition is not active. */
  startHiring: () => client.post<HrHiring>(`${BASE}/hirings`, {}),
  /** Completes the open step of a hiring. The body carries the evidence of the step (`employee_id` of
   *  the candidate for the application step); the server refuses when the evidence is missing. */
  completeHiringStep: (id: string, step: string, attrs: Record<string, unknown>) =>
    client.post<HrHiring>(`${BASE}/hirings/${id}/steps/${step}/complete`, attrs),
  /** Marks the open step not needed with a typed reason. The hiring order refuses it (`:step_required`). */
  notNeededHiringStep: (id: string, step: string, reason: string) =>
    client.post<HrHiring>(`${BASE}/hirings/${id}/steps/${step}/not-needed`, { reason }),
  /** Cancels a hiring that will not happen (T-4587). The reason is required. The server refuses when a
   *  hiring order of the hiring is approved (`hiring_order_approved`: the cancelling order of H2 is the
   *  way then) and when the hiring is not open (`hiring_not_open`). */
  cancelHiring: (id: string, reason: string) => client.post<HrHiring>(`${BASE}/hirings/${id}/cancel`, { reason }),
  /** Creates the card of the candidate (the application step): the org employee and its card in one
   *  transaction. The answer carries the warning of the same names (A-31). */
  createCandidate: (attrs: Record<string, unknown>) => client.post<HrCandidate>(`${BASE}/employees`, attrs),
  /** The labour contract of the hiring (step 2): the body IS the contract. The server writes it (the rules
   *  of `Letflow.Modules.Hr.ContractRules`) and completes the step with it. */
  saveContract: (id: string, attrs: Record<string, unknown>) =>
    client.post<HrHiring>(`${BASE}/hirings/${seg(id)}/steps/contract/complete`, attrs),
  /** The tax-deduction ticks of the card (step 4): the nine ticks and the date of the statement. The body
   *  IS the statement. */
  setDeductions: (id: string, attrs: Record<string, unknown>) =>
    client.put<HrCard>(`${BASE}/employees/${seg(id)}/deductions`, attrs),
  /** The "probation passed" mark of the card: the date and who (the server writes both). */
  markProbationPassed: (id: string) => client.post<HrCard>(`${BASE}/employees/${seg(id)}/probation-passed`, {}),
  /** Approves the labour contract (BP-HR-32, T-4836): the server takes its number from the series and
   *  posts one row to the contract register. A second approval is 422 `contract_already_approved`. */
  approveContract: (contractId: string) =>
    client.post<HrContractApproved>(`${BASE}/contracts/${seg(contractId)}/approve`, {}),
  /** The contract register (BP-HR-34): the rows of the tenant, the newest contract first. */
  contractRegister: (filters: HrRegisterFilters) =>
    client.get<HrRegisterList<HrContractRegisterRow>>(`${BASE}/registers/contracts`, {
      from: filters.from,
      to: filters.to,
    }),
  /** The labour contract of an employee card (REQ-941 part 3, SR-21, BP-HR-32): the terms of the form,
   *  the number of its labour contract register row, the state of that row and the assignment row of
   *  the employee. The read writes nothing; a card with no contract answers an empty contract and no
   *  number (the form is empty, not an error). */
  employeeContract: (id: string) =>
    client.get<HrEmployeeContract>(`${BASE}/employees/${seg(id)}/contracts`),
  /** Saves the labour contract of an employee card: the twelve terms of the form and nothing else (the
   *  server refuses any other key with 422 `field_not_allowed`). The answer is 201 when the register row
   *  is created and 200 when an existing row is rewritten (the same number either way). */
  saveEmployeeContract: (id: string, terms: HrContractTerms) =>
    client.post<HrEmployeeContractSummary>(`${BASE}/employees/${seg(id)}/contracts`, terms),
  /** The assignment register (BP-HR-34): the rows of the tenant, the newest assignment first. */
  assignmentRegister: (filters: HrRegisterFilters) =>
    client.get<HrRegisterList<HrAssignmentRegisterRow>>(`${BASE}/registers/assignments`, {
      from: filters.from,
      to: filters.to,
    }),
  /** The FILLED print of a card document (the hiring application, the labour contract, the
   *  tax-deduction statement, the personal sheet): the form of the card, the format and the
   *  language. The state of the card is not touched. */
  printCardForm: (id: string, form: string, format: PrintFormat, lang: PrintLang) =>
    client.getBlob(`${BASE}/employees/${encodeURIComponent(id)}/print`, { form, format, lang }),
  /** The EMPTY print of a card document: the layout with every value blank. */
  printEmptyCardForm: (form: string, format: PrintFormat, lang: PrintLang) =>
    client.getBlob(`${BASE}/employees/print-empty`, { form, format, lang }),
  /** T-5464: which languages of a form come out of ONE file (the labour contract is one Word
   *  file with a Kazakh and a Russian column). The server says it; the screen carries no
   *  list of form names. */
  printLanguages: () => client.get<HrPrintLanguages>(`${BASE}/employees/print-languages`),
}
