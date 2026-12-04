// @vitest-environment jsdom
/**
 * BP-PLATFORM-09 page tests: summary, empty, 409 no eligible month, refusal.
 * Fake api module; real react-query and the real page.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/auth/AuthContext')>()
  return {
    ...actual,
    useAuth: () => ({
      session: {
        token: 'header.' + btoa(JSON.stringify({ sub: 'admin-id' })) + '.sig',
        display_name: 'Admin',
        loginSource: 'oidc' as const,
        tenant_slug: null,
        tenant_display_name: null,
        tenant_id: 'known-co',
        tenant_type: null,
      },
      isAuthenticated: true,
      isLoading: false,
      loginSource: 'oidc' as const,
      login: vi.fn(),
      logout: vi.fn(),
      setSession: vi.fn(),
    }),
  }
})

vi.mock('@/api/eventRetention', () => ({
  eventRetentionApi: { summary: vi.fn(), start: vi.fn(), status: vi.fn() },
}))

import EventRetentionPage from '../EventRetentionPage'
import { eventRetentionApi } from '@/api/eventRetention'
import { renderWithAccess } from '@/auth/access/testing'
import type { AccessFixtureName } from '@/auth/access/fixtures'

const api = vi.mocked(eventRetentionApi)

const SUMMARY = {
  oldest_eligible_month: { year: 2026, month: 3 },
  protected_record_count: 17,
  tenant_schema_count: 4,
  computed_at: '2026-12-01T10:00:00Z',
}

function render(access: AccessFixtureName = 'platformAdmin') {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter initialEntries={['/event-retention']}>
        <Routes>
          <Route path="/event-retention" element={<EventRetentionPage />} />
          <Route path="/instances" element={<div data-testid="refused-target">instances</div>} />
        </Routes>
      </MemoryRouter>
    </QueryClientProvider>,
    access,
  )
}

beforeEach(() => {
  vi.resetAllMocks()
})
afterEach(() => cleanup())

describe('EventRetentionPage', () => {
  it('summary: shows the oldest eligible month as YYYY-MM with both counts', async () => {
    api.summary.mockResolvedValue(SUMMARY)
    render()
    expect(await screen.findByTestId('retention-summary-oldest-month')).toHaveTextContent('2026-03')
    expect(screen.getByTestId('retention-summary-protected-count')).toHaveTextContent('17')
    expect(screen.getByTestId('retention-summary-tenant-count')).toHaveTextContent('4 provisioned tenant schemas')
    expect(screen.getByTestId('retire-oldest-month-btn')).toBeEnabled()
  })

  it('empty: no eligible month shows the none text and disables the action', async () => {
    api.summary.mockResolvedValue({ ...SUMMARY, oldest_eligible_month: null })
    render()
    expect(await screen.findByTestId('retention-summary-oldest-month')).toHaveTextContent('None currently eligible')
    expect(screen.getByTestId('retire-oldest-month-btn')).toBeDisabled()
  })

  it('409: a refused start shows the start error and no status panel', async () => {
    api.summary.mockResolvedValue(SUMMARY)
    api.start.mockRejectedValue({ status: 409, code: '409', message: 'No eligible month' })
    render()
    await screen.findByTestId('retention-summary-oldest-month')
    fireEvent.click(screen.getByTestId('retire-oldest-month-btn'))
    const err = await screen.findByTestId('retirement-start-error')
    expect(err).toHaveTextContent('No eligible month')
    expect(err).toHaveTextContent('No change was made')
    expect(screen.queryByTestId('retirement-status-panel')).toBeNull()
  })

  it('refusal: a caller without tenant management is redirected away', async () => {
    api.summary.mockResolvedValue(SUMMARY)
    render('tenantAdmin')
    expect(await screen.findByTestId('refused-target')).toBeInTheDocument()
    expect(screen.queryByTestId('retention-summary-card')).toBeNull()
  })

  it('refusal: an API 403 on start shows the refusal and no status panel', async () => {
    api.summary.mockResolvedValue(SUMMARY)
    api.start.mockRejectedValue({ status: 403, code: '403', message: 'Forbidden' })
    render()
    await screen.findByTestId('retention-summary-oldest-month')
    fireEvent.click(screen.getByTestId('retire-oldest-month-btn'))
    const err = await screen.findByTestId('retirement-start-error')
    expect(err).toHaveTextContent('Forbidden')
    expect(err).toHaveTextContent('No change was made')
    expect(screen.queryByTestId('retirement-status-panel')).toBeNull()
    expect(api.status).not.toHaveBeenCalled()
  })

  it('start: an accepted retirement shows its status panel', async () => {
    api.summary.mockResolvedValue(SUMMARY)
    const retirement = {
      id: 'ret-1', year: 2026, month: 3, status: 'completed' as const,
      requested_by: 'admin-id', started_at: '2026-12-01T10:05:00Z', completed_at: '2026-12-01T10:06:00Z',
    }
    api.start.mockResolvedValue(retirement)
    api.status.mockResolvedValue({ retirement, outcomes: [] })
    render()
    await screen.findByTestId('retention-summary-oldest-month')
    fireEvent.click(screen.getByTestId('retire-oldest-month-btn'))
    await waitFor(() => expect(screen.getByTestId('retirement-id-display')).toHaveTextContent('ret-1'))
  })
})
