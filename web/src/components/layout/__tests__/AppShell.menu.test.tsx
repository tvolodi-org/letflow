// @vitest-environment jsdom
/** T-4630 (slice 1 of docs/bp/platform-side-menu.md): the shell takes a moved module's menu items from
 *  GET /api/v1/me/menu and keeps today's lists while the answer is missing or failed. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import { render, screen, cleanup, act } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import type { MenuResponse } from '@/api/me'
import type { AccessFixtureName } from '@/auth/access/fixtures'

expect.extend(jestDomMatchers)

const getMenu = vi.hoisted(() => vi.fn())
vi.mock('@/api/me', () => ({
  meApi: {
    getMenu,
    listInstalledModules: () => Promise.resolve({ installed_modules: [{ module_id: 'stock', version: '0.30.0' }, { module_id: 'org', version: '1.0.0' }] }),
  },
}))
vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({
    session: { token: 't', display_name: 'Test User', loginSource: null, tenant_slug: 'acme', tenant_display_name: 'Acme Co', tenant_id: 'tid', tenant_type: 'production' },
    isAuthenticated: true,
    isLoading: false,
    loginSource: null,
    login: vi.fn(),
    logout: vi.fn(),
    setSession: vi.fn(),
    switchTenant: vi.fn(),
    switchingToTenantSlug: null,
  }),
}))
vi.mock('@/api/client', () => ({
  client: { get: vi.fn(() => Promise.resolve({ items: [] })) },
  resolveApiUrl: (path: string) => path,
}))
vi.mock('@/components/layout/NotificationBell', () => ({ NotificationBell: () => null }))

afterEach(async () => {
  cleanup()
  getMenu.mockReset()
  const { useUiLocaleStore } = await import('@/i18n/uiLocaleStore')
  act(() => useUiLocaleStore.getState().setLocale('en'))
})

function item(path: string, en: string, ru: string, kk: string, permission = 'StockRead') {
  return { key: `stock.${path}`, module: 'stock', order: 10, route: `/admin/stock/${path}`, permission, label: { en, ru, kk } }
}

/** Words that differ from navMessages.ts on purpose: a label on screen proves where it came from. */
const ANSWER: MenuResponse = {
  modules: ['stock'],
  items: [
    item('documents', 'Documents from server', 'Документы с сервера', 'Сервердегі құжаттар'),
    item('balances', 'Balances from server', 'Остатки с сервера', 'Сервердегі қалдықтар'),
    item('quick-count', 'Count from server', 'Пересчёт с сервера', 'Сервердегі санақ', 'StockQuickCount'),
  ],
}

async function renderShell(fixture: AccessFixtureName = 'tenantAdmin', extraPermissions: string[] = ['StockRead', 'StockQuickCount']) {
  const { AppShell } = await import('../AppShell')
  const { BrandingProvider } = await import('@/theming/BrandingProvider')
  const { AccessStateProvider } = await import('@/auth/access/AccessContext')
  const { accessState } = await import('@/auth/access/fixtures')
  const ready = accessState(fixture)
  if (ready.status !== 'ready') throw new Error('fixture is not ready')
  const permissions = [...ready.info.permissions.filter((p) => !p.startsWith('Stock')), ...extraPermissions]
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={['/instances']}>
        <BrandingProvider>
          <AccessStateProvider state={{ status: 'ready', info: { ...ready.info, permissions: permissions as typeof ready.info.permissions } }}>
            <AppShell />
          </AccessStateProvider>
        </BrandingProvider>
      </MemoryRouter>
    </QueryClientProvider>,
  )
  return client
}

const stockLinks = () =>
  screen
    .queryAllByRole('link')
    .filter((a) => a.getAttribute('href')?.startsWith('/admin/stock/'))
    .map((a) => `${a.getAttribute('href')} ${a.getAttribute('title')}`)

// The first test pays the cold import of the whole AppShell, which passes the 5 s default on a loaded host.
describe('AppShell menu from the server', { timeout: 30_000 }, () => {
  it('draws the stock items of the answer, and only those', async () => {
    getMenu.mockResolvedValue(ANSWER)
    await renderShell()
    await screen.findByRole('link', { name: 'Documents from server' })
    expect(stockLinks()).toEqual([
      '/admin/stock/documents Documents from server',
      '/admin/stock/balances Balances from server',
      '/admin/stock/quick-count Count from server',
    ])
  })

  it('takes the words from the answer in ru', async () => {
    const { useUiLocaleStore } = await import('@/i18n/uiLocaleStore')
    act(() => useUiLocaleStore.getState().setLocale('ru'))
    getMenu.mockResolvedValue(ANSWER)
    await renderShell()
    const link = await screen.findByRole('link', { name: 'Остатки с сервера' })
    expect(link).toHaveAttribute('title', 'Остатки с сервера')
  })

  it('takes the words from the answer in kk', async () => {
    const { useUiLocaleStore } = await import('@/i18n/uiLocaleStore')
    act(() => useUiLocaleStore.getState().setLocale('kk'))
    getMenu.mockResolvedValue(ANSWER)
    await renderShell()
    expect(await screen.findByRole('link', { name: 'Сервердегі қалдықтар' })).toBeInTheDocument()
  })

  it('a module the answer does not name keeps its own items, in the registry order', async () => {
    getMenu.mockResolvedValue(ANSWER)
    const { orgModuleDefinition } = await import('@/modules/org/index')
    const orgPermission = orgModuleDefinition.navItems[0].permission
    await renderShell('tenantAdmin', ['StockRead', 'StockQuickCount', orgPermission])
    await screen.findByRole('link', { name: 'Documents from server' })
    const hrefs = screen.getAllByRole('link').map((a) => a.getAttribute('href'))
    const orgShown = orgModuleDefinition.navItems.filter((n) => n.permission === orgPermission).map((n) => n.to)
    expect(orgShown.length).toBeGreaterThan(0)
    for (const to of orgShown) expect(hrefs.indexOf(to)).toBeGreaterThanOrEqual(0)
    expect(Math.max(...orgShown.map((to) => hrefs.indexOf(to)))).toBeLessThan(hrefs.indexOf('/admin/stock/documents'))
  })

  it('a named module with no visible item shows none, not its own list', async () => {
    getMenu.mockResolvedValue({ modules: ['stock'], items: [] })
    const client = await renderShell()
    await vi.waitFor(() => expect(client.getQueryState(['tenant', 'tid', 'me', 'modules', 'menu'])?.status).toBe('success'))
    await vi.waitFor(() => expect(stockLinks()).toEqual([]))
  })

  it('the browser filter still applies to the answer', async () => {
    getMenu.mockResolvedValue(ANSWER)
    await renderShell('tenantAdmin', ['StockRead'])
    await screen.findByRole('link', { name: 'Documents from server' })
    expect(screen.queryByRole('link', { name: 'Count from server' })).not.toBeInTheDocument()
  })

  it('with a failed answer the menu is exactly today’s', async () => {
    getMenu.mockRejectedValue(new Error('boom'))
    const client = await renderShell()
    await vi.waitFor(() => expect(client.getQueryState(['tenant', 'tid', 'me', 'modules', 'menu'])?.status).toBe('error'))
    await screen.findByRole('link', { name: 'Stock documents' })
    expect(stockLinks()).toEqual([
      '/admin/stock/documents Stock documents',
      '/admin/stock/balances Balances',
      '/admin/stock/movements Movements',
      '/admin/stock/counts Counts',
      '/admin/stock/low-stock Low stock',
      '/admin/stock/conclusions Conclusions',
      '/admin/stock/quick-count Quick count',
    ])
  })
})
