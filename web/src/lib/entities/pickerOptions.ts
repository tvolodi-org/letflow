/** pickerOptions — the one loader of the filter and document-form pickers (stock and assets). It reads every page up to
 *  the cap of fetchAllRecords, so record 201+ can be chosen, and carries `truncated` on the array when the cap cut the
 *  list, so a screen can say that the picker is partial (T-1804). */
import type { EntityQueryFilterClause, EntityRecord } from '@/types/api'
import { labelOfRecord, partsOfRecord, type ReferenceType } from '@/lib/references/referenceLabel'
import { fetchAllRecords } from './fetchAllRecords'

export interface PickerOption {
  value: string
  /** The joined label of today ("code - title"). The families that have not been migrated to the shared
   *  picker yet read it; the stock family draws `name` and `code` apart (REQ-965). */
  label: string
  /** The translated name of the record, apart from its code (REQ-965): a picker draws the two in the order
   *  of rule 17 of the design system. Empty for a type that has no name at all (a lot). The loader always
   *  sets it; the type keeps it optional because the families that have not been migrated yet build an
   *  option of their own (the assets family reads the label, not the name). */
  name?: string
  /** The code of the record, when it has one. */
  code?: string
  /** The names of the ancestors of a record in a tree, root first, joined by " / " (the second line of the
   *  shared picker). Absent for a root and for a type that is no tree. */
  parents?: string
  /** The record's field_values (the document form reads the item's base_uom_id from it). */
  fields?: Record<string, unknown>
}

/** The field that holds the parent record of a type that is a tree. */
const PARENT_FIELD: Partial<Record<ReferenceType, string>> = { org_unit: 'parent', location_node: 'parent_id' }

/** The parents of each record, built once from the rows the loader has read: a parent that is not among them
 *  (retired, cut by the cap, left out by the filter) ends the line. */
export function parentsOf(type: ReferenceType, rows: EntityRecord[]): (id: string) => string | undefined {
  const key = PARENT_FIELD[type]
  const byId = new Map(rows.map((r) => [r.record_id, r]))
  const up = (r: EntityRecord) => (key ? byId.get(String(r.field_values?.[key] ?? '')) : undefined)
  return (id) => {
    const names: string[] = []
    const seen = new Set([id])
    const start = byId.get(id)
    for (let node = start && up(start); node && !seen.has(node.record_id); node = up(node)) {
      seen.add(node.record_id)
      const { name, code } = partsOfRecord(type, node)
      names.unshift(name || code)
    }
    return names.length > 0 ? names.join(' / ') : undefined
  }
}

/** The options; `truncated` is true when the page cap was reached with more records on the server. */
export type PickerOptions = PickerOption[] & { truncated?: boolean }

export async function loadPickerOptions(type: ReferenceType, extra: EntityQueryFilterClause[]): Promise<PickerOptions> {
  // No sort: pickers have always been served in the server's default order.
  const rows = await fetchAllRecords(
    type,
    [{ field: 'active', op: 'eq', value: true }, { field: 'deleted', op: 'eq', value: false }, ...extra],
    null,
  )
  const parents = parentsOf(type, rows)
  const out: PickerOptions = rows.map((r) => {
    const label = labelOfRecord(type, r) ?? ''
    const { name, code } = partsOfRecord(type, r)
    return {
      value: r.record_id,
      label,
      // A record with neither a name nor a code keeps the label of today as its name: the picker shows
      // something. A record with a code and no name (a lot) keeps the name empty and the code alone.
      name: name || (code === '' ? label : ''),
      code: code === '' ? undefined : code,
      parents: parents(r.record_id),
      fields: r.field_values,
    }
  })
  if (rows.truncated) out.truncated = true
  return out
}

/** True when any of the lists was cut at the cap. */
export function anyPickerTruncated(...lists: (PickerOption[] | undefined)[]): boolean {
  return lists.some((l) => (l as PickerOptions | undefined)?.truncated === true)
}
