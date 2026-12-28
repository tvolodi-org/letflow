/** hrEmployees.api — calls of the HR employee screens (HR slice H1, build row W2; BP-HR-03).
 *
 *  The card of an employee: the list, the create (the org employee and its card in one server write), the read,
 *  the change and the change log (design `docs/bp/hr/h1-module-shell.md` sections 4.2 and 4.3). No call sends a
 *  tenant identifier: the server reads the tenant from the session, so the card of one tenant can never reach
 *  another (INV-10). The permission of every call is `HrAccess`, which a ROLE of the company carries (T-4555,
 *  owner D-276 point 1: the grant of the role overlay, `Letflow.Api.TenantGrants`). */
import { client } from '@/api/client'

const BASE = '/api/v1/modules/hr'

/** The fields of the card. The server sends the stored document; a field that was never filled is absent. */
export interface HrCard {
  record_id: string
  personnel_number?: string | null
  org_unit_id?: string | null
  position_id?: string | null
  user_id?: string | null
  surname?: string | null
  name?: string | null
  patronymic?: string | null
  gender?: string | null
  status?: string | null
  birth_date?: string | null
  birth_place?: string | null
  citizenship?: string | null
  id_doc_kind?: string | null
  id_doc_number?: string | null
  id_doc_issuer?: string | null
  id_doc_issue_date?: string | null
  iin?: string | null
  registration_address?: string | null
  residence_address?: string | null
  personal_email?: string | null
  bank_name?: string | null
  bank_bik?: string | null
  bank_account?: string | null
  family_data?: string | null
  education?: string | null
  pensioner?: boolean | null
  disability?: boolean | null
  /** The statement of the tax deductions (HR slice H3, build row B9): the nine ticks of the Ministry form
   *  and the date of the statement. */
  tax_deduction_1?: boolean | null
  tax_deduction_2?: boolean | null
  tax_deduction_3?: boolean | null
  tax_deduction_4?: boolean | null
  tax_deduction_5?: boolean | null
  tax_deduction_6?: boolean | null
  tax_deduction_7?: boolean | null
  tax_deduction_8?: boolean | null
  tax_deduction_9?: boolean | null
  tax_deduction_statement_date?: string | null
  /** The probation of the card (HR slice H3, build row B9): the end date the hiring order copied and the
   *  "probation passed" mark (the date and who wrote it). */
  probation_end_date?: string | null
  probation_passed_date?: string | null
  probation_passed_by?: string | null
  /** T-4742: an archived card is hidden from the list and read-only; there is no delete of a card. */
  archived?: boolean | null
  archived_at?: string | null
  archived_by?: string | null
  archive_reason?: string | null
  /** The answer of a create or a change carries the warnings of the server (the same full name of another card). */
  warnings?: string[]
}

export interface HrEmployeePage {
  items: HrCard[]
  next_cursor: string | null
}

/** One row of the change log: who, when, field, old value, new value. */
export interface HrHistoryRow {
  field: string
  old_value: unknown
  new_value: unknown
  actor_id?: string | null
  actor_display_name?: string | null
  changed_at?: string | null
}

export interface HrHistoryPage {
  items: HrHistoryRow[]
  truncated: boolean
}

/** One document of an employee (HR slice H7, build row H7-3): an order that names the employee or carries
 *  it in one of its lines. `number` is there only after the approval (the server adds it). */
export interface HrEmployeeDocument {
  record_id: string
  kind: string
  series: string
  state: string
  order_date: string
  number?: string
}

/** The documents of one employee: the rows, the notice of a longer list and the kinds the company offers
 *  under "New document" (the module setting `unlinked_kinds`, HR slice H7, build row H7-1). */
export interface HrEmployeeDocuments {
  items: HrEmployeeDocument[]
  truncated: boolean
  unlinked_kinds: string[]
}

/** The filter of the list: the personnel number, the surname or the IIN (exact), and the start of
 *  a surname (`surname_prefix`, the match the picker of the employee searches with, SR-15). */
