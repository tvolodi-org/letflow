// @vitest-environment jsdom
/**
 * T-5114 — a date and a date-time of a dynamic form are typed in the shared field
 * (platform design rule 10, letflow-design/platform/NOTES.md "Date and time"; GUI audit F23).
 * The browser's own input shows mm/dd/yyyy on a ru screen.
 *
 * The form state keeps the string it has always held: `YYYY-MM-DD` for a date and
 * `YYYY-MM-DDTHH:mm` for a date-time — the shared field gives exactly those.
 */
import { describe, it, expect, vi, afterEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { render, screen, fireEvent, cleanup, waitFor } from '@testing-library/react'
import { useForm } from 'react-hook-form'
expect.extend(jestDomMatchers)

import { renderFormField } from '../FieldFactory'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import type { TaskFormField, DynamicFormValue } from '@/types/forms'

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
  useUiLocaleStore.getState().setLocaleTransient(null)
})

/** One field of a form, rendered through the very function EntityRecordForm calls. */
function FieldForm(props: { fieldDef: TaskFormField; onSubmit: (values: DynamicFormValue) => void }) {
  const form = useForm<DynamicFormValue>({ defaultValues: {} })
  return (
    <form onSubmit={form.handleSubmit((values) => props.onSubmit(values))}>
      {renderFormField('when', props.fieldDef, undefined, undefined, form.register('when'), undefined, form.control)}
      <button type="submit">Save</button>
    </form>
  )
}

const dateField: TaskFormField = { name: 'when', type: 'string', required: false, format: 'date', title: 'Due date' }
const dateTimeField: TaskFormField = {
  name: 'when',
  type: 'string',
  required: false,
  format: 'date-time',
  title: 'Planned start',
}

describe('T-5114 — the date and the date-time of a form are typed in the shared field', () => {
  it('a date field in ru shows DD-MM-YYYY and submits the ISO date', async () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    const onSubmit = vi.fn()
    render(<FieldForm fieldDef={dateField} onSubmit={onSubmit} />)

    const input = screen.getByLabelText('Due date') as HTMLInputElement
    expect(input).toHaveAttribute('type', 'text')
    // The browser's own date input is gone (it showed mm/dd/yyyy on a ru screen).
    expect(document.querySelector('input[type="date"]')).toBeNull()

    fireEvent.change(input, { target: { value: '03-11-2026' } })
    expect((screen.getByLabelText('Due date') as HTMLInputElement).value).toBe('03-11-2026')

    fireEvent.click(screen.getByText('Save'))
    await waitFor(() => expect(onSubmit).toHaveBeenCalled())
    expect(onSubmit.mock.calls[0][0]).toEqual({ when: '2026-11-03' })
  })

  it('a date-time field submits the same string as before', async () => {
    useUiLocaleStore.getState().setLocaleTransient('en')
    const onSubmit = vi.fn()
    render(<FieldForm fieldDef={dateTimeField} onSubmit={onSubmit} />)

    const date = screen.getByLabelText('Planned start, date') as HTMLInputElement
    const time = screen.getByLabelText('Planned start, time') as HTMLInputElement
    expect(document.querySelector('input[type="datetime-local"]')).toBeNull()

    fireEvent.change(date, { target: { value: '2026-11-03' } })
    fireEvent.change(time, { target: { value: '09:05' } })

    fireEvent.click(screen.getByText('Save'))
    await waitFor(() => expect(onSubmit).toHaveBeenCalled())
    expect(onSubmit.mock.calls[0][0]).toEqual({ when: '2026-11-03T09:05' })
  })

  it('an invalid typed date shows the error under the field and the form does not submit', async () => {
    useUiLocaleStore.getState().setLocaleTransient('en')
    const onSubmit = vi.fn()
    render(<FieldForm fieldDef={{ ...dateField, required: true }} onSubmit={onSubmit} />)

    const input = screen.getByLabelText('Due date') as HTMLInputElement
    fireEvent.change(input, { target: { value: '31-02-2026' } })

    // The reason is under the field and names it.
    await waitFor(() => expect(screen.getByText(/does not exist/)).toBeInTheDocument())
    expect(input).toHaveAttribute('aria-invalid', 'true')

    fireEvent.click(screen.getByText('Save'))
    await waitFor(() => expect(screen.getByText(/does not exist|required/i)).toBeInTheDocument())
    expect(onSubmit).not.toHaveBeenCalled()
  })
})
