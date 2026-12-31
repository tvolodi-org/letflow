/** LineRecordCell — REQ-970. The cell of a line grid that holds a record (a place, a person, a department): the
 *  shared search-and-choose picker with the attributes of a grid cell. `none` is the word of the empty choice of a
 *  cell that may hold nothing; a cell without it is required (no empty choice, no cross). */
import { RefPicker, type RefPickerDisplay, type RefPickerOption } from '@/components/ui/RefPicker'
import type { LeCellCtx } from '@/components/ui/lines/types'

export function LineRecordCell<L>(props: {
  ctx: LeCellCtx<L>
  testId: string
  label: string
  value: string
  onChange: (value: string) => void
  options: RefPickerOption[]
  display?: RefPickerDisplay
  none?: string
  placeholder?: string
}) {
  const { ctx, none } = props
  return (
    <RefPicker
      data-testid={`${props.testId}-${ctx.id}`}
      id={ctx.id}
      invalid={ctx.invalid}
      describedBy={ctx.describedBy}
      onBlur={ctx.onBlur}
      pickOnEnter={false}
      label={props.label}
      hideLabel
      value={props.value}
      onChange={(v) => props.onChange(v ?? '')}
      options={none === undefined ? props.options : [{ value: '', name: none }, ...props.options]}
      display={props.display}
      required={none === undefined}
      placeholder={props.placeholder}
    />
  )
}
