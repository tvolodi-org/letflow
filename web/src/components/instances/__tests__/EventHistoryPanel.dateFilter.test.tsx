// @vitest-environment jsdom
/**
 * T-5114 — the From/To filters of the instance history are typed in the shared date-time field
 * (platform design rule 10, letflow-design/platform/NOTES.md "Date and time"; GUI audit F23).
 *
 * The range the panel sends is the range it sent before: the field takes and gives `YYYY-MM-DDTHH:mm`
 * (the tenant's wall clock) and the query carries the same instants.
 */
import { describe, it, expect, vi, afterEach, beforeEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { render, screen, fireEvent, cleanup } from '@testing-library/react'
expect.extend(jestDomMatchers)

import { EventHistoryPanel } from '../EventHistoryPanel'
import { useInstanceEvents, useInstanceTimeline } from '@/hooks/useInstances'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'

vi.mock('@/hooks/useInstances', () => ({
  useInstanceEvents: vi.fn(),
  useInstanceTimeline: vi.fn(),
}))

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
  useUiLocaleStore.getState().setLocaleTransient(null)
})

beforeEach(() => {
  useUiLocaleStore.getState().setLocaleTransient('en')
  vi.mocked(useInstanceEvents).mockReturnValue({
    data: { items: [] },
    isLoading: false,
    error: null,
  } as never)
  vi.mocked(useInstanceTimeline).mockReturnValue({ data: { items: [] } } as never)
})

describe('T-5114 — the history filter is typed in the shared date-time field', () => {
  it('renders the shared field, not the browser’s own datetime input', () => {
    render(<EventHistoryPanel instanceId="inst-1" />)

    expect(document.querySelector('input[type="datetime-local"]')).toBeNull()
    expect(screen.getByLabelText('From, date')).toBeInTheDocument()
    expect(screen.getByLabelText('To, time')).toBeInTheDocument()
  })

  it('sends the same range as before', () => {
    render(<EventHistoryPanel instanceId="inst-1" />)

    fireEvent.change(screen.getByLabelText('From, date'), { target: { value: '2026-11-03' } })
    fireEvent.change(screen.getByLabelText('From, time'), { target: { value: '09:05' } })
    fireEvent.change(screen.getByLabelText('To, date'), { target: { value: '2026-11-05' } })
    fireEvent.change(screen.getByLabelText('To, time'), { target: { value: '18:30' } })

    fireEvent.click(screen.getByText('Apply'))

    expect(useInstanceEvents).toHaveBeenLastCalledWith('inst-1', {
      from: new Date('2026-11-03T09:05').toISOString(),
      to: new Date('2026-11-05T18:30').toISOString(),
    })
  })
})
