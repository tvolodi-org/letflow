/** Field — label + control + hint/error (NOTES.md section 2; markup of style-guide "lf-field").
 *
 *  children: one input/select/textarea element. Field gives it `id`, `aria-invalid`,
 *  `aria-describedby`, `readOnly` and `disabled` (a child's own props win for id).
 *  width s/m/l sets the field width; omitted = fills the row.
 *  `group`: the child is a group of controls (a photo picker, a date+time pair) and not one
 *  control: the label names the group (`aria-labelledby`, the markup of DateTimeField) and the
 *  group keeps its own chrome, so no control box is drawn around it.
 */
import React, { useId } from 'react'
import { AlertCircle } from 'lucide-react'
import type { EntitiesUiLocale } from '@/i18n/entitiesMessages'
import { useFormMessages } from './formMessages'

export interface FieldProps {
  label: string
  hint?: string
  /** The value cannot be changed after saving: says so under the control, before and after saving. */
  permanent?: boolean
  error?: string
  optional?: boolean
  /** The server refuses the record without this field (REQ-961): the label carries the mark `*` and the
   *  control carries aria-required. The prop is opt-in: a field that does not pass it draws no mark. */
  required?: boolean
  width?: 's' | 'm' | 'l'
  readOnly?: boolean
  disabled?: boolean
  leadingIcon?: React.ReactNode
  mono?: boolean
  /** Hide the label visually (it stays in the accessibility tree). */
  hideLabel?: boolean
  /** Extra node after the control inside the box (used by Select for its chevron). */
  trailing?: React.ReactNode
  locale?: EntitiesUiLocale
  /** The child is a group of controls, not one control: the label names the group. */
  group?: boolean
  'data-testid'?: string
  children: React.ReactElement
}

export function Field(props: FieldProps): React.ReactElement {
  const { label, hint, permanent, error, optional, required, width, readOnly, disabled, leadingIcon, mono, hideLabel, trailing, children } = props
  const group = props.group ?? false
  const msgs = useFormMessages(props.locale)
  const autoId = useId()
  const childProps = children.props as { id?: string; 'aria-describedby'?: string; 'aria-invalid'?: boolean }
  const id = childProps.id ?? autoId
  const labelId = `${id}-label`
  const hintId = `${id}-hint`
  const errorId = `${id}-error`
  const describedBy = [childProps['aria-describedby'], error ? errorId : hint || permanent ? hintId : undefined]
    .filter(Boolean)
    .join(' ')

  const fieldClasses = ['lf-field']
  if (width) fieldClasses.push(`lf-field--${width}`)
  if (error) fieldClasses.push('lf-field--error')
  const controlClasses = ['lf-control']
  if (readOnly) controlClasses.push('lf-control--readonly')
  if (mono) controlClasses.push('lf-control--mono')

  const control = React.cloneElement(children, {
    id,
    'aria-invalid': error ? true : childProps['aria-invalid'],
    'aria-describedby': describedBy || undefined,
    ...(required ? { 'aria-required': true } : {}),
    ...(group ? { role: 'group', 'aria-labelledby': labelId } : {}),
    ...(readOnly ? { readOnly: true } : {}),
    ...(disabled ? { disabled: true } : {}),
  } as Record<string, unknown>)

  // The label of a required field carries the mark `*` (the eye sees the star) and, beside it, the word
  // of the required state for the speech reader alone ("Code, required" while the page shows "Code *").
  // A field that is not required carries neither (the prop is opt-in, so the other forms keep their markup).
  const labelContent = (
    <>
      {label}
      {required && (
        <>
          {' '}
          <span className="lf-label__req" aria-hidden="true">*</span>
          <span className="sr-only">{msgs.required}</span>
        </>
      )}
      {optional && (
        <>
          {' '}
          <span className="lf-label__opt">{msgs.optional}</span>
        </>
      )}
    </>
  )

  return (
    <div className={fieldClasses.join(' ')} data-testid={props['data-testid']}>
      {group ? (
        <span className={hideLabel ? 'lf-label sr-only' : 'lf-label'} id={labelId}>
          {labelContent}
        </span>
      ) : (
        <label className={hideLabel ? 'lf-label sr-only' : 'lf-label'} htmlFor={id}>
          {labelContent}
        </label>
      )}
      {group ? (
        control
      ) : (
        <div className={controlClasses.join(' ')} aria-disabled={disabled ? 'true' : undefined}>
          {leadingIcon && <span className="lf-control__lead">{leadingIcon}</span>}
          {control}
          {trailing}
        </div>
      )}
      {error ? (
        <span className="lf-error" id={errorId}>
          <AlertCircle className="lf-icon" aria-hidden="true" />
          {error}
        </span>
      ) : hint || permanent ? (
        // The permanent note and the hint of the field are two texts: they stand on two lines, so the
        // reader gets two sentences and not one run-on ("Cannot be changed after saving A department is
        // required: pick one."). The space between them keeps the description of the control one text.
        <span className="lf-hint" id={hintId}>
          {permanent ? (
            <>
              {msgs.permanent}
              {hint ? (
                <>
                  <br /> {hint}
                </>
              ) : null}
            </>
          ) : (
            hint
          )}
        </span>
      ) : null}
    </div>
  )
}
