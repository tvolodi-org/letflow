/** maintenanceModel — GH 4802 / REQ-898. Pure helpers of the maintenance screens: the server's reasons and the
 *  message id each one gets, the limits the form counts, the status and urgency of a request. The server stays
 *  the authority: a reason the list does not know gets the generic text, never the raw code. */
import type { StatusGlyph, StatusTone } from '@/components/ui/StatusPill'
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
  'plan_status_invalid',
  'plan_ended',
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
  // M-6: the checks of the equipment classes (classes.ex).
  'class_code_taken',
  'code_invalid',
  'name_required',
  'work_types_invalid',
  'work_type_invalid',
  'work_type_key_duplicate',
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

// --- the equipment classes (M-6): the rules of the server, mirrored for the form --------------------
// The server stays the authority (classes.ex): these checks only save a round trip. Every number below
// is the server's own: the list of the work types (1..20), the key (at most 32 characters), the name
// (at most 200), the period (1..3650 days or 1..120 months) and the checklist (at most 4000 bytes).

export const MAX_WORK_TYPES = 20
export const MAX_CLASS_NAME = 200
export const MAX_WORK_TYPE_KEY = 32
export const MAX_CHECKLIST = 4000
export const MAX_PERIOD_DAYS = 3650
export const MAX_PERIOD_MONTHS = 120

/** The unit of the period of a work type. */
export type PeriodUnit = 'day' | 'month'

/** One row of the work-type editor of a class: what the user writes before the class is saved. */
export interface WorkTypeDraft {
  key: string
  name: string
  period_value: number
  period_unit: PeriodUnit
  checklist: string
}

const CLASS_CODE_RE = /^[A-Za-z0-9_.-]{1,32}$/
const WORK_TYPE_KEY_RE = /^[a-z0-9_]{1,32}$/

/** The anchored patterns of the server (`\A...\z` in Elixir). The JavaScript `$` also matches before a
 *  line terminator at the end of the text, so the matched text has to be the whole value. */
function matches(pattern: RegExp, value: string): boolean {
  const m = pattern.exec(value)
  return m !== null && m[0].length === value.length
}

/** The bytes of a text, as the server counts them (`byte_size/1`). */
function byteLength(text: string): number {
  return new TextEncoder().encode(text).length
}

/** The message id of the first rule of the code the server would refuse, or null when it is all right. */
export function validateClassCode(code: string): string | null {
  if (code.trim() === '') return 'maintenance.classes.form.errors.codeRequired'
  if (!matches(CLASS_CODE_RE, code)) return 'maintenance.classes.form.errors.codeInvalid'
  return null
}

/** The message id of the first rule of the name the server would refuse, or null when it is all right. */
export function validateClassName(name: string): string | null {
  if (name.trim() === '') return 'maintenance.classes.form.errors.nameRequired'
  if (name.trim().length > MAX_CLASS_NAME) return 'maintenance.classes.form.errors.nameTooLong'
  return null
}

/** The first rule of the work types the server would refuse: the message id and the row that carries it.
 *  The row is null when the error belongs to the list itself (no rows, too many rows); otherwise it is the
 *  row that holds the wrong value, so the message travels to that row and to no other. */
export interface WorkTypesError {
  /** The message id of the error. */
  id: string
  /** The row that carries the error; null when the error belongs to the list. */
  row: number | null
}

/** The first rule of the work types the server would refuse, with the row that carries it. The rules are the
 *  server's own: the list holds 1..20 rows, every row has a key of its own pattern, a name of at most 200
 *  characters, a period of 1..3650 days or 1..120 months and a checklist of at most 4000 bytes, and no key
 *  is used twice. The order is the server's: every row first, the repeated keys after them. */
export function checkWorkTypes(list: WorkTypeDraft[]): WorkTypesError | null {
  if (!Array.isArray(list) || list.length === 0) {
    return { id: 'maintenance.classes.form.errors.workTypesRequired', row: null }
  }
  if (list.length > MAX_WORK_TYPES) {
    return { id: 'maintenance.classes.form.errors.workTypesTooMany', row: null }
  }
  for (const [index, wt] of list.entries()) {
    if (wt.key.trim() === '') return { id: 'maintenance.classes.form.errors.workTypeKeyRequired', row: index }
    if (!matches(WORK_TYPE_KEY_RE, wt.key)) {
      return { id: 'maintenance.classes.form.errors.workTypeKeyInvalid', row: index }
    }
    if (wt.name.trim() === '') return { id: 'maintenance.classes.form.errors.workTypeNameRequired', row: index }
    if (wt.name.trim().length > MAX_CLASS_NAME) {
      return { id: 'maintenance.classes.form.errors.workTypeNameTooLong', row: index }
    }
    const max = wt.period_unit === 'month' ? MAX_PERIOD_MONTHS : MAX_PERIOD_DAYS
    if (!Number.isInteger(wt.period_value) || wt.period_value < 1 || wt.period_value > max) {
      return { id: 'maintenance.classes.form.errors.workTypePeriodInvalid', row: index }
    }
    if (byteLength(wt.checklist) > MAX_CHECKLIST) {
      return { id: 'maintenance.classes.form.errors.workTypeChecklistTooLong', row: index }
    }
  }
  // The repeated key: the error belongs to the row that repeats a key of an earlier row.
  const seen = new Set<string>()
  for (const [index, wt] of list.entries()) {
    if (seen.has(wt.key)) return { id: 'maintenance.classes.form.errors.workTypeKeyDuplicate', row: index }
    seen.add(wt.key)
  }
  return null
}

/** The message id of the first rule of the work types the server would refuse, or null when they are all
 *  right. */
export function validateWorkTypes(list: WorkTypeDraft[]): string | null {
  return checkWorkTypes(list)?.id ?? null
}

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

/** The look of the status of a plan: a word and a glyph, never colour alone (rule 5). The look of a status
 *  lives next to the module that owns the status (NOTES.md section 2), so the classes screen and the plans
 *  screen show the same status of the same plan the same way. */
export function planStatusLook(status: string): { tone: StatusTone; glyph: StatusGlyph } {
  if (status === 'active') return { tone: 'success', glyph: 'dot' }
  if (status === 'paused') return { tone: 'warning', glyph: 'half' }
  if (status === 'ended') return { tone: 'neutral', glyph: 'dash' }
  return { tone: 'neutral', glyph: 'ring' }
}

/** The message id of the status of a plan; an unknown value gets the unknown text. The classes screen and
 *  the plans screen name a status of a plan the same way (one set of ids for one status). */
export function planStatusMessageId(status: string): string {
  return ['active', 'paused', 'ended'].includes(status)
    ? `maintenance.classes.planStatus.${status}`
    : 'maintenance.classes.planStatus.unknown'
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
