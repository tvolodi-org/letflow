/** stockRegisterModel — GH 3767 / REQ-724. Pure helpers of the balances and movements screens: query keys of the
 *  routes, the cause and document-type words, the posting range check, error classes. */
import { formatDateTimeInZone } from '@/i18n/format'
import { getUiLocale } from '@/i18n/uiLocaleStore'
import type { ReferenceType } from '@/lib/references/referenceLabel'
import type { BalanceRow, MovementLeg, MovementRow } from './stock.api'

/** Tenant time zone of every stock screen: the REQ-703 server default (`TenantTimezone.default/0`). The web has no
 *  read route for the tenant setting, so this one constant is the single place that names the zone. */
export const STOCK_TIME_ZONE = 'Asia/Almaty'

/** The one date-time formatter of the stock screens: tenant zone, the UI language's single format
 *  (ru/kk/uz `DD-MM-YYYY HH:mm`, en `Nov 5, 2026 16:24`). Empty for null/undefined/''. */
export function formatStockDateTime(
  iso: string | null | undefined,
  o: { locale?: string; seconds?: boolean } = {},
): string {
  return formatDateTimeInZone(iso, { timeZone: STOCK_TIME_ZONE, locale: o.locale ?? getUiLocale(), seconds: o.seconds })
}

export const CAUSES = ['receipt', 'issue', 'write_off', 'transfer', 'hand_over', 'return', 'reversal', 'opening', 'opening_negative', 'count_difference', 'count_set', 'kind_change_out', 'batch_consume', 'batch_produce'] as const
export const DOCUMENT_TYPES = [
  'stock_receipt',
  'stock_issue',
  'stock_writeoff',
  'stock_transfer',
  'stock_handover',
  'stock_return',
  'stock_reversal',
  'stock_opening',
  'stock_quick_count',
  'count.differences',
] as const

/** Master entity types read for names. */
export type MasterType = ReferenceType

export interface BalanceFilters {
  sku: string
  location: string
  org_unit: string
  responsible: string
  lot: string
}
export interface MovementFilters {
  cause: string
  document_type: string
  document_id: string
  from_seq: string
  to_seq: string
}

export const EMPTY_BALANCE_FILTERS: BalanceFilters = { sku: '', location: '', org_unit: '', responsible: '', lot: '' }

function nonEmpty(entries: [string, string][]): Record<string, string> {
  return Object.fromEntries(entries.filter(([, v]) => v.trim() !== '').map(([k, v]) => [k, v.trim()]))
}

/** Exactly the keys the route takes from a filter: never basis, cutoff_seq, as_of or a tenant. */
export function balanceParams(f: BalanceFilters): Record<string, string> {
  return nonEmpty([
    ['sku', f.sku],
    ['location', f.location],
    ['org_unit', f.org_unit],
    ['responsible', f.responsible],
    ['lot', f.lot],
  ])
}

/** The as-of day typed in the date input: sent only when it is a full YYYY-MM-DD (an incomplete value is not sent). */
export const AS_OF_DATE = /^\d{4}-\d{2}-\d{2}$/

