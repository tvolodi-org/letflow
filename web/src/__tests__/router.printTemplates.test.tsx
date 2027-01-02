// @vitest-environment jsdom
/**
 * T-5732 — the screen "Print templates" is removed: no menu entry, and its old address opens
 * Official forms. The permission of Official forms decides what the person then sees.
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, Route, Routes, useLocation } from 'react-router-dom'
import { afterEach, beforeEach, describe, expect, it, vi, type MockInstance } from 'vitest'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ACCESS_FIXTURES, accessState, type AccessFixtureName } from '@/auth/access/fixtures'
import { P } from '@/auth/access'
import { NAV_ITEMS } from '@/components/layout/AppShell'
import { router } from '@/router'
expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({
    session: {
      token: 'tok',
      display_name: 'Test User',
      loginSource: null,
      tenant_slug: 'fixture-co',
      tenant_display_name: 'Fixture Co',
      tenant_id: 'tid-fixture-co',
      tenant_type: 'production',
    },
    logout: vi.fn(),
    switchTenant: vi.fn(),
    switchingToTenantSlug: null,
  }),
}))

const OLD = 'admin/print-templates'
const NEW = 'admin/official-forms'

function elementOf(path: string) {
  const root = router.routes.find((r) => r.path === '/')
  const element = root?.children?.find((c) => c.path === path)?.element
  if (!element) throw new Error(`route not found: ${path}`)
  return element
}

function Where() {
  return <span data-testid="where">{useLocation().pathname}</span>
}

function openOldAddress(fixture: AccessFixtureName) {
  const queryClient = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={queryClient}>
      <AccessStateProvider state={accessState(fixture)}>
        <MemoryRouter initialEntries={['/' + OLD]}>
          <Routes>
            <Route path={'/' + OLD} element={elementOf(OLD)} />
            <Route path={'/' + NEW} element={elementOf(NEW)} />
          </Routes>
          <Where />
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

let fetchSpy: MockInstance<typeof window.fetch>

beforeEach(() => {
  fetchSpy = vi.spyOn(window, 'fetch').mockImplementation(
    async () => new Response(JSON.stringify({ templates: [] }), { status: 200, headers: { 'Content-Type': 'application/json' } }),
  )
})
afterEach(() => {
  cleanup()
  vi.restoreAllMocks()
})

const ALL = Object.keys(ACCESS_FIXTURES) as AccessFixtureName[]
const holds = (k: AccessFixtureName) => (ACCESS_FIXTURES[k].permissions as readonly string[]).includes(P.OfficialFormTemplatesManage)

describe('T-5732 Print templates is removed', () => {
  it('has no menu entry', () => {
    expect(NAV_ITEMS.map((n) => n.to)).not.toContain('/admin/print-templates')
    expect(NAV_ITEMS.map((n) => n.label)).not.toContain('Print Templates')
  })

  it.each(ALL.filter(holds))('%s: the old address opens Official forms', async (fixture) => {
    openOldAddress(fixture)
    expect(await screen.findByRole('heading', { name: 'Official forms' })).toBeInTheDocument()
    expect(screen.getByTestId('where')).toHaveTextContent('/admin/official-forms')
  })

  it.each(ALL.filter((k) => !holds(k)))('%s: the normal no-access page and no request', (fixture) => {
    openOldAddress(fixture)
    expect(screen.getByText(/do not have access to this area/)).toBeInTheDocument()
    expect(fetchSpy).not.toHaveBeenCalled()
  })
})