export interface HrEmployeeFilter {
  surname?: string
  surname_prefix?: string
  iin?: string
  code?: string
  /** `true` lists the archived cards too (T-4742). */
  archived?: 'true'
}

const seg = (id: string) => encodeURIComponent(id)

/** The refusal of the server: the status, the reason the server names and the field it names (if any). */
export interface HrRefusal {
  status?: number
  reason: string
  field?: string
}

/** Reads the refusal out of the error of a call: the problem body of the server (RFC 9457).
 *
 *  The client keeps the whole body of the problem in `details`. The server MERGES the extension members into the
 *  top level of that body (`Letflow.Api.Error.serialise/1`: `Map.merge(extensions)`), so the reason code and the
 *  field a refusal names sit next to `detail`, not under an `extensions` key — the shape the org and the assets
 *  models read (`web/src/modules/org/orgModel.ts:118-120`).
 *
 *  The reason is the CODE of the refusal (`field_invalid`, `field_not_allowed`, `card_read_only`,
 *  `invalid_filter`), not the `detail` of the problem: the module routers answer a refused write with
 *  `Letflow.Modules.RouterKit.unprocessable/3`, which sends the human phrase "request refused" as the `detail`
 *  and the code in the `reason` extension member. */
export function hrRefusal(err: unknown): HrRefusal {
  const e = err as { status?: number; details?: Record<string, unknown> } | null | undefined
  const details = e?.details ?? {}
  const reason = typeof details['reason'] === 'string' ? details['reason'] : ''
  const field = typeof details['field'] === 'string' ? details['field'] : undefined
  return { status: e?.status, reason, field }
}

/** The catalogue id of the refusal of a call: the banner above the form names the reason of the server.
 *
 *  A caller without the HR permission gets the 403 of the request edge and an unknown card answers the same 404 as
 *  a foreign one (INV-5); both are named by their status, the codes of the server name the rest, and an unnamed
 *  refusal falls back to the generic sentence. The shape is the one of the card screen
 *  (`web/src/modules/hr/HrEmployeeCardPage.tsx:437`). */
export function hrRefusalId(err: unknown): string {
  const e = err as { status?: number } | null | undefined
  if (e?.status === 403) return 'hr.employees.refusal.forbidden'
  if (e?.status === 404) return 'hr.employees.refusal.not_found'
  switch (hrRefusal(err).reason) {
    case 'field_invalid':
      return 'hr.employees.refusal.field_invalid'
    case 'field_not_allowed':
      return 'hr.employees.refusal.field_not_allowed'
    case 'card_read_only':
      return 'hr.employees.refusal.card_read_only'
    case 'invalid_filter':
      return 'hr.employees.refusal.invalid_filter'
    case 'reason_required':
      return 'hr.employees.refusal.reason_required'
    case 'reason_too_long':
      return 'hr.employees.refusal.reason_too_long'
    case 'already_archived':
    case 'not_archived':
      return 'hr.employees.refusal.archive_state'
    default:
      return 'hr.employees.refusal.failed'
  }
}

/** The text that stands under the field a refusal names: the code of the refusal decides it. */
export function hrFieldRefusalId(err: unknown): string {
  return hrRefusal(err).reason === 'field_not_allowed'
    ? 'hr.employees.refusal.field_not_allowed'
    : 'hr.employees.refusal.field_invalid'
}

/** The refusal of the create, as the create form needs it: the sentence of the server and the control the
 *  refusal belongs to.
 *
 *  The create writes the org employee and the card in one transaction, so the refusals of the org employee are
 *  the refusals of the create: the personnel number (`code`) is required, the unit and the position are checked
 *  against the org (`Letflow.Modules.Org.People`), and the personnel number of another employee is refused by
 *  the unique constraint of the org record (`record_payload_invalid` with the field names).
 *
 *  A 404 of the create is NOT a missing card: the card does not exist yet, so a 404 is a unit or a position the
 *  server did not find (`Letflow.Modules.Hr.Router` maps both to the 404). The create screen says so. */
