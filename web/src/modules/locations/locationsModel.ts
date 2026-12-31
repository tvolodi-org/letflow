/** Pure helpers of the locations screens (GH 3607 / REQ-671): the trees, move targets, error mapping.
 *  The pickers of the module are the shared search-and-choose field of REQ-964 (REQ-969): their options
 *  carry the name and the code APART, and a place carries its parents on the second line of its row. */
import type { ReactNode } from 'react'
import type { RefPickerOption } from '@/components/ui/RefPicker'
import type { TreeNode } from '@/components/ui/TreeView'
import { parentsOf } from '@/lib/entities/pickerOptions'
import type { EntityRecord } from '@/types/api'
import type { FrozenLocation } from './locations.api'

export const LOCATION_NODE = 'location_node'
export const LINK = 'location_org_unit_link'
export const ORG_UNIT = 'org_unit'

export const LOCATION_TYPES = ['receiving', 'pick', 'ship', 'reject', 'quarantine', 'custody', 'outdoor'] as const

/** Every `reason` the locations routes can answer (router.ex, tree.ex). Each has a message. */
export const LOCATION_REASONS = [
  'field_invalid',
  'field_not_allowed',
  'record_payload_invalid',
  'cycle',
  'has_active_descendants',
  'parent_inactive',
  'unit_inactive',
  'location_inactive',
  'idempotency_key_reuse',
  'request_refused',
] as const

export type LocationReason = (typeof LOCATION_REASONS)[number]

export function textOf(record: EntityRecord, key: string): string {
  const v = record.field_values[key]
  return typeof v === 'string' ? v : ''
}

export function isActive(record: EntityRecord): boolean {
  return record.field_values['active'] !== false
}

export interface TreeRow {
  record: EntityRecord
  depth: number
}

/** Rows in display order: roots first (by code), each followed by its children. A row whose parent is not in the
 *  loaded set is shown as a root. `parentKey` is the field holding the parent id. Cycle-safe. */
export function buildTree(rows: EntityRecord[], parentKey: string): TreeRow[] {
  const ids = new Set(rows.map((r) => r.record_id))
  const byCode = (a: EntityRecord, b: EntityRecord) => textOf(a, 'code').localeCompare(textOf(b, 'code'))
  const children = new Map<string, EntityRecord[]>()
  const roots: EntityRecord[] = []
  for (const row of rows) {
    const parent = textOf(row, parentKey)
    if (parent !== '' && ids.has(parent) && parent !== row.record_id) {
      children.set(parent, [...(children.get(parent) ?? []), row])
    } else {
      roots.push(row)
    }
  }
  const out: TreeRow[] = []
  const seen = new Set<string>()
  const walk = (row: EntityRecord, depth: number) => {
    if (seen.has(row.record_id)) return
    seen.add(row.record_id)
    out.push({ record: row, depth })
    for (const child of (children.get(row.record_id) ?? []).sort(byCode)) walk(child, depth + 1)
  }
  for (const root of roots.sort(byCode)) walk(root, 0)
  return out
}

/** The rows of `buildTree` as nested TreeView nodes (name, code, retired flag). `metaOf` gives the note of a row
 *  (REQ-766: the Frozen mark of a place a count holds). */
export function toTreeNodes(
  rows: EntityRecord[],
  parentKey = 'parent_id',
  metaOf?: (record: EntityRecord) => ReactNode,
): TreeNode[] {
  const roots: TreeNode[] = []
  const stack: TreeNode[] = []
  for (const { record, depth } of buildTree(rows, parentKey)) {
    const node: TreeNode = {
      id: record.record_id,
      name: textOf(record, 'name') || textOf(record, 'code'),
      code: textOf(record, 'code'),
      retired: !isActive(record),
    }
    const meta = metaOf?.(record)
    if (meta !== undefined) node.meta = meta
    stack.length = depth
    const parent = stack[depth - 1]
    if (parent) parent.children = [...(parent.children ?? []), node]
    else roots.push(node)
    stack[depth] = node
  }
  return roots
}

/** REQ-766: the end of a freeze as an instant (ms since the epoch). NaN for a value that is not a time. */
export function freezeEndMs(row: FrozenLocation): number {
  return Date.parse(row.freeze_until)
}

/** The freezes that are still in force at `now` (the end time is in the future). */
export function activeFreezes(rows: FrozenLocation[], now: number): FrozenLocation[] {
  return rows.filter((row) => {
    const end = freezeEndMs(row)
    return Number.isFinite(end) && end > now
  })
}

/** The freezes of the frozen list by place id. A place that several counts hold keeps every row: the tree
 *  shows the soonest end, the detail one sentence per count. */
export function freezesByPlace(rows: FrozenLocation[]): Map<string, FrozenLocation[]> {
  const out = new Map<string, FrozenLocation[]>()
  for (const row of rows) out.set(row.location_id, [...(out.get(row.location_id) ?? []), row])
  return out
}

/** The freeze of a place that ends first (the soonest lift); a tie is the lower count number. Null when the
 *  place is not frozen. The rows are the freezes still in force (see `activeFreezes/2`). */
