/** maintenanceModel — GH 4802 / REQ-898. Pure helpers of the maintenance screens: the server's reasons and the
 *  message id each one gets, the limits the form counts, the status and urgency of a request. The server stays
 *  the authority: a reason the list does not know gets the generic text, never the raw code. */
import type { StatusTone } from '@/components/ui/StatusPill'
import { localIsoInZone } from '@/i18n/format'
import type { ClassException, PlanWork, WorkType } from './maintenance.api'
import { MAX_PHOTOS, MAX_DESCRIPTION } from './maintenanceLimits'

export { MAX_PHOTOS, MAX_DESCRIPTION }

/** Every `reason` the maintenance routes can answer (requests.ex, photos.ex, orders.ex). Each has a message. */
export const REASONS = [
  'new_date_in_past',
  'new_date_out_of_range',
  'new_date_before_last',
  'new_date_after_next',
  'plan_not_active',
  'reason_too_long',
  'asset_card_not_found',
  'asset_card_inactive',
  'asset_card_no_org_unit',
  'description_required',
  'description_too_long',
  'invalid_urgency',
  'reason_required',
  'invalid_filter',
  'field_not_allowed',
  'field_invalid',
  'request_not_new',
  'definition_not_active',
  'order_not_assignable',
  'order_source_invalid',
  'assignee_not_found',
  'idempotency_key_reuse',
  'card_has_class',
  'exception_invalid',
  'class_not_found',
  'class_inactive',
  'combine_mode_invalid',
  // M-8 (REQ-923, BP-MAINTENANCE-28): the refusals of a meter reading.
  'value_below_last',
  'value_invalid',
  'read_at_invalid',
  'read_at_before_last',
  'read_at_in_future',
  'note_required',
  'note_too_long',
] as const

export type Reason = (typeof REASONS)[number]

/** Every `reason` a photo upload can answer (the attachment service's refusals). */
export const PHOTO_REASONS = [
  'photo_type_not_allowed',
  'photo_malformed',
  'photo_too_large',
  'photo_infected',
  'owner_cap_reached',
  'caption_invalid',
  'invalid_order',
  'photo_not_own',
  'photo_locked',
  'storage_quota_exceeded',
  'upload_rate_exceeded',
  'scan_unavailable',
  'original_required',
] as const

export interface MaintenanceErrorInfo {
  status?: number
  reason?: string
}

/** Reads the RFC 9457 body the client keeps in `ApiError.details`. */
export function reasonOf(err: unknown): MaintenanceErrorInfo {
  const e = err as { status?: unknown; details?: Record<string, unknown> } | null | undefined
  const info: MaintenanceErrorInfo = {}
  if (e && typeof e === 'object') {
    if (typeof e.status === 'number') info.status = e.status
    const d = e.details
    if (d && typeof d === 'object' && typeof d['reason'] === 'string') info.reason = d['reason']
  }
  return info
}

function isReason(value: string | undefined): value is Reason {
  return value !== undefined && (REASONS as readonly string[]).includes(value)
}

/** The message id of a refused write. 404 and 403 have one text each; a known reason has its own. */
export function errorMessageId(err: unknown): string {
  const info = reasonOf(err)
  if (info.status === 403) return 'maintenance.error.forbidden'
  if (info.status === 404) return 'maintenance.error.notFound'
  if (isReason(info.reason)) return `maintenance.error.${info.reason}`
  if (info.status === 422) return 'maintenance.error.unknown'
  return 'maintenance.error.generic'
}

/** The message id of a refused meter reading (M-8): the refusals of a reading have their own words (a meter, not
 *  a request), and the reasons of the module carry their own. */
export function meterErrorId(err: unknown): string {
  const info = reasonOf(err)
  if (info.status === 403) return 'maintenance.meters.error.forbidden'
  if (info.status === 404) return 'maintenance.meters.error.notFound'
  return errorMessageId(err)
}

/** The message id of a refused photo upload. */
export function photoErrorId(err: unknown): string {
  const info = reasonOf(err)
  if (info.reason !== undefined && (PHOTO_REASONS as readonly string[]).includes(info.reason)) {
    return `maintenance.photos.error.${info.reason}`
  }
  if (info.reason === 'request_not_new') return 'maintenance.photos.error.request_not_new'
  if (info.status === 404) return 'maintenance.photos.error.notFound'
  if (info.status === 403) return 'maintenance.photos.error.forbidden'
  if (info.status === 429) return 'maintenance.photos.error.upload_rate_exceeded'
  return 'maintenance.photos.error.generic'
}

/**
 * The exceptions of a card, derived from the work types of its class and the works of its plan. The server
 * has no read route for the stored exceptions, and the plan carries the works AFTER the exceptions are applied
 * (`Combine.effective_works/2`): a class work that is missing from the plan is excluded, and a work whose
 * period differs from the period of the class is an own period. The empty works list of a LINKED card means
 * that every work type of its class is excluded.
 */
