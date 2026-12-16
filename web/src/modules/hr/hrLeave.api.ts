/** hrLeave.api — the leave routes of the HR module (HR slice H5, build row H5-6; design
 *  `docs/bp/hr/h5-vacation.md`): the leave application and the balance register of a card. The leave
 *  ORDER goes through the order routes of `hr.api`. No call sends a tenant identifier (INV-10). */
import { client } from '@/api/client'

const BASE = '/api/v1/modules/hr'
const seg = (id: string) => encodeURIComponent(id)

export const LEAVE_TYPES = ['annual_leave', 'unpaid_leave', 'study_leave'] as const

/** What the server counted for a draft (an application or a leave order). */
export interface LeaveCount {
  days: number
  excluded: string[]
  setting: string
}

export interface LeaveWarning {
  code: string
  excess?: string
  year?: number
}

/** The preview the server adds to a draft application and to a draft leave order. */
export interface LeavePreview {
  count?: LeaveCount | null
  balance?: string | null
  warnings?: LeaveWarning[]
}

export interface LeaveApplication extends LeavePreview {
  record_id: string
  state: string
  counted_days?: number
}

export interface LeaveMovement {
  id: string
  date: string
  kind: string
  days: string
  reason?: string
}

export interface LeaveBalance {
  balance: string
  movements: LeaveMovement[]
}

export const hrLeaveApi = {
  balance: (cardId: string) => client.get<LeaveBalance>(`${BASE}/employees/${seg(cardId)}/leave-balance`),
  correct: (cardId: string, body: { days: string; reason: string }) =>
    client.post<LeaveMovement>(`${BASE}/employees/${seg(cardId)}/leave-balance/corrections`, body),
  createApplication: (body: Record<string, unknown>) => client.post<LeaveApplication>(`${BASE}/leave-applications`, body),
  updateApplication: (id: string, body: Record<string, unknown>) =>
    client.patch<LeaveApplication>(`${BASE}/leave-applications/${seg(id)}`, body),
  approveApplication: (id: string) => client.post<LeaveApplication>(`${BASE}/leave-applications/${seg(id)}/approve`, {}),
  deleteApplication: (id: string) => client.delete<void>(`${BASE}/leave-applications/${seg(id)}`),
}

const REFUSALS = [
  'employee_not_working',
  'leave_dates_invalid',
  'leave_before_start',
  'leave_days_zero',
  'leave_overlap',
  'application_not_done',
  'application_not_draft',
  'calendar_missing',
  'field_invalid',
  'reason_required',
  'reason_too_long',
  'days_invalid',
]

/** The message id of a refusal of a leave route; the code is the problem detail of the server. */
export function leaveRefusalId(err: unknown): string {
  const detail = (err as { details?: { detail?: unknown } } | null | undefined)?.details?.detail
  return typeof detail === 'string' && REFUSALS.includes(detail)
    ? `hr.leave.refusal.${detail}`
    : 'hr.leave.refusal.failed'
}

/** The year a `calendar_missing` refusal names (R5). */
export function leaveRefusalYear(err: unknown): string {
  const year = (err as { details?: { year?: unknown } } | null | undefined)?.details?.year
  return typeof year === 'number' ? String(year) : ''
}

/** `iso` plus `days` calendar days. */
export function addDays(iso: string, days: number): string {
  const d = new Date(`${iso}T00:00:00Z`)
  d.setUTCDate(d.getUTCDate() + days)
  return d.toISOString().slice(0, 10)
}
