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

/** Reads the refusal out of the error of a call: the problem detail of the server (RFC 9457). */
export function hrRefusal(err: unknown): HrRefusal {
  const e = err as { status?: number; details?: Record<string, unknown> } | null | undefined
  const details = e?.details ?? {}
  const reason = typeof details['detail'] === 'string' ? details['detail'] : ''
  const extensions = (details['extensions'] ?? {}) as Record<string, unknown>
  const field = typeof extensions['field'] === 'string' ? extensions['field'] : undefined
  return { status: e?.status, reason, field }
}

export const hrEmployeesApi = {
  list: (filter: HrEmployeeFilter) => client.get<HrEmployeePage>(`${BASE}/employees`, { ...filter }),
  create: (attrs: Record<string, unknown>) => client.post<HrCard>(`${BASE}/employees`, attrs),
  read: (id: string) => client.get<HrCard>(`${BASE}/employees/${seg(id)}`),
  update: (id: string, attrs: Record<string, unknown>) => client.patch<HrCard>(`${BASE}/employees/${seg(id)}`, attrs),
  history: (id: string) => client.get<HrHistoryPage>(`${BASE}/employees/${seg(id)}/history`),
}
