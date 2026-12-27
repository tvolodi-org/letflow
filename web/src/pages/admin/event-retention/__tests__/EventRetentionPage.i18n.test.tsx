// @vitest-environment jsdom
/** T-5203 (GUI audit F31): EventRetentionPage.tsx shows no English literal in ru or kk; en is unchanged. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/auth/AuthContext')>()
  return { ...actual, useAuth: () => ({ session: { token: 'header.' + btoa(JSON.stringify({ sub: 'a' })) + '.sig', display_name: 'Admin', loginSource: 'oidc' as const, tenant_slug: null, tenant_display_name: null, tenant_id: 'known-co', tenant_type: null }, isAuthenticated: true, isLoading: false, loginSource: 'oidc' as const, login: vi.fn(), logout: vi.fn(), setSession: vi.fn() }) }
})
vi.mock('@/api/eventRetention', () => ({ eventRetentionApi: { summary: vi.fn(), start: vi.fn(), status: vi.fn() } }))

import EventRetentionPage from '../EventRetentionPage'
import { eventRetentionApi } from '@/api/eventRetention'
import { renderWithAccess } from '@/auth/access/testing'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'

const api = vi.mocked(eventRetentionApi)

// The English literals EventRetentionPage.tsx carried before T-5203.
const OLD_ENGLISH = [
  'Event Retention', 'Retention summary', 'Retire oldest eligible month', 'Tenant', 'Outcome', 'Retired partition',
  'Protected rows', 'Reason', 'Retirement',
]

function renderIn(locale: UiLocale) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  api.summary.mockResolvedValue({ oldest_eligible_month: { year: 2026, month: 3 }, protected_record_count: 17, tenant_schema_count: 4, computed_at: '2026-12-01T10:00:00Z' })
  api.status.mockResolvedValue({
    retirement: { id: 'r-1', status: 'running', year: null, month: null, started_at: '2026-12-01T10:00:00Z', completed_at: null },
    outcomes: [{ tenant_id: 'known-co', status: 'failed', retired_partition: null, protected_rows_relocated: null, reason: 'x' }],
  } as never)
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter initialEntries={['/event-retention?retirement=r-1']}>
        <Routes><Route path="/event-retention" element={<EventRetentionPage />} /></Routes>
      </MemoryRouter>
    </QueryClientProvider>,
    'platformAdmin',
  )
}

afterEach(() => { cleanup(); vi.clearAllMocks(); useUiLocaleStore.getState().setLocaleTransient('en') })

describe('EventRetentionPage i18n (T-5203)', () => {
  it('en: unchanged text', async () => {
    renderIn('en')
    expect(await screen.findByText('Retention summary')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Retire oldest eligible month' })).toBeInTheDocument()
    await waitFor(() => expect(screen.getByText('Retired partition')).toBeInTheDocument())
    expect(screen.getByText('4 provisioned tenant schemas')).toBeInTheDocument()
  })

  it.each(['ru', 'kk'] as const)('%s: no English literal', async (locale) => {
    const { container } = renderIn(locale)
    await waitFor(() => expect(container.querySelector('[data-testid="retirement-outcome-table"]')).not.toBeNull())
    await waitFor(() => expect(container.querySelector('[data-testid="retention-summary-protected-count"]')).not.toBeNull())
    for (const t of OLD_ENGLISH) expect(screen.queryByText(t), `${locale}: ${t}`).toBeNull()
    expect(container.textContent).not.toMatch(/Oldest eligible|Protected records|provisioned tenant|Computed|Started|Retiring/)
  })
})
