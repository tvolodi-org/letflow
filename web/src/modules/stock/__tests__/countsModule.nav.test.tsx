// @vitest-environment jsdom
/** N1–N3 — GH 3735 / REQ-702 criterion 1: the Counts routes and nav item, the install guard and the permission guard. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import type { UserSession } from '@/types/api'
import type { AccessState } from '@/auth/access/types'
import { withAtom, withoutAtom } from './stockTestKit'
import { MENU_ANSWER_ALL, MENU_BASELINE } from '@/test-utils/menuBaseline'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({ useAuth: vi.fn() }))
vi.mock('@/hooks/useInstalledModules', () => ({ useInstalledModules: vi.fn() }))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), put: vi.fn(), patch: vi.fn(), get: vi.fn(async (url?: unknown) => (String(url).includes('/me/menu') ? MENU_ANSWER_ALL : { rows: [], next_cursor: null })) }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const session: UserSession = {
  token: 'tok', display_name: 'Test User', loginSource: null, tenant_slug: 'fixture-tenant',
  tenant_display_name: 'Fixture Tenant', tenant_id: 'tid-fixture', tenant_type: 'production',
}

afterEach(() => {
  cleanup()
  vi.restoreAllMocks()
})

async function mockEnv(installed: { module_id: string; version: string }[]) {
  const { useAuth } = await import('@/auth/AuthContext')
  const { useInstalledModules } = await import('@/hooks/useInstalledModules')
  vi.mocked(useAuth).mockReturnValue({
    session, isAuthenticated: true, isLoading: false, loginSource: null, login: vi.fn(), logout: vi.fn(),
    setSession: vi.fn(), switchTenant: vi.fn(), switchingToTenantSlug: null,
  })
  vi.mocked(useInstalledModules).mockReturnValue({ data: installed, isLoading: false } as never)
}

async function renderShell(access: AccessState, installed: { module_id: string; version: string }[]) {
  await mockEnv(installed)
  const { BrandingProvider } = await import('@/theming/BrandingProvider')
  const { AppShell } = await import('@/components/layout/AppShell')
  const { AccessStateProvider } = await import('@/auth/access/AccessContext')
  render(
    <QueryClientProvider client={new QueryClient()}>
      <MemoryRouter initialEntries={['/instances']}>
        <BrandingProvider>
          <AccessStateProvider state={access}>
            <AppShell />
          </AccessStateProvider>
        </BrandingProvider>
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

const STK = [{ module_id: 'stock', version: '1.0.0' }]
const PATHS = ['/admin/stock/counts', '/admin/stock/counts/c1']

describe('N1 definition', () => {
  it('has both count routes and the Counts nav item on StockRead', async () => {
    const { stockModuleDefinition } = await import('../index')
    expect(stockModuleDefinition.routeObjects.map((r) => r.path)).toEqual(expect.arrayContaining(['admin/stock/counts', 'admin/stock/counts/:id']))
    expect(MENU_BASELINE.stock.filter((n) => n.label === 'Counts').map((n) => [n.to, n.permission])).toEqual([['/admin/stock/counts', 'StockRead']])
  })
})

describe('N2 nav', () => {
  it('shows the Counts link with the module installed and the atom; none otherwise', async () => {
    await renderShell(withAtom, STK)
    await waitFor(() => expect(screen.getByRole('link', { name: 'Counts' })).toHaveAttribute('href', '/admin/stock/counts'))
    cleanup()
    await renderShell(withoutAtom, STK)
    await waitFor(() => expect(screen.getByTestId('user-menu-trigger')).toBeInTheDocument())
    expect(screen.queryByRole('link', { name: 'Counts' })).not.toBeInTheDocument()
    cleanup()
    await renderShell(withAtom, [])
    await waitFor(() => expect(screen.getByTestId('user-menu-trigger')).toBeInTheDocument())
    expect(screen.queryByRole('link', { name: 'Counts' })).not.toBeInTheDocument()
  })
})

async function renderRegistryAt(path: string, access: AccessState, installed: { module_id: string; version: string }[]) {
  await mockEnv(installed)
  const { REGISTERED_MODULE_ROUTE_OBJECTS } = await import('@/modules/registry')
  const { AccessStateProvider } = await import('@/auth/access/AccessContext')
  function Routes() {
    return useRoutes(REGISTERED_MODULE_ROUTE_OBJECTS)
  }
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <AccessStateProvider state={access}>
        <MemoryRouter initialEntries={[path]}>
          <Routes />
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

describe('N3 guards', () => {
  for (const path of PATHS) {
    it(`${path} is not found when stock is not installed`, async () => {
      await renderRegistryAt(path, withAtom, [])
      await waitFor(() => expect(screen.getByTestId('not-found-page')).toBeInTheDocument())
    })
    it(`${path} shows the forbidden page without StockRead and sends no request`, async () => {
      clientMock.get.mockClear()
      await renderRegistryAt(path, withoutAtom, STK)
      expect(await screen.findByText(/do not have access/i)).toBeInTheDocument()
      expect(clientMock.get).not.toHaveBeenCalled()
    })
  }
})
