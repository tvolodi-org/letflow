/** itemsModel — T-1402. Pure helpers of the Items screen: record to row, client-side search, tracking filter,
 *  retired switch, sort and paging. All filtering is client-side over the cursor-followed catalog_item query, so an
 *  item without `tracking_policy` counts as `none`. */
import type { EntityRecord } from '@/types/api'

export const TRACKING_POLICIES = ['none', 'lot', 'serial', 'expiry'] as const
export type TrackingPolicy = (typeof TRACKING_POLICIES)[number]

export interface ItemRow {
  id: string
  code: string
  name: string
  uomId: string
  kind: string
  tracking: TrackingPolicy
  active: boolean
  /** The usual storage place (G3): the record id of one location, '' when the item has none. */
  defaultLocationId: string
  externalRef: string
}

export type ItemSortKey = 'code' | 'name' | 'status'
export type SortDir = 'asc' | 'desc'
export const ITEMS_PAGE_SIZE = 25

function str(v: unknown): string {
  return typeof v === 'string' ? v : ''
}

export function toItemRow(r: EntityRecord): ItemRow {
  const f = r.field_values
  const t = str(f['tracking_policy'])
  return {
    id: r.record_id,
    code: str(f['code']),
    name: str(f['name']),
    uomId: str(f['base_uom_id']),
    kind: str(f['kind']),
    tracking: (TRACKING_POLICIES as readonly string[]).includes(t) ? (t as TrackingPolicy) : 'none',
    active: f['active'] !== false,
    defaultLocationId: str(f['default_location_id']),
    externalRef: [str(f['external_ref_system']), str(f['external_ref_id'])].filter(Boolean).join(' / '),
  }
}

export interface ItemFilters {
  q: string
  tracking: TrackingPolicy | ''
  showRetired: boolean
}

export function filterItems(rows: ItemRow[], f: ItemFilters): ItemRow[] {
  const q = f.q.trim().toLowerCase()
  return rows.filter(
    (r) =>
      (f.showRetired || r.active) &&
      (f.tracking === '' || r.tracking === f.tracking) &&
      (q === '' || r.code.toLowerCase().includes(q) || r.name.toLowerCase().includes(q)),
  )
}

const collator = new Intl.Collator(undefined, { numeric: true, sensitivity: 'base' })

export function sortItems(rows: ItemRow[], key: ItemSortKey, dir: SortDir): ItemRow[] {
  const sign = dir === 'asc' ? 1 : -1
  const val = (r: ItemRow): string => (key === 'status' ? (r.active ? '0' : '1') : r[key])
  return [...rows].sort((a, b) => sign * collator.compare(val(a), val(b)) || collator.compare(a.code, b.code))
}

export function pageCountOf(total: number): number {
  return Math.max(1, Math.ceil(total / ITEMS_PAGE_SIZE))
}

export function pageOf<T>(rows: T[], page: number): { rows: T[]; page: number; from: number; to: number } {
  const p = Math.min(Math.max(1, page), pageCountOf(rows.length))
  const start = (p - 1) * ITEMS_PAGE_SIZE
  const part = rows.slice(start, start + ITEMS_PAGE_SIZE)
  return { rows: part, page: p, from: rows.length === 0 ? 0 : start + 1, to: start + part.length }
}

/** The tag of a movement cause for its message id; anything unknown is `other`. */
export function causeKey(cause: string): 'receipt' | 'issue' | 'transfer' | 'count' | 'reversal' | 'other' {
  const c = cause.toLowerCase()
  if (c.includes('revers')) return 'reversal'
  if (c.includes('count')) return 'count'
  if (c.includes('transfer')) return 'transfer'
  if (c.includes('receipt') || c.includes('receive') || c.includes('opening')) return 'receipt'
  if (c.includes('issue') || c.includes('write_off') || c.includes('writeoff')) return 'issue'
  return 'other'
}

