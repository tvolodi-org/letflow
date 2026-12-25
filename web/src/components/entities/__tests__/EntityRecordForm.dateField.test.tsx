// @vitest-environment jsdom
/**
 * T-5114 — a date of an entity record is typed in the shared field (platform design rule 10,
 * letflow-design/platform/NOTES.md "Date and time"; GUI audit F23).
 *
 * The record keeps the ISO day it always held: the shared field gives `YYYY-MM-DD` and the form
 * sends it as it is.
 */
import { describe, it, expect, vi, afterEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { render, screen, fireEvent, cleanup, waitFor } from '@testing-library/react'
import { IntlProvider } from 'react-intl'
expect.extend(jestDomMatchers)

import { EntityRecordForm } from '../EntityRecordForm'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import type { EntityDefinition } from '@/types/api'

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
  useUiLocaleStore.getState().setLocaleTransient(null)
})

const DEFINITION: EntityDefinition = {
  id: 'def-1',
  name: 'event',
  display_name: 'Event',
  definition: {
    name: 'event',
    display_name: 'Event',
    fields: [{ name: 'dueDate', type: 'date', required: false, queried: true }],
  },
  content_hash: 'deadbeef',
  logical_shape_version: 'cafebabe',
  artifact_version_id: 'av-1',
  status: 'active',
  inserted_at: '2026-01-01T00:00:00Z',
}

function renderForm(onSubmit: (values: Record<string, unknown>) => void) {
  return render(
    <IntlProvider locale="en" messages={{}}>
      <EntityRecordForm
        definition={DEFINITION}
        fieldTitles={{ dueDate: 'Due date' }}
        onSubmit={onSubmit}
        onCancel={vi.fn()}
        submitLabel="Create"
        cancelLabel="Cancel"
      />
    </IntlProvider>,
  )
}

describe('T-5114 — the date of an entity record is typed in the shared field', () => {
  it('renders the shared field, not the browser’s own date input', () => {
    useUiLocaleStore.getState().setLocaleTransient('en')
    renderForm(vi.fn())

    expect(document.querySelector('input[type="date"]')).toBeNull()
    const input = screen.getByLabelText('Due date') as HTMLInputElement
    expect(input).toHaveAttribute('type', 'text')
  })

  it('sends the ISO day the field names', async () => {
    useUiLocaleStore.getState().setLocaleTransient('en')
    const onSubmit = vi.fn()
    renderForm(onSubmit)

    fireEvent.change(screen.getByLabelText('Due date'), { target: { value: '2026-11-03' } })
    fireEvent.click(screen.getByTestId('entity-form-submit'))

    await waitFor(() => expect(onSubmit).toHaveBeenCalled())
    expect(onSubmit.mock.calls[0][0]).toMatchObject({ dueDate: '2026-11-03' })
  })
})
