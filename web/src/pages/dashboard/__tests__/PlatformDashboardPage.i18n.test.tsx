// @vitest-environment jsdom
/** T-5203 (GUI audit F31): PlatformDashboardPage.tsx shows no English literal in ru or kk; en is unchanged. */
import type { ReactNode } from 'react'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'
expect.extend(jestDomMatchers)

vi.mock('@tanstack/react-query', () => ({
  useQuery: () => ({ data: { items: [], next_cursor: null, count: 3 }, isLoading: false, isError: false, error: null, refetch: vi.fn() }),
}))
vi.mock('@/auth/AuthContext', () => ({ useAuth: vi.fn() }))
vi.mock('@/api/tenants', () => ({ tenantsApi: { list: vi.fn() } }))
vi.mock('@/api/queryKeys', () => ({ queryKeys: { admin: { tenants: () => ['admin', 'tenants'] } } }))
vi.mock('react-router-dom', () => ({
  Navigate: () => null,
  Link: ({ to, children }: { to: string; children: ReactNode }) => <a href={to}>{children}</a>,
}))

import PlatformDashboardPage from '@/pages/dashboard/PlatformDashboardPage'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { renderWithAccess } from '@/auth/access/testing'

// The English literals PlatformDashboardPage.tsx carried before T-5203.
const OLD_ENGLISH = ['Platform Overview', 'Tenants', 'Platform Admin Links', 'Services', 'Health', 'Metrics', 'Users']

function renderIn(locale: UiLocale) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  return renderWithAccess(<PlatformDashboardPage />, 'platformAdmin')
}

afterEach(() => { cleanup(); useUiLocaleStore.getState().setLocaleTransient('en') })

describe('PlatformDashboardPage i18n (T-5203)', () => {
  it('en: unchanged text', () => {
    renderIn('en')
    for (const t of OLD_ENGLISH) expect(screen.getAllByText(t).length, t).toBeGreaterThan(0)
  })

  it.each(['ru', 'kk'] as const)('%s: no English literal', (locale) => {
    renderIn(locale)
    for (const t of OLD_ENGLISH) expect(screen.queryByText(t), `${locale}: ${t}`).toBeNull()
  })
})
