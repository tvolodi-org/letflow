/** procurementPickers — REQ-970 slice E. The options of the shared search-and-choose picker
 *  (web/src/components/ui/RefPicker.tsx) for the purchase request form.
 *
 *  The two lists of the form are read by the loader of the product
 *  (web/src/lib/entities/pickerOptions.ts::loadPickerOptions), so the name and the code of a record
 *  travel apart already (REQ-965) and the parents of a unit in a tree come with the row.
 *
 *  The display of each kind (rule 17 of the design system):
 *  - the DEPARTMENT is `CODE – Title`: the org unit codes are what people type and search by, and the
 *    families before this one show the org unit the same way (REQ-965, REQ-966, REQ-969);
 *  - the UNIT OF MEASURE is the name first and the code small, and the code alone when the record has
 *    no name (the unit of measure is the one kind whose name is often empty).
 *
 *  Never an id: the value of a field stays the id of the record, but the person reads the name and the
 *  code. */
import type { RefPickerDisplay, RefPickerOption } from '@/components/ui/RefPicker'
import type { PickerOption } from '@/lib/entities/pickerOptions'

/** The display of the department picker: the code first, the name after it. */
export const DEPARTMENT_DISPLAY: RefPickerDisplay = 'codeName'
/** The display of the unit of measure picker: the name first, the code small after it. */
export const UNIT_DISPLAY: RefPickerDisplay = 'name'

/** The options of the shared picker: the name and the code apart, the parents of a unit in a tree with
 *  the row (the small second line of the list). */
export const refOptions = (options: readonly PickerOption[]): RefPickerOption[] =>
  options.map((o) => ({ value: o.value, name: o.name ?? '', code: o.code, parents: o.parents }))
