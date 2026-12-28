/** FormErrorSummary — REQ-961: the summary of a long form.
 *
 *  A form of more than five fields shows at its top the list of the wrong fields (design rule 23 of the
 *  platform notes): one entry per field, each entry moving the focus to the control of ITS field. The
 *  control is found by its name attribute inside the form element (every control of a form carries the
 *  name of its field), and the entry carries the id of that control as its href.
 *
 *  The count of the fields of the form is the number of the fields the FORM declares (the list of
 *  web/src/components/ui/formRequired.ts::useFormRequired); the shared Field does not count.
 */
import React, { useEffect, useRef, useState, type RefObject } from 'react'
import { controlOf } from './formRequired'

export interface FormErrorSummaryProps {
  /** The title of the summary: the count of the wrong fields stands in it. */
  title: string
  /** The wrong fields: one entry per field. */
  errors: { name: string; text: string }[]
  /** The form the summary belongs to: the control of a field is found by its name inside it. */
  formRef?: RefObject<HTMLFormElement>
}

export function FormErrorSummary(props: FormErrorSummaryProps): React.ReactElement | null {
  // The id of a control is known only after the form is mounted, so the entries read it in an effect.
  const ids = useRef<Record<string, string>>({})
  const [, redraw] = useState(0)
  const names = props.errors.map((e) => e.name).join(',')
  useEffect(() => {
    const form = props.formRef?.current ?? null
    const next: Record<string, string> = {}
    for (const error of props.errors) {
      const control = controlOf(form, error.name)
      if (control) next[error.name] = control.id
    }
    ids.current = next
    redraw((n) => n + 1)
    // the names of the wrong fields are the dependency: the list itself is a new array on every render
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [names, props.formRef])
  if (props.errors.length === 0) return null
  return (
    <div className="lf-form-summary" role="alert" data-testid="form-error-summary">
      <p className="lf-form-summary__title">{props.title}</p>
      <ul className="lf-form-summary__list">
        {props.errors.map((error) => {
          return (
            <li key={error.name} className="lf-form-summary__item">
              <a
                href={`#${ids.current[error.name] ?? ''}`}
                onClick={(event) => {
                  event.preventDefault()
                  controlOf(props.formRef?.current ?? null, error.name)?.focus()
                }}
              >
                {error.text}
              </a>
            </li>
          )
        })}
      </ul>
    </div>
  )
}
