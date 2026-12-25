// @vitest-environment jsdom
/**
 * T-5114 — a date of a process form is typed in the shared field (platform design rule 10,
 * letflow-design/platform/NOTES.md "Date and time"; GUI audit F23): the browser's own input showed
 * mm/dd/yyyy on a ru screen.
 *
 * A value that is not typed yet (a day that does not exist) is no value: the field reports `''`,
 * shows its reason under the control and the form's own check refuses to send it.
 */
import { describe, it, expect, vi, afterEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { render, screen, fireEvent, cleanup, waitFor } from '@testing-library/react'
expect.extend(jestDomMatchers)

import { DynamicFormRenderer } from '../DynamicFormRenderer'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
  useUiLocaleStore.getState().setLocaleTransient(null)
})

const SCHEMA = {
  type: 'object',
  properties: {
    dueDate: { type: 'date', title: 'Due date' },
  },
}

describe('T-5114 — the date of a process form is typed in the shared field', () => {
  it('renders the shared field, not the browser’s own date input', () => {
    useUiLocaleStore.getState().setLocaleTransient('en')
    render(<DynamicFormRenderer formSchema={SCHEMA} onSubmit={vi.fn()} />)

    expect(document.querySelector('input[type="date"]')).toBeNull()
    const input = screen.getByLabelText('Due date') as HTMLInputElement
    expect(input).toHaveAttribute('type', 'text')
  })

  it('an invalid typed date shows the error under the field and the form does not submit', async () => {
    useUiLocaleStore.getState().setLocaleTransient('en')
    const onSubmit = vi.fn().mockResolvedValue(undefined)
    render(<DynamicFormRenderer formSchema={SCHEMA} onSubmit={onSubmit} />)

    const input = screen.getByLabelText('Due date') as HTMLInputElement
    fireEvent.change(input, { target: { value: '31-02-2026' } })

    // The reason is under the field and names it.
    await waitFor(() => {
      const error = document.querySelector('.lf-error')
      expect(error).not.toBeNull()
      expect(error!.textContent).toMatch(/Invalid date|does not exist/)
    })
    expect(input).toHaveAttribute('aria-invalid', 'true')

    fireEvent.click(screen.getByTestId('task-submit-btn'))
    await waitFor(() => expect(screen.getByTestId('task-submit-btn')).toBeInTheDocument())
    expect(onSubmit).not.toHaveBeenCalled()
  })

  it('a valid date is sent as the ISO day it names', async () => {
    useUiLocaleStore.getState().setLocaleTransient('en')
    const onSubmit = vi.fn().mockResolvedValue(undefined)
    render(<DynamicFormRenderer formSchema={SCHEMA} onSubmit={onSubmit} />)

    fireEvent.change(screen.getByLabelText('Due date'), { target: { value: '2026-11-03' } })
    fireEvent.click(screen.getByTestId('task-submit-btn'))

    await waitFor(() => expect(onSubmit).toHaveBeenCalled())
    const sent = (onSubmit.mock.calls[0][0] as { dueDate: Date }).dueDate
    expect(sent.toISOString()).toBe('2026-11-03T00:00:00.000Z')
  })
})
