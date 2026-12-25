/** DateFormField — a date or a date-time of a react-hook-form form, typed in the shared field.
 *
 *  Platform design rule 10 (letflow-design/platform/NOTES.md "Date and time"): a date or a time is
 *  never the browser's own input — it shows `mm/dd/yyyy` on a ru screen (GUI audit F23). The shared
 *  field (`lf-date`, `lf-datetime`) takes the value in the format of the UI language
 *  (`DD-MM-YYYY` in ru, kk and uz) and gives the form the string it has always held:
 *  `YYYY-MM-DD` for a date, `YYYY-MM-DDTHH:mm` for a date-time.
 *
 *  The field is wired to the form through `Controller`, so the form state keeps that string and the
 *  form's own check (required, the Zod schema of a dynamic form) refuses a value that is not typed
 *  yet: a half-typed date reports `''` and the field shows its own reason under the control.
 */

import { Controller, type Control, type FieldValues } from 'react-hook-form'
import type { ReactElement } from 'react'
import { DateField, DateTimeField } from '@/components/ui/DateField'

/** `date` is a day (`YYYY-MM-DD`), `date-time` is a day and a time (`YYYY-MM-DDTHH:mm`). */
export type DateFormFieldKind = 'date' | 'date-time'

export interface DateFormFieldProps {
  /** The form this field belongs to. */
  control: Control<FieldValues>
  /** The name of the field in the form. */
  name: string
  /** The label of the field (the shared field renders it). */
  label: string
  kind: DateFormFieldKind
  /** The field is required: the control says so and the form refuses an empty value. */
  required?: boolean
  /** The error of the form (the server's own text or the client's own check): the field shows it. */
  error?: string
  /** The id of the hint the screen renders next to the field. */
  describedBy?: string
  /** Show the reason of a value that is not typed yet at once (a failed save). */
  showErrors?: boolean
  disabled?: boolean
  readOnly?: boolean
  /** The id of the control — the name of the field, so a label of the screen keeps pointing at it. */
  id?: string
  'data-testid'?: string
}

export function DateFormField(props: DateFormFieldProps): ReactElement {
  return (
    <Controller
      control={props.control}
      name={props.name}
      // An untouched field holds an empty string, as the native input of a form did.
      defaultValue=""
      rules={props.required ? { required: true } : undefined}
      render={({ field, fieldState }) => {
        const value = typeof field.value === 'string' ? field.value : ''
        const error =
          props.error ?? (typeof fieldState.error?.message === 'string' ? fieldState.error.message : undefined)
        if (props.kind === 'date-time') {
          return (
            <DateTimeField
              id={props.id ?? props.name}
              label={props.label}
              value={value}
              onChange={(next) => field.onChange(next)}
              error={error}
              describedBy={props.describedBy}
              showErrors={props.showErrors}
              disabled={props.disabled}
              readOnly={props.readOnly}
              required={props.required}
              data-testid={props['data-testid']}
            />
          )
        }
        return (
          <DateField
            id={props.id ?? props.name}
            label={props.label}
            value={value}
            onChange={(next) => field.onChange(next)}
            error={error}
            describedBy={props.describedBy}
            showErrors={props.showErrors}
            disabled={props.disabled}
            readOnly={props.readOnly}
            required={props.required}
            data-testid={props['data-testid']}
          />
        )
      }}
    />
  )
}