export function deriveExceptions(
  classWorkTypes: WorkType[],
  planWorks: PlanWork[],
): Record<string, ClassException> {
  const plan = new Map(planWorks.map((w) => [w.key, w]))
  const out: Record<string, ClassException> = {}
  for (const wt of classWorkTypes) {
    const work = plan.get(wt.key)
    if (work == null) {
      out[wt.key] = { excluded: true }
    } else if (work.period_value !== wt.period_value || work.period_unit !== wt.period_unit) {
      out[wt.key] = { period_value: work.period_value, period_unit: work.period_unit }
    }
  }
  return out
}

/** Characters as the server counts them (code points), not UTF-16 units. */
export const codePoints = (text: string) => Array.from(text).length

/** The pill of a request status: a word and a glyph, never colour alone. */
export function statusTone(status: string): StatusTone {
  if (status === 'new') return 'info'
  if (status === 'ordered') return 'current'
  if (status === 'rejected') return 'warning'
  return 'neutral'
}

/** The pill of an urgency: urgent stands out, low stays quiet. */
export function urgencyTone(urgency: string): StatusTone {
  if (urgency === 'urgent') return 'danger'
  if (urgency === 'normal') return 'info'
  return 'neutral'
}

/** The date of a record as the screen shows it: the day and the time of the tenant. */
export function formatWhen(iso: string): string {
  const d = new Date(iso)
  if (Number.isNaN(d.getTime())) return iso
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`
}

/** The moment of a record as the screen shows it: the day and the time of the TENANT zone. The server stores an
 *  instant, so the reader of the screen must see it in the zone of the tenant, not in the zone of the browser
 *  (the same shape as `formatWhen`, one zone further out). The instant itself when the zone is unknown. */
export function formatWhenInZone(iso: string, timeZone: string): string {
  const local = localIsoInZone(iso, timeZone)
  if (local === '') return formatWhen(iso)
  return local.replace('T', ' ')
}

/** The pill of a work order status. A status the screen does not know is shown as unknown, never as a code. */
export function orderStatusTone(status: string): StatusTone {
  if (status === 'open') return 'info'
  if (status === 'in_work') return 'current'
  if (status === 'done') return 'success'
  if (status === 'closed') return 'neutral'
  if (status === 'cancelled') return 'warning'
  return 'neutral'
}

/** The message id of an order status; an unknown value gets the unknown text. */
export function orderStatusMessageId(status: string): string {
  return ['open', 'in_work', 'done', 'closed', 'cancelled'].includes(status)
    ? `maintenance.orders.status.${status}`
    : 'maintenance.orders.status.unknown'
}

/** The message id of the type of an order (M-6); null when the server sent no type the screen knows. */
export function orderTypeMessageId(type: string | null | undefined): string | null {
  return type === 'corrective' || type === 'preventive' ? `maintenance.orders.type.${type}` : null
}

/** The pill of the type of an order: a repair after a fault stands out, a planned repair is quiet. */
export function orderTypeTone(type: string | null | undefined): StatusTone {
  if (type === 'corrective') return 'warning'
  if (type === 'preventive') return 'info'
  return 'neutral'
}

/** The node of the process `maintenance_work_order` that the technician completes (REQ-897). */
export const WORK_NODE_ID = 'maintenance_work'
/** My work orders reads at most this many inbox pages of this size; beyond that the list is cut (UAT assumption). */
export const INBOX_PAGE_SIZE = 200
export const INBOX_MAX_PAGES = 5

/** A row of My work orders: the task, and the order facts read from its instance (null when the read failed). */
export interface MyOrderRow {
  taskId: string
  taskName: string
  createdAt: string
  number: string | null
  inventoryNumber: string | null
  assetName: string | null
  urgency: string | null
  description: string | null
  instanceFailed: boolean
}

const text = (value: unknown): string | null => (typeof value === 'string' && value !== '' ? value : null)

/** The order facts of an instance's variables; every field is optional (a missing one shows a dash). */
export function orderFactsOf(variables: Record<string, unknown> | undefined | null) {
  const v = variables ?? {}
  return {
    number: text(v['maintenance_order_number']),
    inventoryNumber: text(v['asset_inventory_number']),
    assetName: text(v['asset_name']),
    urgency: text(v['urgency']),
    description: text(v['description']),
  }
}

/** Urgent first, then oldest first. A row with an unreadable time sorts last among equals. */
export function sortMyOrders(rows: MyOrderRow[]): MyOrderRow[] {
  const rank = (r: MyOrderRow) => (r.urgency === 'urgent' ? 0 : 1)
  const time = (r: MyOrderRow) => {
    const t = new Date(r.createdAt).getTime()
    return Number.isNaN(t) ? Number.MAX_SAFE_INTEGER : t
  }
  return [...rows].sort((a, b) => rank(a) - rank(b) || time(a) - time(b))
}
