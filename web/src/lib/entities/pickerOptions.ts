/** pickerOptions — the one loader of the filter and document-form pickers (stock and assets). It reads every page up to
 *  the cap of fetchAllRecords, so record 201+ can be chosen, and carries `truncated` on the array when the cap cut the
 *  list, so a screen can say that the picker is partial (T-1804). */
import type { EntityQueryFilterClause } from '@/types/api'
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
  /** The record's field_values (the document form reads the item's base_uom_id from it). */
  fields?: Record<string, unknown>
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
