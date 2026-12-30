/** countSheetModel — REQ-822 (K7b). Pure helpers of the asset count sheet: the whole input of a line, the draft of the
 *  "differs from the book" values, who must sign, refusal reasons -> message ids. */
import { isServerBusy } from '@/api/busyRetry'
import type { AssetCountOrder, CountLine, CountLineInput } from './assetCounts.api'
import { reasonOf } from './assetCountsModel'

export const CONDITIONS = ['in_use', 'not_in_use', 'damaged'] as const

/** A whole number of 0 or more, at most 15 digits (the server's rule for low-value lines). */
export const isWhole = (text: string): boolean => /^(0|[1-9][0-9]{0,14})$/.test(text)

/** Fixed and intangible lines are found or not found; every other line takes a whole number. */
export const isFoundLine = (assetKind: string | null | undefined): boolean => assetKind === 'fixed' || assetKind === 'intangible'

export interface Observed {
  location: string
  responsible: string
  user: string
  condition: string
}

export const observedOf = (l: CountLine): Observed => ({
  location: l.observed_location_id ?? '',
  responsible: l.observed_material_responsible_id ?? '',
  user: l.observed_actual_user_id ?? '',
  condition: l.condition ?? '',
})

export const hasObserved = (o: Observed): boolean => Object.values(o).some((v) => v !== '')

/** The four values of a line, in the order the model reads them. */
const OBSERVED_KEYS = ['location', 'responsible', 'user', 'condition'] as const

/** The values on the line: the server's, with the values the person typed since the last answer of the server over
 *  them. A value the server holds again (a scan that counted the line) does not erase what the person typed. */
export function mergeObserved(typed: Observed, previous: Observed, server: Observed): Observed {
  const out = { ...server }
  for (const key of OBSERVED_KEYS) if (typed[key] !== previous[key]) out[key] = typed[key]
  return out
}

/** Whether two sets of values are the same, field by field. */
export function sameObserved(a: Observed, b: Observed): boolean {
  return OBSERVED_KEYS.every((key) => a[key] === b[key])
}

/** The server replaces the whole input of a line, so every save sends all its values; empty ones are left out. */
export function lineBody(counted: { found: boolean } | { quantity: string }, o: Observed): CountLineInput {
  return {
    ...('found' in counted ? { found: counted.found } : { counted_quantity: counted.quantity }),
    ...(o.location ? { observed_location_id: o.location } : {}),
    ...(o.responsible ? { observed_material_responsible_id: o.responsible } : {}),
    ...(o.user ? { observed_actual_user_id: o.user } : {}),
    ...(o.condition ? { condition: o.condition } : {}),
  }
}

export interface SheetSigner {
  id: string
  role: 'chair' | 'member' | 'responsible'
}

/** The people who must sign the paper sheet: chair, members, then every material responsible person of a line (book or
 *  observed) who is not already in the commission. The server decides what is complete. */
export function sheetSigners(order: AssetCountOrder, lines: CountLine[]): SheetSigner[] {
  const chair = order.chair_employee_id ?? ''
  const members = order.member_employee_ids.filter((id) => id !== chair)
  const responsibles = [
    ...new Set(lines.flatMap((l) => [l.book_material_responsible_id, l.observed_material_responsible_id])),
  ]
    .filter((id): id is string => !!id && id !== chair && !members.includes(id))
    .sort()
  return [
    ...(chair ? [{ id: chair, role: 'chair' as const }] : []),
    ...members.map((id) => ({ id, role: 'member' as const })),
    ...responsibles.map((id) => ({ id, role: 'responsible' as const })),
  ]
}

/** The 422 reasons of the sheet routes; each has a message `assets.sheet.reason.<reason>`. */
export const SHEET_REASONS = [
  'unknown_code',
  'code_retired',
  'code_assignment_conflict',
  'code_not_assigned',
  'not_countable_here',
  'scan_ambiguous',
  'location_not_set',
  'kind_not_in_count',
  'card_inactive',
  'count_line_exists',
  'line_not_found',
  'location_not_in_count',
  'employee_inactive',
  'lines_not_counted',
  'signers_incomplete',
  'not_chair',
  'not_commission_member',
  'count_not_due',
  'count_state_invalid',
  'count_too_large',
  'field_invalid',
  'field_not_allowed',
  'print_too_large',
  'print_unsupported_character',
  'document_not_issued',
] as const

/** A request with no answer (or a server fault) may or may not have been applied. */
export function isNoAnswer(err: unknown): boolean {
  const status = (err as { status?: unknown } | null | undefined)?.status
  if (isServerBusy(err)) return false
  return typeof status !== 'number' || status >= 500
}

export function sheetErrorId(err: unknown): string {
  const status = (err as { status?: unknown } | null | undefined)?.status
  const reason = reasonOf(err)
  if (reason !== null && (SHEET_REASONS as readonly string[]).includes(reason)) return `assets.sheet.reason.${reason}`
  if (status === 403) return 'assets.count.error.forbidden'
  if (status === 404) return 'assets.count.error.notFound'
  return 'assets.count.error.generic'
}
