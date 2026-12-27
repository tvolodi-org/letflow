// @vitest-environment jsdom
/** T-5203 (GUI audit F31): PlatformMigrationConsolePage.tsx shows no English literal in ru or kk; en is unchanged. */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'
expect.extend(jestDomMatchers)

const RESULT = {
  rollout: { id: 'rollout-1', entity_type: 'invoice', attribute: 'tax_id', status: 'running', started_at: '2026-09-21T09:00:00Z', completed_at: null },
  outcomes: [{ tenant_id: 'tenant-a', status: 'failed', completed_at: '2026-09-21T10:00:00Z', reason: 'boom', already_current: false }],
}
const state = { withRollout: false }

vi.mock('@tanstack/react-query', () => ({
  useQuery: vi.fn(() => ({ data: { items: [], next_cursor: null, count: 0 }, isLoading: false, isError: false, error: null })),
}))
vi.mock('@/hooks/usePlatformMigrations', () => ({
  useStartRollout: vi.fn(() => ({ mutate: vi.fn(), isPending: false })),
  useResumeRollout: vi.fn(() => ({ mutate: vi.fn(), isPending: false })),
  useRolloutStatus: vi.fn(() => ({ data: state.withRollout ? RESULT : undefined, isLoading: false, isError: false, error: null, refetch: vi.fn() })),
}))
vi.mock('@/auth/AuthContext', () => ({ useAuth: vi.fn() }))
vi.mock('react-router-dom', () => ({
  Navigate: () => null,
  useSearchParams: () => [new URLSearchParams(state.withRollout ? 'rollout=rollout-1' : ''), vi.fn()],
}))

import PlatformMigrationConsolePage from '@/pages/admin/platform-migrations/PlatformMigrationConsolePage'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { renderWithAccess } from '@/auth/access/testing'

// The English literals PlatformMigrationConsolePage.tsx carried before T-5203.
const FORM_ENGLISH = [
  'Platform Migrations', 'Entity type', 'Attribute', 'Column PG type', 'References entity (optional)',
  'Generated-as expression (optional)', 'Start rollout',
]
const TABLE_ENGLISH = ['Company', 'Outcome', 'Completed at', 'Reason', 'Start a different rollout', 'Resume rollout']

function renderIn(locale: UiLocale, withRollout: boolean) {
  state.withRollout = withRollout
  useUiLocaleStore.getState().setLocaleTransient(locale)
  return renderWithAccess(<PlatformMigrationConsolePage />, 'platformAdmin')
}

afterEach(() => { cleanup(); state.withRollout = false; useUiLocaleStore.getState().setLocaleTransient('en') })

describe('PlatformMigrationConsolePage i18n (T-5203)', () => {
  it('en: unchanged text', () => {
    renderIn('en', false)
    for (const t of FORM_ENGLISH) expect(screen.getAllByText(t).length, t).toBeGreaterThan(0)
    cleanup()
    renderIn('en', true)
    for (const t of TABLE_ENGLISH) expect(screen.getAllByText(t).length, t).toBeGreaterThan(0)
  })

  it.each(['ru', 'kk'] as const)('%s: no English literal in the form or the outcome table', (locale) => {
    renderIn(locale, false)
    for (const t of FORM_ENGLISH) expect(screen.queryByText(t), `${locale}: ${t}`).toBeNull()
    cleanup()
    const { container } = renderIn(locale, true)
    for (const t of TABLE_ENGLISH) expect(screen.queryByText(t), `${locale}: ${t}`).toBeNull()
    expect(container.textContent).not.toMatch(/Started|Completed/)
  })
})
