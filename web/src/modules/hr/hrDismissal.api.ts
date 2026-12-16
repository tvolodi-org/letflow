/** hrDismissal.api — the basis documents of a dismissal (HR slice H4, build row H4-4; routes of
 *  `Letflow.Modules.Hr.DismissalDocuments`, T-4451) and the body of the dismissal order, which is an
 *  order of kind `dismissal` of the order routes (`hr.api`). No call sends a tenant identifier. */
import { client } from '@/api/client'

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
}

export const hrDismissalApi = {
  create: (attrs: Record<string, unknown>) => client.post<DismissalDocument>(BASE, attrs),
  approve: (id: string) => client.post<DismissalDocument>(`${BASE}/${encodeURIComponent(id)}/approve`, {}),
  remove: (id: string) => client.delete<void>(`${BASE}/${encodeURIComponent(id)}`),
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