/** REQ-963: the create form of one item. Pure helpers: the empty form, the checks before sending, the body and
 *  the place of a server refusal. */
export const ITEM_KINDS = ['material', 'service'] as const

export interface ItemForm {
  code: string
  name: string
  uom: string
  kind: string
  tracking: string
  location: string
  density: string
  mass: string
  volume: string
}

export const EMPTY_ITEM_FORM: ItemForm = {
  code: '', name: '', uom: '', kind: 'material', tracking: 'none', location: '', density: '', mass: '', volume: '',
}

export type ItemFormField = 'code' | 'name' | 'uom' | 'density' | 'mass' | 'volume'
export type ItemFormErrors = Partial<Record<ItemFormField, 'required' | 'positive'>>

/** A canonical positive decimal (digits, one optional dot) greater than zero. */
export function isPositiveDecimal(v: string): boolean {
  const s = v.trim()
  return /^\d+(\.\d+)?$/.test(s) && /[1-9]/.test(s)
}

export function checkItemForm(f: ItemForm): ItemFormErrors {
  const e: ItemFormErrors = {}
  if (f.code.trim() === '') e.code = 'required'
  if (f.name.trim() === '') e.name = 'required'
  if (f.uom === '') e.uom = 'required'
  for (const [k, v] of [['density', f.density], ['mass', f.mass], ['volume', f.volume]] as const) {
    if (v.trim() !== '' && !isPositiveDecimal(v)) e[k] = 'positive'
  }
  return e
}

/** The body of the create route: optional keys only when they carry a value; tracking only when not `none`. */
export function itemBodyForCreate(f: ItemForm) {
  const body: Record<string, string> = { code: f.code.trim(), name: f.name.trim(), base_uom_id: f.uom, kind: f.kind }
  if (f.tracking !== '' && f.tracking !== 'none') body['tracking_policy'] = f.tracking
  if (f.location !== '') body['default_location_id'] = f.location
  if (f.density.trim() !== '') body['density_kg_per_l'] = f.density.trim()
  if (f.mass.trim() !== '') body['net_mass_kg'] = f.mass.trim()
  if (f.volume.trim() !== '') body['net_volume_l'] = f.volume.trim()
  return body
}

export interface ItemFormRefusal {
  /** The field the message sits under; absent: the banner at the top of the form. */
  field?: ItemFormField | 'location'
  messageId: string
}

const FIELD_OF_KEY: Record<string, ItemFormField | 'location'> = {
  code: 'code', name: 'name', base_uom_id: 'uom', default_location_id: 'location',
  density_kg_per_l: 'density', net_mass_kg: 'mass', net_volume_l: 'volume',
}

/** One text per refusal reason of REQ-962, and the field it is about. */
export function itemRefusal(info: { status?: number; reason?: string; field?: string }): ItemFormRefusal {
  const m = (id: string) => `catalog_items.items.form.error.${id}`
  if (info.status === 403) return { messageId: 'catalog_items.error.forbidden' }
  switch (info.reason) {
    case 'record_payload_invalid': return { field: 'code', messageId: m('codeTaken') }
    case 'uom_not_found': return { field: 'uom', messageId: m('uomNotFound') }
    case 'uom_inactive': return { field: 'uom', messageId: m('uomInactive') }
    case 'location_not_found': return { field: 'location', messageId: m('locationNotFound') }
    case 'location_inactive': return { field: 'location', messageId: m('locationInactive') }
    case 'field_invalid': return { field: info.field ? FIELD_OF_KEY[info.field] : undefined, messageId: m('fieldInvalid') }
    case 'field_not_allowed': return { messageId: 'catalog_items.error.field_not_allowed' }
    case 'idempotency_key_reuse': return { messageId: 'catalog_items.error.idempotency_key_reuse' }
    default: break
  }
  if (info.status === 404) return { messageId: m('notFound') }
  return { messageId: 'catalog_items.error.generic' }
}