/** The browser-local date as YYYY-MM-DD (the server decides by the tenant time zone and stays authoritative). */
export function todayIso(): string {
  const d = new Date()
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`
}

/** The date of `now` in the tenant time zone as YYYY-MM-DD (the zone the balances read states). No zone, or one the
 *  browser does not know, falls back to the browser-local date; the server stays authoritative (T-1925). */
export function tenantTodayIso(zone: string | null | undefined, now: Date = new Date()): string {
  if (zone == null || zone === '') return todayIso()
  try {
    return new Intl.DateTimeFormat('en-CA', { timeZone: zone, year: 'numeric', month: '2-digit', day: '2-digit' }).format(now)
  } catch {
    return todayIso()
  }
}

/** The default period of the Z-7 sheet: the as-of day (when valid and not after `today`), else `today`, and the first
 *  day of that month. */
export function sheetPeriodDefault(asOf: string, today: string): { from: string; to: string } {
  const to = AS_OF_DATE.test(asOf) && asOf <= today ? asOf : today
  return { from: `${to.slice(0, 8)}01`, to }
}

/** Message ids of the problems of a Z-7 period, keyed by the field they belong to. */
export function sheetPeriodError(from: string, to: string, today: string): { from?: string; to?: string } {
  const errors: { from?: string; to?: string } = {}
  if (!AS_OF_DATE.test(from)) errors.from = 'stock.balances.sheet.required'
  if (!AS_OF_DATE.test(to)) errors.to = 'stock.balances.sheet.required'
  if (errors.from === undefined && errors.to === undefined) {
    if (from > to) errors.from = 'stock.balances.sheet.fromAfterTo'
    else if (to > today) errors.to = 'stock.balances.sheet.future'
  }
  return errors
}

/** Filters plus the as-of day. Never basis, as_of, cutoff_seq or a tenant: the server resolves the cutoff and states it. */
export function balanceQuery(f: BalanceFilters, asOf: string): Record<string, string> {
  const day = asOf.trim()
  return { ...balanceParams(f), ...(AS_OF_DATE.test(day) && day <= todayIso() ? { as_of_date: day } : {}) }
}

/** True when both bounds are numbers and from is above to: the range is not sent and the field is marked. */
export function rangeError(from: string, to: string): boolean {
  return /^\d+$/.test(from) && /^\d+$/.test(to) && BigInt(from) > BigInt(to)
}

export function movementParams(f: MovementFilters): Record<string, string> {
  const bad = rangeError(f.from_seq, f.to_seq)
  return nonEmpty([
    ['cause', f.cause],
    ['document_type', f.document_type],
    ['document_id', f.document_id],
    ['from_seq', bad ? '' : f.from_seq],
    ['to_seq', bad ? '' : f.to_seq],
  ])
}

/** The Movements screen narrowed to one document (used by the document view of REQ-722). */
export function movementsLinkFor(documentId: string): string {
  return `/admin/stock/movements?document_id=${encodeURIComponent(documentId)}`
}

export function isMasked(leg: MovementLeg): boolean {
  return leg.masked === true
}

export type RegisterErrorKind = 'invalid' | 'notFound' | 'forbidden' | 'generic'

export function errorKind(err: unknown): RegisterErrorKind {
  const status = (err as { status?: unknown } | null | undefined)?.status
  if (status === 422) return 'invalid'
  if (status === 404) return 'notFound'
  if (status === 403) return 'forbidden'
  return 'generic'
}

export type NameIds = Partial<Record<MasterType, string[]>>

function add(out: NameIds, type: MasterType, id: string | null | undefined) {
  if (typeof id === 'string' && id !== '') (out[type] ??= []).push(id)
}

export function balanceNameIds(rows: BalanceRow[]): NameIds {
  const out: NameIds = {}
  for (const r of rows) {
    add(out, 'catalog_item', r.sku)
    add(out, 'location_node', r.location)
    add(out, 'org_unit', r.org_unit)
    add(out, 'org_employee', r.responsible)
    add(out, 'catalog_lot', r.lot)
    add(out, 'catalog_uom', r.unit_ref)
  }
  return out
}

export function movementNameIds(rows: MovementRow[]): NameIds {
  const out: NameIds = {}
  for (const row of rows) {
    for (const l of row.legs) {
      add(out, 'catalog_uom', l.unit_ref)
      if (isMasked(l)) continue
      add(out, 'catalog_item', l.sku)
      add(out, 'location_node', l.location)
      add(out, 'org_unit', l.org_unit)
      add(out, 'org_employee', l.responsible)
      add(out, 'catalog_lot', l.lot)
    }
  }
  return out
}

/** The document cell shared by Movements and the balance history: `number - kind` linked to the document, the kind
 *  word alone when the row has no number, null (the screen shows a dash) without a document type. */
export function documentCell(
  row: Pick<MovementRow, 'document_type' | 'document_id' | 'document_number'>,
  kindLabel: (documentType: string) => string,
): { text: string; to: string | null } | null {
  if (!row.document_type) return null
  const kind = kindLabel(row.document_type)
  if (!row.document_number) return { text: kind, to: null }
  return {
    text: `${row.document_number} - ${kind}`,
    to: row.document_id ? `/admin/stock/documents/${row.document_id}` : null,
  }
}