export interface HrCreateRefusal {
  /** The message id of the sentence of the refusal. */
  id: string
  /** The control of the form the refusal belongs to; a refusal without one stands in the banner. */
  field?: string
}

export function hrCreateRefusal(err: unknown): HrCreateRefusal {
  const e = err as { status?: number; details?: Record<string, unknown> } | null | undefined
  const details = e?.details ?? {}
  const reason = typeof details['reason'] === 'string' ? details['reason'] : ''
  const field = typeof details['field'] === 'string' ? details['field'] : undefined
  const fields = Array.isArray(details['fields']) ? (details['fields'] as string[]) : []

  if (e?.status === 403) return { id: 'hr.employees.refusal.forbidden' }
  if (e?.status === 404) return { id: 'hr.employees.refusal.create.not_found' }

  switch (reason) {
    case 'field_invalid':
      if (field === 'org_unit_id') return { id: 'hr.employees.refusal.unit_not_found', field: 'org_unit_id' }
      if (field === 'position_id') return { id: 'hr.employees.refusal.position_not_found', field: 'position_id' }
      return { id: 'hr.employees.refusal.field_invalid', ...(field ? { field } : {}) }
    case 'field_not_allowed':
      return { id: 'hr.employees.refusal.field_not_allowed', ...(field ? { field } : {}) }
    case 'card_read_only':
      return { id: 'hr.employees.refusal.card_read_only' }
    case 'unit_not_found':
      return { id: 'hr.employees.refusal.unit_not_found', field: 'org_unit_id' }
    case 'unit_inactive':
      return { id: 'hr.employees.refusal.unit_inactive', field: 'org_unit_id' }
    case 'position_not_found':
      return { id: 'hr.employees.refusal.position_not_found', field: 'position_id' }
    case 'position_inactive':
      return { id: 'hr.employees.refusal.position_inactive', field: 'position_id' }
    case 'position_not_in_unit':
      return { id: 'hr.employees.refusal.position_not_in_unit', field: 'position_id' }
    case 'record_payload_invalid':
      // The unique constraint of the org employee: the personnel number is taken by another employee.
      if (fields.includes('code')) return { id: 'hr.employees.refusal.duplicate_code', field: 'code' }
      return { id: 'hr.employees.refusal.failed' }
    default:
      return { id: 'hr.employees.refusal.failed' }
  }
}

export const hrEmployeesApi = {
  /** One page of the list. The server caps the page at 50 rows by default and answers the cursor of the next
   *  page; the screen pages on it (`next_cursor`), so the officer sees the whole list. */
  list: (filter: HrEmployeeFilter, page?: { limit?: number; cursor?: string | null }) =>
    client.get<HrEmployeePage>(`${BASE}/employees`, {
      ...filter,
      ...(page?.limit ? { limit: String(page.limit) } : {}),
      ...(page?.cursor ? { cursor: page.cursor } : {}),
    }),
  create: (attrs: Record<string, unknown>) => client.post<HrCard>(`${BASE}/employees`, attrs),
  read: (id: string) => client.get<HrCard>(`${BASE}/employees/${seg(id)}`),
  update: (id: string, attrs: Record<string, unknown>) => client.patch<HrCard>(`${BASE}/employees/${seg(id)}`, attrs),
  archive: (id: string, reason: string) =>
    client.post<HrCard>(`${BASE}/employees/${seg(id)}/archive`, { reason }),
  restore: (id: string) => client.post<HrCard>(`${BASE}/employees/${seg(id)}/restore`, {}),
  history: (id: string) => client.get<HrHistoryPage>(`${BASE}/employees/${seg(id)}/history`),
  /** The documents of one employee (HR slice H7, build row H7-3): the orders that name the employee or
   *  carry it in one of their lines. The answer carries the kinds the company offers under "New document"
   *  (the module setting `unlinked_kinds`), so the menu of the card is read from the server and not from a
   *  constant of the screen. */
  documents: (id: string) => client.get<HrEmployeeDocuments>(`${BASE}/employees/${seg(id)}/documents`),
}
