/** hrEmployees.api — calls of the HR employee screens (HR slice H1, build row W2; BP-HR-03).
 *
 *  The card of an employee: the list, the create (the org employee and its card in one server write), the read,
 *  the change and the change log (design `docs/bp/hr/h1-module-shell.md` sections 4.2 and 4.3). No call sends a
 *  tenant identifier: the server reads the tenant from the session, so the card of one tenant can never reach
 *  another (INV-10). The permission of every call is `HrAccess`, which the Chief HR Officer list grants at the
 *  request edge (`Letflow.Api.HrOfficers`). */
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
  family_data?: string | null
  education?: string | null
  pensioner?: boolean | null
  disability?: boolean | null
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

/** The exact-match filter of the list: the personnel number, the surname or the IIN. */
export interface HrEmployeeFilter {
  surname?: string
  iin?: string
  code?: string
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
 *  refusal falls back to the generic sentence. The shape is the one of the officers screen
 *  (`web/src/modules/hr/HrOfficersPage.tsx:41-49`). */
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

export const hrEmployeesApi = {
  list: (filter: HrEmployeeFilter) => client.get<HrEmployeePage>(`${BASE}/employees`, { ...filter }),
  create: (attrs: Record<string, unknown>) => client.post<HrCard>(`${BASE}/employees`, attrs),
  read: (id: string) => client.get<HrCard>(`${BASE}/employees/${seg(id)}`),
  update: (id: string, attrs: Record<string, unknown>) => client.patch<HrCard>(`${BASE}/employees/${seg(id)}`, attrs),
  history: (id: string) => client.get<HrHistoryPage>(`${BASE}/employees/${seg(id)}/history`),
}
