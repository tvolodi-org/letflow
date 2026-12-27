// @vitest-environment jsdom
/** T-5203 (GUI audit F31): HealthDashboardPage.tsx shows no English literal of its own in ru or kk; en is unchanged. */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'
expect.extend(jestDomMatchers)

vi.mock('@tanstack/react-query', () => ({ useQuery: vi.fn() }))
vi.mock('@/auth/AuthContext', () => ({ useAuth: vi.fn() }))
vi.mock('@/api/queryKeys', () => ({
  queryKeys: { admin: { health: () => ['admin', 'health'], readiness: () => ['admin', 'readiness'], backupStatus: () => ['admin', 'backup-status'] } },
}))
vi.mock('react-router-dom', () => ({ Navigate: () => null }))

import { useQuery } from '@tanstack/react-query'
import HealthDashboardPage from '@/pages/admin/HealthDashboardPage'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { renderWithAccess } from '@/auth/access/testing'

// The English literals HealthDashboardPage.tsx carried before T-5203.
const OLD_ENGLISH = ['Health', 'Refresh now', 'Backend liveness (GET /health)', 'LIVE', 'UNREACHABLE', 'Refreshing…']

function renderIn(locale: UiLocale, live: boolean) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  const base = { isLoading: false, isFetching: true, isError: false, error: null, dataUpdatedAt: 1, refetch: vi.fn() }
  vi.mocked(useQuery).mockImplementation(((o: { queryKey: string[] }) => {
    const key = o.queryKey[1]
    if (key === 'health') return { ...base, data: live }
    if (key === 'readiness') return { ...base, data: { ready: true, parts: [] } }
    return { ...base, data: { configured: false, jobs: [] } }
  }) as unknown as typeof useQuery)
  return renderWithAccess(<HealthDashboardPage />, 'platformAdmin')
}

afterEach(() => { cleanup(); useUiLocaleStore.getState().setLocaleTransient('en') })

describe('HealthDashboardPage i18n (T-5203)', () => {
  it('en: unchanged text', () => {
    renderIn('en', true)
    expect(screen.getByRole('heading', { name: 'Health' })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Refresh now' })).toBeInTheDocument()
    expect(screen.getByTestId('liveness-badge')).toHaveTextContent('LIVE')
    expect(screen.getByText('Backend liveness (GET /health)')).toBeInTheDocument()
  })

  it.each(['ru', 'kk'] as const)('%s: no English literal, live and unreachable', (locale) => {
    renderIn(locale, true)
    for (const t of OLD_ENGLISH) expect(screen.queryByText(t), `${locale}: ${t}`).toBeNull()
    cleanup()
    renderIn(locale, false)
    for (const t of OLD_ENGLISH) expect(screen.queryByText(t), `${locale}: ${t}`).toBeNull()
  })
})
