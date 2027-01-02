// @vitest-environment jsdom
/** T-4630 (slice 1 of docs/bp/platform-side-menu.md): the shell takes a moved module's menu items from
 *  GET /api/v1/me/menu. T-4711: the web keeps no list of its own for a module: while the answer is missing or failed,
 *  and for a module the answer does not name, no module item is drawn (the core entries stay). */
import { afterEach, describe, expect, it, vi } from 'vitest'
import { render, screen, cleanup, act, fireEvent } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import type { MenuResponse } from '@/api/me'
import type { AccessFixtureName } from '@/auth/access/fixtures'
import { MENU_BASELINE } from '@/test-utils/menuBaseline'

expect.extend(jestDomMatchers)

const getMenu = vi.hoisted(() => vi.fn())
const installed = vi.hoisted(() => ({ ids: ['stock', 'org'] }))
vi.mock('@/api/me', () => ({
  meApi: {
    getMenu,
    listInstalledModules: () => Promise.resolve({ installed_modules: installed.ids.map((module_id) => ({ module_id, version: '1.0.0' })) }),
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
  installed.ids = ['stock', 'org']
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

  it('a module the answer does not name has no entry (the web keeps no list of its own)', async () => {
    getMenu.mockResolvedValue(ANSWER)
    const orgItems = MENU_BASELINE.org
    await renderShell('tenantAdmin', ['StockRead', 'StockQuickCount', ...orgItems.map((n) => n.permission)])
    await screen.findByRole('link', { name: 'Documents from server' })
    const hrefs = screen.getAllByRole('link').map((a) => a.getAttribute('href'))
    expect(orgItems.length).toBeGreaterThan(0)
    for (const { to } of orgItems) expect(hrefs).not.toContain(to)
    expect(hrefs).toContain('/instances')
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

  // T-4634 (slice 5): every module declares records. The groups stand in the order of the modules.
  const GROUPED: [string, string, string][] = [
    ['exam', 'Экзамены', 'Емтихандар'],
    ['org', 'Организация', 'Ұйым'],
    ['locations', 'Места хранения', 'Сақтау орындары'],
    ['catalog_items', 'Каталог', 'Каталог'],
    ['stock', 'Склад', 'Қойма'],
    ['assets', 'Активы', 'Активтер'],
    ['maintenance', 'Обслуживание', 'Қызмет көрсету'],
    ['hr', 'Кадры', 'Кадрлар'],
  ]
  function allModules(): MenuResponse {
    const word = (ru: string, kk: string) => ({ en: ru, ru, kk })
    // The answer lists the modules in the company's order, not the menu's: reversed here on purpose.
    const answered = [...GROUPED].reverse()
    return {
      modules: answered.map(([id]) => id),
      groups: answered.map(([id, ru, kk]) => ({ key: `${id}.group`, module: id, order: 10, label: word(ru, kk) })),
      items: answered.flatMap(([id]) =>
        [1, 2].map((n) => ({ key: `${id}.item_${n}`, module: id, parent: `${id}.group`, order: n * 10, route: `/admin/${id}/screen-${n}`, permission: 'StockRead', label: word(`${id} ${n}`, `${id} ${n}`) }))),
    }
  }

  it.each(['ru', 'kk'] as const)('a company with all modules: one group per module, in the registry order, in %s', async (locale) => {
    const { useUiLocaleStore } = await import('@/i18n/uiLocaleStore')
    act(() => useUiLocaleStore.getState().setLocale(locale))
    installed.ids = GROUPED.map(([id]) => id)
    getMenu.mockResolvedValue(allModules())
    await renderShell()
    const expected = GROUPED.map(([, ru, kk]) => (locale === 'ru' ? ru : kk))
    const groupWords = () =>
      Array.from(document.querySelectorAll('.lf-sidenav__branch')).map((b) => b.textContent)
    // REQ-945: the section Company administration draws its own groups as branches too, after the groups of the
    // modules. A group with exactly one visible item is drawn as that item, without the name of the group (R1.7).
    const moduleWords = () => groupWords().filter((w) => expected.includes(w))
    const adminWords = () => groupWords().filter((w) => !expected.includes(w))
    await vi.waitFor(() => expect(moduleWords()).toEqual(expected))
    // The groups of Company administration this person sees with more than one item: People and access (Users,
    // Groups), Integrations (Webhooks, Tokens), System (Audit, Process metrics, Metrics, Module lifecycle, Solution
    // Packs). Reference data holds Dictionaries only.
    expect(adminWords()).toEqual(
      locale === 'ru'
        ? ['Люди и доступ', 'Интеграции', 'Система']
        : ['Адамдар және қолжетімділік', 'Интеграциялар', 'Жүйе'],
    )
    // T-5732: the Print templates screen is removed. It was the only item of Documents and print here, so it was
    // drawn without its group name; no link leads to its address now.
    expect(document.querySelectorAll('a[href="/admin/print-templates"]')).toHaveLength(0)
    // Closed groups draw none of their links.
    expect(document.querySelectorAll('a[href*="/screen-"]')).toHaveLength(0)
  })

  it('with a failed answer no module item is drawn and the core entries stay', async () => {
    getMenu.mockRejectedValue(new Error('boom'))
    const client = await renderShell()
    await vi.waitFor(() => expect(client.getQueryState(['tenant', 'tid', 'me', 'modules', 'menu'])?.status).toBe('error'))
    await screen.findByRole('link', { name: 'Running processes' })
    expect(stockLinks()).toEqual([])
    // The load-error state says so and offers a retry that brings the items back.
    expect(await screen.findByTestId('nav-module-menu-failed')).toBeInTheDocument()
    expect(screen.getByRole('alert')).toHaveAttribute('data-tone', 'danger')
    getMenu.mockResolvedValue(ANSWER)
    fireEvent.click(screen.getByRole('button', { name: 'Retry' }))
    await screen.findByRole('link', { name: 'Documents from server' })
    expect(screen.queryByTestId('nav-module-menu-failed')).not.toBeInTheDocument()
  })

  it('while the answer is loading the shell says so', async () => {
    getMenu.mockReturnValue(new Promise(() => {}))
    await renderShell()
    expect(await screen.findByTestId('nav-module-menu-loading')).toBeInTheDocument()
    expect(screen.getAllByTestId('skeleton').length).toBeGreaterThan(0)
    expect(stockLinks()).toEqual([])
  })
})
