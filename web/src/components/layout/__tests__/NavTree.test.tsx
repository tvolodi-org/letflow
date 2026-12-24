// @vitest-environment jsdom
/** T-4631 (slice 2 of docs/bp/platform-side-menu.md): the levels of the side menu, requirements R1.2 to R1.9,
 *  through the real AppShell with a stubbed GET /api/v1/me/menu. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import { render, screen, cleanup, act, fireEvent, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import type { MenuResponse } from '@/api/me'

expect.extend(jestDomMatchers)

const getMenu = vi.hoisted(() => vi.fn())
const shell = vi.hoisted(() => ({ collapsed: false }))
vi.mock('@/api/me', () => ({
  meApi: {
    getMenu,
    listInstalledModules: () => Promise.resolve({ installed_modules: [{ module_id: 'stock', version: '0.30.0' }] }),
  },
}))
vi.mock('@/hooks/useLayoutPrefs', () => {
  const store = { getShell: () => ({ collapsed: shell.collapsed }), setShell: () => undefined, resetAll: () => undefined, subscribe: () => () => undefined, getSplit: () => ({}), setSplit: () => undefined, clearSplit: () => undefined }
  return { useLayoutPrefs: () => store }
})
vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({
    session: { token: 't', display_name: 'Test User', loginSource: null, tenant_slug: 'known-co', tenant_display_name: 'Known Co', tenant_id: 'tid', tenant_type: 'production' },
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
  shell.collapsed = false
  const { useUiLocaleStore } = await import('@/i18n/uiLocaleStore')
  act(() => useUiLocaleStore.getState().setLocale('en'))
})

const words = (en: string, ru: string, kk: string) => ({ en, ru, kk })
const item = (path: string, en: string, parent: string, order: number, permission = 'StockRead') => ({
  key: `stock.${path}`, module: 'stock', parent: `stock.${parent}`, order, route: `/admin/stock/${path}`, permission, label: words(en, en, en),
})

// Listed out of tree order on purpose: the levels and the order come from `parent` and `order`.
const ANSWER: MenuResponse = {
  modules: ['stock'],
  groups: [
    { key: 'stock.reports', module: 'stock', parent: 'stock.warehouse', order: 20, label: words('Reports', 'Отчёты', 'Есептер') },
    { key: 'stock.warehouse', module: 'stock', order: 10, label: words('Warehouse', 'Склад', 'Қойма') },
    { key: 'stock.operations', module: 'stock', parent: 'stock.warehouse', order: 10, label: words('Operations', 'Операции', 'Операциялар') },
  ],
  items: [
    item('documents', 'Stock documents', 'operations', 10),
    item('balances', 'Balances', 'reports', 20),
    item('movements', 'Movements', 'reports', 30),
    item('counts', 'Counts', 'operations', 40),
    item('low-stock', 'Low stock', 'reports', 50),
    item('quick-count', 'Quick count', 'operations', 70, 'StockQuickCount'),
  ],
}

async function renderShell(at = '/instances', stockPermissions: string[] = ['StockRead', 'StockQuickCount']) {
  const { AppShell } = await import('../AppShell')
  const { BrandingProvider } = await import('@/theming/BrandingProvider')
  const { AccessStateProvider } = await import('@/auth/access/AccessContext')
  const { accessState } = await import('@/auth/access/fixtures')
  const ready = accessState('tenantAdmin')
  if (ready.status !== 'ready') throw new Error('fixture is not ready')
  const permissions = [...ready.info.permissions.filter((p) => !p.startsWith('Stock')), ...stockPermissions]
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[at]}>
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

const branch = (name: string) => screen.queryByRole('button', { name })
const findBranch = (name: string) => screen.findByRole('button', { name })
const press = (name: string) => fireEvent.click(screen.getByRole('button', { name }))
const stockLinks = () =>
  screen.queryAllByRole('link').map((a) => a.getAttribute('href') ?? '').filter((h) => h.startsWith('/admin/stock/'))

// The first test pays the cold import of the whole AppShell, which passes the 5 s default on a loaded host.
describe('side menu hierarchy', { timeout: 30_000 }, () => {
  it('R1.2: draws group, sub-group and items, three levels, in the order of the records', async () => {
    getMenu.mockResolvedValue(ANSWER)
    await renderShell()
    const warehouse = await findBranch('Warehouse')
    expect(stockLinks()).toEqual([])
    fireEvent.click(warehouse)
    press('Operations')
    press('Reports')
    expect(stockLinks()).toEqual([
      '/admin/stock/documents', '/admin/stock/counts', '/admin/stock/quick-count',
      '/admin/stock/balances', '/admin/stock/movements', '/admin/stock/low-stock',
    ])
    const inside = document.getElementById(warehouse.getAttribute('aria-controls')!)!
    const reports = within(inside).getByRole('button', { name: 'Reports' })
    const leaves = document.getElementById(reports.getAttribute('aria-controls')!)!
    expect(within(leaves).getByRole('link', { name: 'Balances' })).toBeInTheDocument()
  })

  it('R1.1: the section heading stays a heading and does not fold', async () => {
    getMenu.mockResolvedValue(ANSWER)
    await renderShell()
    await findBranch('Warehouse')
    expect(branch('Work')).toBeNull()
    expect(within(screen.getByTestId('nav-group-work')).getByText('Work')).toBeInTheDocument()
  })

  it.each([
    ['ru', 'Склад'],
    ['kk', 'Қойма'],
  ] as const)('R1.3: the group words come from the records, %s', async (locale, name) => {
    const { useUiLocaleStore } = await import('@/i18n/uiLocaleStore')
    act(() => useUiLocaleStore.getState().setLocale(locale))
    getMenu.mockResolvedValue(ANSWER)
    await renderShell()
    expect(await findBranch(name)).toBeInTheDocument()
  })

  it('R1: a fourth module needs no code here, its groups are drawn from its records', async () => {
    const { buildNavTree } = await import('../NavTree')
    const leaf = (to: string, order: number) => ({ to, label: to, group: 'work' as const, permission: 'InstancesRead' as never, parent: 'x.top', order })
    const tree = buildNavTree([leaf('/b', 20), leaf('/a', 10)], [{ key: 'x.top', order: 10, label: 'Anything' }])
    expect(tree).toHaveLength(1)
    expect(tree[0]).toMatchObject({ kind: 'group', group: { label: 'Anything' }, children: [{ item: { to: '/a' } }, { item: { to: '/b' } }] })
  })

  it('a loop or an unknown parent in an answer does not hang and loses no item', async () => {
    const { buildNavTree } = await import('../NavTree')
    const leaf = (to: string, parent: string) => ({ to, label: to, group: 'work' as const, permission: 'InstancesRead' as never, parent, order: 10 })
    const loop = [{ key: 'a', parent: 'b', order: 10, label: 'A' }, { key: 'b', parent: 'a', order: 10, label: 'B' }]
    const tree = buildNavTree([leaf('/one', 'a'), leaf('/two', 'a'), leaf('/lost', 'nowhere')], loop)
    expect(JSON.stringify(tree)).toContain('/one')
    expect(JSON.stringify(tree)).toContain('/two')
    expect(JSON.stringify(tree)).toContain('/lost')
  })

  it('R1.5: a group is a button, not a link, and says whether it is open', async () => {
    getMenu.mockResolvedValue(ANSWER)
    await renderShell()
    const warehouse = await findBranch('Warehouse')
    expect(warehouse.tagName).toBe('BUTTON')
    expect(warehouse).toHaveAttribute('type', 'button')
    expect(warehouse).not.toHaveAttribute('href')
    expect(warehouse).toHaveAttribute('aria-expanded', 'false')
    fireEvent.click(warehouse)
    expect(warehouse).toHaveAttribute('aria-expanded', 'true')
  })

  it('R1.6: the groups on the way to the current page are open and the others closed', async () => {
    getMenu.mockResolvedValue(ANSWER)
    await renderShell('/admin/stock/balances')
    expect(await findBranch('Warehouse')).toHaveAttribute('aria-expanded', 'true')
    expect(branch('Reports')).toHaveAttribute('aria-expanded', 'true')
    expect(branch('Operations')).toHaveAttribute('aria-expanded', 'false')
    expect(screen.getByRole('link', { name: 'Balances' })).toHaveAttribute('aria-current', 'page')
  })

  it('R1.6: what was opened by hand stays open after another page is opened', async () => {
    getMenu.mockResolvedValue(ANSWER)
    await renderShell()
    await findBranch('Warehouse')
    press('Warehouse')
    press('Operations')
    press('Reports')
    fireEvent.click(screen.getByRole('link', { name: 'Balances' }))
    fireEvent.click(screen.getByRole('link', { name: /Instances|Экземпляры/ }))
    expect(branch('Operations')).toHaveAttribute('aria-expanded', 'true')
    expect(branch('Reports')).toHaveAttribute('aria-expanded', 'true')
  })

  it('R1.6: a group closed by hand opens again when a page inside it is opened', async () => {
    getMenu.mockResolvedValue(ANSWER)
    await renderShell('/admin/stock/balances')
    await findBranch('Reports')
    press('Operations')
    press('Reports')
    expect(branch('Reports')).toHaveAttribute('aria-expanded', 'false')
    fireEvent.click(screen.getByRole('link', { name: 'Counts' }))
    press('Reports')
    fireEvent.click(screen.getByRole('link', { name: 'Movements' }))
    press('Operations')
    expect(branch('Operations')).toHaveAttribute('aria-expanded', 'false')
    expect(branch('Reports')).toHaveAttribute('aria-expanded', 'true')
  })

  it('R1.7: a person who sees only Quick count gets it without a group', async () => {
    getMenu.mockResolvedValue(ANSWER)
    await renderShell('/instances', ['StockQuickCount'])
    expect(await screen.findByRole('link', { name: 'Quick count' })).toBeInTheDocument()
    expect(branch('Warehouse')).toBeNull()
    expect(branch('Operations')).toBeNull()
  })

  it('R1.7: a sub-group with one visible item is drawn as that item under its parent', async () => {
    getMenu.mockResolvedValue({ ...ANSWER, items: ANSWER.items.filter((i) => i.parent === 'stock.reports' || i.key === 'stock.documents') })
    await renderShell()
    fireEvent.click(await findBranch('Warehouse'))
    expect(branch('Operations')).toBeNull()
    expect(branch('Reports')).toHaveAttribute('aria-expanded', 'false')
    expect(stockLinks()).toEqual(['/admin/stock/documents'])
  })

  it('R1.8: items without a parent stay flat, outside every group', async () => {
    getMenu.mockResolvedValue(ANSWER)
    await renderShell()
    await findBranch('Warehouse')
    expect(screen.getByRole('link', { name: 'Instances' }).closest('.lf-sidenav__children')).toBeNull()
  })

  it('F3 (T-5104): a nested entry carries no letter glyph, a top-level entry keeps it', async () => {
    getMenu.mockResolvedValue(ANSWER)
    await renderShell()
    fireEvent.click(await findBranch('Warehouse'))
    fireEvent.click(screen.getByRole('button', { name: 'Reports' }))
    // The stock entries stand under the groups of the module: no icon of their own, so no letter either.
    expect(screen.getByRole('link', { name: 'Balances' }).querySelector('[data-testid="nav-glyph"]')).toBeNull()
    // A top-level entry without an icon of its own keeps its letter.
    expect(screen.getByRole('link', { name: 'Dictionaries' }).querySelector('[data-testid="nav-glyph"]')?.textContent).toBe('D')
  })

  it('R1.9: the collapsed icon rail shows the items as icons, without groups', async () => {
    shell.collapsed = true
    getMenu.mockResolvedValue(ANSWER)
    await renderShell()
    await screen.findByRole('link', { name: 'Balances' })
    expect(document.querySelectorAll('.lf-sidenav__branch')).toHaveLength(0)
    expect(stockLinks()).toHaveLength(6)
    // F3 (T-5104): the rail draws no groups, so the entries keep their letter and stay distinguishable.
    expect(screen.getByRole('link', { name: 'Balances' }).querySelector('[data-testid="nav-glyph"]')?.textContent).toBe('B')
  })

  it('a failed answer draws no module item and no group (T-4711: the web keeps no list of its own)', async () => {
    getMenu.mockRejectedValue(new Error('boom'))
    const client = await renderShell()
    await vi.waitFor(() => expect(client.getQueryState(['tenant', 'tid', 'me', 'modules', 'menu'])?.status).toBe('error'))
    await screen.findByRole('link', { name: 'Instances' })
    expect(document.querySelectorAll('.lf-sidenav__branch')).toHaveLength(0)
    expect(stockLinks()).toEqual([])
  })
})
