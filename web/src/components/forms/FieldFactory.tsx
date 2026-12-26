/** Field factory: JSON Schema field → React form component (TK-UI-03 / GRD-UI-07)
 *
 *  Renders label, input(s), and a hint/error node per field. Each input
 *  carries the ARIA attribute set:
 *    aria-required        — set when the field is required (omitted otherwise)
 *    aria-describedby     — space-separated list of hint node ids
 *    aria-invalid="true"  — set when errorMessage is non-null
 *    aria-errormessage    — id of the error node (when invalid)
 *
 *  A date or a date-time is NOT a native input: it is the shared field
 *  (`DateFormField`), which types the value in the format of the UI language
 *  (platform design rule 10). That field renders its own label and its own
 *  error node, so the wrapper below skips both for it and keeps the hint.
 *
 *  Custom field types registered via fieldRegistry (CMP-UI-05) are routed
 *  here; unknown types fall through to the built-in switch below.
 */

import type { ReactNode, CSSProperties } from 'react'
import type { Control, FieldValues, UseFormRegisterReturn } from 'react-hook-form'
import type { TaskFormField } from '@/types/forms'
import { fieldRegistry, type FieldTypeRenderer } from './fieldRegistry'
import { DateFormField, type DateFormFieldKind } from './DateFormField'
import { getUiLocale } from '@/i18n/uiLocaleStore'
import { fieldFactoryMessages } from './fieldFactoryMessages'
import { hintId, errorId, joinHintIds } from './ariaHints'