export function soonestFreeze(rows: FrozenLocation[]): FrozenLocation | null {
  const soonest = [...rows].sort(
    (a, b) => freezeEndMs(a) - freezeEndMs(b) || a.count_number.localeCompare(b.count_number),
  )
  return soonest[0] ?? null
}

/** Names of the ancestors of a node, root first, joined by " / " (empty for a root). */
export function pathOf(rows: EntityRecord[], id: string, parentKey = 'parent_id'): string {
  const byId = new Map(rows.map((r) => [r.record_id, r]))
  const names: string[] = []
  const seen = new Set([id])
  let current = byId.get(textOf(byId.get(id) ?? ({ field_values: {} } as EntityRecord), parentKey))
  while (current && !seen.has(current.record_id)) {
    seen.add(current.record_id)
    names.unshift(textOf(current, 'name') || textOf(current, 'code'))
    current = byId.get(textOf(current, parentKey))
  }
  return names.join(' / ')
}

export function descendantIds(rows: EntityRecord[], id: string, parentKey = 'parent_id'): Set<string> {
  const out = new Set<string>()
  const stack = [id]
  while (stack.length > 0) {
    const current = stack.pop() as string
    for (const row of rows) {
      if (textOf(row, parentKey) === current && !out.has(row.record_id)) {
        out.add(row.record_id)
        stack.push(row.record_id)
      }
    }
  }
  return out
}

/** The nodes a node may be moved under: active rows except itself and its descendants. */
export function moveTargets(rows: EntityRecord[], id: string): EntityRecord[] {
  const blocked = descendantIds(rows, id)
  return rows.filter((r) => isActive(r) && r.record_id !== id && !blocked.has(r.record_id))
}

/** The distinct, non-empty node kinds used in the loaded nodes, sorted. */
export function kindSuggestions(rows: EntityRecord[]): string[] {
  return [...new Set(rows.map((r) => textOf(r, 'node_kind')).filter((k) => k !== ''))].sort()
}

/** A record as an option of the shared picker: the name and the code apart (the picker draws them in
 *  the order of the kind of the record; a place shows the name first, a department the code first). */
export function recordOption(record: EntityRecord): RefPickerOption {
  const code = textOf(record, 'code')
  return { value: record.record_id, name: textOf(record, 'name') || code, code: code || undefined }
}

/** The places as options of the shared picker, in tree order (the roots first, each followed by its
 *  children), each with its parents on the second line of its row. The retired places are left out:
 *  a place under a retired parent is not offered. */
export function placeOptions(rows: EntityRecord[], all: EntityRecord[] = rows): RefPickerOption[] {
  const parents = parentsOf('location_node', all)
  return buildTree(rows, 'parent_id')
    .filter(({ record }) => isActive(record))
    .map(({ record }) => ({ ...recordOption(record), parents: parents(record.record_id) }))
}

/** The departments as options of the shared picker, in tree order, each with its parents on the second
 *  line of its row. */
export function unitOptions(rows: EntityRecord[], all: EntityRecord[] = rows): RefPickerOption[] {
  const parents = parentsOf('org_unit', all)
  return buildTree(rows, 'parent')
    .filter(({ record }) => isActive(record))
    .map(({ record }) => ({ ...recordOption(record), parents: parents(record.record_id) }))
}

/** The places a place may be moved under: the active ones except itself and its descendants, as options
 *  of the shared picker. The list stays flat (a move target is not a tree of its own), so a row of it
 *  carries no parents line. */
export function moveTargetOptions(rows: EntityRecord[], id: string): RefPickerOption[] {
  return moveTargets(rows, id).map(recordOption)
}

export interface LocationsErrorInfo {
  status?: number
  reason?: string
  field?: string
  fields?: string[]
}

/** Reads the RFC 9457 body the client keeps in `ApiError.details`. */
export function reasonOf(err: unknown): LocationsErrorInfo {
  const e = err as { status?: unknown; details?: Record<string, unknown> } | null | undefined
  const info: LocationsErrorInfo = {}
  if (e && typeof e === 'object') {
    if (typeof e.status === 'number') info.status = e.status
    const d = e.details
    if (d && typeof d === 'object') {
      if (typeof d['reason'] === 'string') info.reason = d['reason']
      if (typeof d['field'] === 'string') info.field = d['field']
      if (Array.isArray(d['fields'])) info.fields = d['fields'].filter((f): f is string => typeof f === 'string')
    }
  }
  return info
}

function isReason(value: string | undefined): value is LocationReason {
  return value !== undefined && (LOCATION_REASONS as readonly string[]).includes(value)
}

/** The message id for an error of a write call. `ctx.link`: the request was a link or unlink; the router answers
 *  unit, location and link not found alike as a plain 404 (INV-5), so the text names all three. */
export function errorMessageId(err: unknown, ctx: { link?: boolean } = {}): string {
  const info = reasonOf(err)
  if (info.status === 403) return 'locations.error.forbidden'
  if (info.status === 404) return ctx.link ? 'locations.error.link_not_found' : 'locations.error.notFound'
  if (info.status === 409 || info.reason === 'idempotency_key_reuse') return 'locations.error.idempotency_key_reuse'
  if (isReason(info.reason)) return `locations.error.${info.reason}`
  if (info.status === 422 && info.reason !== undefined) return 'locations.error.unknown'
  return 'locations.error.generic'
}
