/** formRequired — REQ-961: the rule of a required field, in ONE helper of the form.
 *
 *  The shared Field (web/src/components/ui/Field.tsx) keeps the small things that belong to one field:
 *  the mark `*`, the word of the required state for the speech reader, the aria-required of the control
 *  and the slot of the error. It knows nothing of the form.
 *
 *  The things that belong to the form live here: the list of the fields the form declares (the name,
 *  the label and whether the server refuses the record without it) and the three questions of the rule
 *  (design rule 23 of the platform notes):
 *
 *    - which of the fields are missing a value,
 *    - which of them is the first wrong field (the one that gets the focus),
 *    - how many fields the form declares (the count of the summary of a long form).
 *
 *  The word 'optional' belongs to the form as well: an optional field carries it exactly when the form
 *  holds more required fields than optional ones ("a form where most fields are required"). A required
 *  field never carries it.
 */
import { useState, type RefObject } from 'react'
import type { EntitiesUiLocale } from '@/i18n/entitiesMessages'
import { useFormMessages } from './formMessages'

/** One field of a form: its name (the name attribute of its control), its label (in the language of the
 *  person) and whether the server refuses the record without it.
 *
 *  `maxLength` is the length the control itself limits (the same number the input carries). When the field
 *  declares it, the error of a missing value says what is allowed ("enter 1 to 200 characters") instead of
 *  "enter a value" (T-5435): the limit comes from the rule that refused, not from a second list. */
export interface RequiredField {
  name: string
  label: string
  required: boolean
  maxLength?: number
}

/** The answers of the rule of a required field. */
export interface FormRequired {
  /** The fields the form declares. */
  fields: RequiredField[]
  /** The count of the fields the form declares (the count of the summary). */
  count: number
  /** The count of the required fields of the form. */
  requiredCount: number
  /** The count of the optional fields of the form. */
  optionalCount: number
  /** True when the form holds more required fields than optional ones. */
  mostRequired: boolean
  /** The required fields that hold no value, in the order of the list. */
  missing: RequiredField[]
  /** The first wrong field: the one that gets the focus. */
  firstWrong: RequiredField | undefined
  /** True when this field carries the word 'optional' (the form holds more required than optional fields). */
  optionalFor: (name: string) => boolean
  /** True after a press on Save that found a wrong field: the error of that field is drawn. */
  attempted: boolean
  /** The error of a field: the named reason of a missing value, or the reason the server gave. */
  errorFor: (name: string, serverReason?: string) => string | undefined
  /** The press on Save: false when a required field holds no value (the focus moved to the first one). */
  check: () => boolean
}

/** The control of a field: it is found by its name attribute inside the form element. Every control of a
 *  form carries the name of its field, so the name is what finds it. */
export function controlOf(form: HTMLFormElement | null, name: string): HTMLElement | null {
  const el = form?.elements.namedItem(name)
  return el instanceof HTMLElement ? el : null
}

/** The error of a field: the label of the field in front of the reason (one template for every form, so
 *  that no field needs a string of its own). */
export function fieldErrorText(label: string, reason: string): string {
  return `${label}: ${reason}`
}

/** The rule of a required field, for one form.
 *
 *  `fields` is the list of the fields the form declares, `values` the values they hold (by name). The
 *  form passes the ref of its own form element, so the focus can move to the control of a field and the
 *  summary can name it. */
export function useFormRequired(
  fields: readonly RequiredField[],
  values: Record<string, string>,
  formRef?: RefObject<HTMLFormElement>,
  locale?: EntitiesUiLocale,
): FormRequired {
  const [attempted, setAttempted] = useState(false)
  const msgs = useFormMessages(locale)

  const list: RequiredField[] = [...fields]
  const requiredCount = list.filter((f) => f.required).length
  const optionalCount = list.length - requiredCount
  const missing = list.filter((f) => f.required && (values[f.name] ?? '').trim() === '')
  const mostRequired = requiredCount > optionalCount

  const fieldOf = (name: string) => list.find((f) => f.name === name)

  /** The reason of a missing value: the limit of the field, when the field declares one, so the error says
   *  what is allowed (T-5435). */
  const requiredReason = (field: RequiredField): string =>
    field.maxLength !== undefined
      ? msgs.requiredReasonLimit.replace('{max}', String(field.maxLength))
      : msgs.requiredReason

  const errorFor = (name: string, serverReason?: string): string | undefined => {
    const field = fieldOf(name)
    if (!field) return serverReason
    if (attempted && missing.some((f) => f.name === name)) {
      return fieldErrorText(field.label, requiredReason(field))
    }
    if (serverReason !== undefined && serverReason !== '') {
      return fieldErrorText(field.label, serverReason)
    }
    return undefined
  }

  const check = (): boolean => {
    if (missing.length === 0) return true
    setAttempted(true)
    const first = missing[0]
    controlOf(formRef?.current ?? null, first.name)?.focus()
    return false
  }

  return {
    fields: list,
    count: list.length,
    requiredCount,
    optionalCount,
    mostRequired,
    missing,
    firstWrong: missing[0],
    optionalFor: (name) => {
      const field = fieldOf(name)
      return field !== undefined && !field.required && mostRequired
    },
    attempted,
    errorFor,
    check,
  }
}
