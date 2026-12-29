/** hrDismissal.api — the basis documents of a dismissal (HR slice H4, build row H4-4; routes of
 *  `Letflow.Modules.Hr.DismissalDocuments`, T-4451) and the body of the dismissal order, which is an
 *  order of kind `dismissal` of the order routes (`hr.api`). No call sends a tenant identifier. */
import { client } from '@/api/client'
import type { HrSignerSnapshot } from './hr.api'

const BASE = '/api/v1/modules/hr/dismissal-documents'

export const DISMISSAL_TYPES = ['agreement', 'probation_failed'] as const
export type DismissalType = (typeof DISMISSAL_TYPES)[number]

export interface DismissalDocument {
  record_id: string
  kind: 'application' | 'notice'
  state: string
  document_date: string
  /** A notice gets its number at the approval. */
  number?: string
  employee_id?: string
  signer_id?: string
  drafted_by?: string
  signer_snapshot?: HrSignerSnapshot
  /** The name of the stored signer, on a read. */
  signer_name?: string
  /** The typed fields, as the read of a saved document returns them. */
  [field: string]: unknown
}

export const hrDismissalApi = {
  read: (id: string) => client.get<DismissalDocument>(`${BASE}/${encodeURIComponent(id)}`),
  create: (attrs: Record<string, unknown>) => client.post<DismissalDocument>(BASE, attrs),
  approve: (id: string) => client.post<DismissalDocument>(`${BASE}/${encodeURIComponent(id)}/approve`, {}),
  remove: (id: string) => client.delete<void>(`${BASE}/${encodeURIComponent(id)}`),
}

/** The basis document an officer left open on a card, per tenant and card: the server has no list of
 *  them, so the tab of the browser remembers the id and reads the document again when it opens. */
export interface OpenDismissal {
  type: DismissalType
  id: string
}

export function openDismissal(tenant: string | null, cardId: string) {
  const key = `letflow.hr.dismissal.${tenant ?? '-'}.${cardId}`
  return {
    get(): OpenDismissal | null {
      try {
        const value = JSON.parse(window.sessionStorage.getItem(key) ?? 'null') as Partial<OpenDismissal> | null
        return typeof value?.id === 'string' && DISMISSAL_TYPES.includes(value.type as DismissalType)
          ? (value as OpenDismissal)
          : null
      } catch {
        return null
      }
    },
    set(value: OpenDismissal | null): void {
      try {
        if (value) window.sessionStorage.setItem(key, JSON.stringify(value))
        else window.sessionStorage.removeItem(key)
      } catch {
        // No storage: the document is still worked with in the open tab.
      }
    },
  }
}

/** What the officer types on a dismissal order. */
export interface DismissalOrderValues {
  last_working_day: string
  compensation_days: string
  compensation_amount: string
  application_not_needed_reason: string
}

export function readDismissalValues(body: Record<string, unknown> | undefined): DismissalOrderValues {
  const read = (key: string): string => {
    const value = body?.[key]
    return typeof value === 'string' || typeof value === 'number' ? String(value) : ''
  }
  return {
    last_working_day: read('last_working_day'),
    compensation_days: read('compensation_days'),
    compensation_amount: read('compensation_amount'),
    application_not_needed_reason: read('application_not_needed_reason'),
  }
}

/** The body the server takes: the type, the basis and the typed fields, nothing of what the server
 *  copied (position, unit, contract). An empty compensation field is left out; a value that is not a
 *  whole number of days is sent as typed, so the server refuses it. */
export function dismissalBody(
  type: string,
  basis: { application_id?: unknown; notice_id?: unknown },
  values: DismissalOrderValues,
): Record<string, unknown> {
  const out: Record<string, unknown> = { type, last_working_day: values.last_working_day }
  if (basis.notice_id) out.notice_id = basis.notice_id
  else if (basis.application_id) out.application_id = basis.application_id
  else out.application_not_needed_reason = values.application_not_needed_reason
  const days = values.compensation_days.trim()
  if (days !== '') out.compensation_days = /^\d+$/.test(days) ? Number(days) : days
  const amount = values.compensation_amount.replace(/\s/g, '').replace(',', '.')
  if (amount !== '') out.compensation_amount = amount
  return out
}

const REFUSALS = new Set([
  'not_working',
  'no_probation',
  'already_passed',
  'probation_over',
  'date_before_assignment',
  'dismissal_open',
  'basis_missing',
  'document_not_draft',
  'order_date_outside_period',
  'employees_invalid',
  'field_invalid',
  'kind_not_postable',
])

/** The message of a refusal of the server; the code is the `detail` of the problem. */
export function dismissalRefusalId(err: unknown): string {
  const detail = (err as { details?: { detail?: unknown } } | null | undefined)?.details?.detail
  return typeof detail === 'string' && REFUSALS.has(detail)
    ? `hr.dismissal.refusal.${detail}`
    : 'hr.dismissal.refusal.failed'
}
