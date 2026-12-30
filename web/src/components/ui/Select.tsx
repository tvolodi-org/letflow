/** Select — native <select> inside Field (NOTES.md section 2). Long option text is cut with an
 *  ellipsis by components.css. Same props and states as Field.
 *
 *  The optional prop `emptyState` carries the empty state of a picker (REQ-959): a picker
 *  whose option list is empty draws the shared EmptyState of the kind `prerequisite` under
 *  the control - what is missing, why it is needed and the link to the screen that creates
 *  it. A picker without the prop draws exactly as before; the prop changes no behaviour of
 *  the picker itself. */
import React from 'react'
import { ChevronDown } from 'lucide-react'
import { EmptyState } from './EmptyState'
import { Field, type FieldProps } from './Field'

export interface SelectOption {
  value: string
  label: string
  disabled?: boolean
}

/** The empty state of a picker: the text (what is missing), the reason (why it is needed)
 *  and the link to the screen that creates the missing record. */
export interface PickerEmptyState {
  /** What is missing: the title of the empty state (the kind's own title when omitted). */
  text?: string
  /** Why the record is needed: the text of the empty state. */
  reason?: string
  /** The link to the screen that creates the missing record: the action of the empty state. */
  link?: React.ReactNode
}

export interface SelectProps extends Omit<FieldProps, 'children' | 'leadingIcon' | 'mono'> {
  options: SelectOption[]
  value: string
  onChange: (value: string) => void
  /** Shown as a first, empty-valued option. */
  placeholder?: string
  name?: string
  /** The empty state of the picker; drawn under the control when the option list is empty. */
  emptyState?: PickerEmptyState
  /** Test id of the `<select>` itself; `data-testid` stays on the field around it. */
  selectTestId?: string
}

export function Select(props: SelectProps): React.ReactElement {
  const { options, value, onChange, placeholder, name, emptyState, trailing, selectTestId, ...field } = props
  return (
    <>
      <Field
        {...field}
        trailing={
          <>
            <ChevronDown className="lf-icon lf-control__chev" aria-hidden="true" />
            {trailing !== undefined && trailing !== null && <span className="lf-trail">{trailing}</span>}
          </>
        }
      >
        <select name={name} data-testid={selectTestId} value={value} onChange={e => onChange(e.target.value)}>
          {placeholder !== undefined && <option value="" data-placeholder="">{placeholder}</option>}
          {options.map(o => (
            <option key={o.value} value={o.value} disabled={o.disabled}>
              {o.label}
            </option>
          ))}
        </select>
      </Field>
      {options.length === 0 && emptyState !== undefined && (
        <EmptyState
          kind="prerequisite"
          title={emptyState.text}
          text={emptyState.reason}
          action={emptyState.link}
          data-testid="select-empty-state"
        />
      )}
    </>
  )
}