export function renderFormField(
  fieldName: string,
  fieldDef: TaskFormField,
  _value: unknown,
  _watchValue: unknown,
  register: UseFormRegisterReturn,
  errorMessage: string | undefined,
  /** The form the field belongs to: the shared date field is wired to it (its value and its check). */
  control: Control<FieldValues>,
): ReactNode {
  const fieldType = fieldDef.type || 'string'
  const isRequired = Boolean(fieldDef.required)
  const title = fieldDef.title || fieldName
  const description = fieldDef.description
  const placeholder = fieldDef.placeholder || `Enter ${title.toLowerCase()}`

  // A date or a date-time goes to the shared field; every other type keeps its own input.
  const isPlainString = fieldType === 'string' && !fieldDef.widget && !fieldDef.enum
  const dateKind: DateFormFieldKind | undefined =
    fieldType === 'date'
      ? 'date'
      : isPlainString && fieldDef.format === 'date'
        ? 'date'
        : isPlainString && fieldDef.format === 'date-time'
          ? 'date-time'
          : undefined

  const commonStyles: CSSProperties = {
    width: '100%',
    padding: '.5rem .75rem',
    border: '1px solid var(--color-neutral-400)',
    borderRadius: '4px',
    fontSize: '.9rem',
    fontFamily: 'inherit',
    boxSizing: 'border-box',
  }

  const errorStyles: CSSProperties = errorMessage ? { borderColor: 'var(--border-error)' } : {}

  const ariaRequired = isRequired
  const ariaInvalid = Boolean(errorMessage)
  const ariaDescribedBy = joinHintIds([description ? hintId(fieldName) : null])
  const ariaErrorMessage = ariaInvalid ? errorId(fieldName) : undefined

  // The hint of the field. It sits above the input of a plain field and below the shared date field
  // (whose own label comes first).
  const descriptionNode = description ? (
    <p
      id={hintId(fieldName)}
      style={{ margin: '0.25rem 0 0.5rem 0', fontSize: '.85rem', color: 'var(--text-secondary)' }}
    >
      {description}
    </p>
  ) : null

  // ── Registry routing (CMP-UI-05 / REQ-284) ──────────────────────────────────
  // Keyed by the closed x-ui.widget name (REQ-284 §3), not the JSON-Schema
  // type: `fieldType` above still drives every built-in-switch branch below,
  // untouched by an unrecognised or absent xUiWidget (AC4).
  const renderer: FieldTypeRenderer | undefined = fieldRegistry.get(fieldDef.xUiWidget ?? '')
  if (renderer) {
    const element = renderer.renderInput({
      fieldName,
      fieldDef,
      register,
      ariaDescribedBy,
      ariaErrorMessage,
      ariaRequired,
    })
    return (
      <div style={{ marginBottom: '1rem' }}>
        <label
          htmlFor={fieldName}
          style={{
            display: 'block',
            marginBottom: '.5rem',
            fontWeight: 500,
            fontSize: '.9rem',
            color: 'var(--text-primary)',
          }}
        >
          {title}
          {isRequired && (
            <span style={{ color: 'var(--color-error)', marginLeft: '.25rem' }}>*</span>
          )}
        </label>

        {description && (
          <p
            id={hintId(fieldName)}
            style={{ margin: '0.25rem 0 0.5rem 0', fontSize: '.85rem', color: 'var(--text-secondary)' }}
          >
            {description}
          </p>
        )}

        {element}

        {ariaInvalid && ariaErrorMessage && (
          <p
            id={ariaErrorMessage}
            role="alert"
            style={{ marginTop: '.25rem', fontSize: '.85rem', color: 'var(--color-error)' }}
          >
            {errorMessage}
          </p>
        )}
      </div>
    )
  }

  // ── Default built-in renderer (the existing switch) ────────────────────────
  return (
    <div style={{ marginBottom: '1rem' }}>
      {/* The shared date field renders its own label (it names the control it renders). */}
      {dateKind === undefined && (
        <label
          htmlFor={fieldName}
          style={{
            display: 'block',
            marginBottom: '.5rem',
            fontWeight: 500,
            fontSize: '.9rem',
            color: 'var(--text-primary)',
          }}
        >
          {title}
          {isRequired && <span style={{ color: 'var(--color-error)', marginLeft: '.25rem' }}>*</span>}
        </label>
      )}

      {dateKind === undefined && descriptionNode}

      {/* A date or a date-time is typed in the shared field (platform design rule 10). */}
      {dateKind && (
        <>
          <DateFormField
            control={control}
            name={fieldName}
            label={title}
            kind={dateKind}
            required={isRequired}
            error={errorMessage}
            describedBy={description ? hintId(fieldName) : undefined}
            id={fieldName}
          />
          {descriptionNode}
        </>
      )}

      {isPlainString && !dateKind && (
        <input
          {...register}
          id={fieldName}
          type={fieldDef.format === 'email' ? 'email' : 'text'}
          placeholder={placeholder}
          aria-required={ariaRequired ? 'true' : undefined}
          aria-describedby={ariaDescribedBy}
          aria-invalid={ariaInvalid ? 'true' : undefined}
          aria-errormessage={ariaErrorMessage}
          style={{ ...commonStyles, ...errorStyles }}
        />
      )}

      {fieldType === 'string' && fieldDef.widget === 'textarea' && (
        <textarea
          {...register}
          id={fieldName}
          placeholder={placeholder}
          rows={4}
          aria-required={ariaRequired ? 'true' : undefined}
          aria-describedby={ariaDescribedBy}
          aria-invalid={ariaInvalid ? 'true' : undefined}
          aria-errormessage={ariaErrorMessage}
          style={{ ...commonStyles, ...errorStyles, resize: 'vertical' }}
        />
      )}

      {fieldType === 'string' && fieldDef.enum && (
        <select
          {...register}
          id={fieldName}
          aria-required={ariaRequired ? 'true' : undefined}
          aria-describedby={ariaDescribedBy}
          aria-invalid={ariaInvalid ? 'true' : undefined}
          aria-errormessage={ariaErrorMessage}
          style={{ ...commonStyles, ...errorStyles }}
        >
          <option value="">Select {title.toLowerCase()}</option>
          {fieldDef.enum.map((option: string | number) => (
            <option key={option} value={option}>
              {option}
            </option>
          ))}
        </select>
      )}

      {fieldType === 'number' && (
        <input
          {...register}
          id={fieldName}
          type="number"
          placeholder={placeholder}
          aria-required={ariaRequired ? 'true' : undefined}
          aria-describedby={ariaDescribedBy}
          aria-invalid={ariaInvalid ? 'true' : undefined}
          aria-errormessage={ariaErrorMessage}
          style={{ ...commonStyles, ...errorStyles }}
        />
      )}

      {fieldType === 'boolean' && (
        <div style={{ display: 'flex', alignItems: 'center', gap: '.5rem' }}>
          <input
            {...register}
            id={fieldName}
            type="checkbox"
            aria-required={ariaRequired ? 'true' : undefined}
            aria-describedby={ariaDescribedBy}
            aria-invalid={ariaInvalid ? 'true' : undefined}
            aria-errormessage={ariaErrorMessage}
            style={{ width: '1rem', height: '1rem', cursor: 'pointer' }}
          />
          <label
            htmlFor={fieldName}
            style={{ cursor: 'pointer', margin: 0, fontWeight: 'normal' }}
          >
            {title}
          </label>
        </div>
      )}

      {fieldType === 'select' && fieldDef.enum && (
        <select
          {...register}
          id={fieldName}
          aria-required={ariaRequired ? 'true' : undefined}
          aria-describedby={ariaDescribedBy}
          aria-invalid={ariaInvalid ? 'true' : undefined}
          aria-errormessage={ariaErrorMessage}
          style={{ ...commonStyles, ...errorStyles }}
        >
          <option value="">{fieldFactoryMessages[getUiLocale()].selectOption}</option>
          {fieldDef.enum.map((option: string | number) => (
            <option key={option} value={option}>
              {option}
            </option>
          ))}
        </select>
      )}

      {/* The shared date field shows the error of the form under the control itself. */}
      {dateKind === undefined && ariaInvalid && ariaErrorMessage && (
        <p
          id={ariaErrorMessage}
          role="alert"
          style={{ marginTop: '.25rem', fontSize: '.85rem', color: 'var(--color-error)' }}
        >
          {errorMessage}
        </p>
      )}
    </div>
  )
}
