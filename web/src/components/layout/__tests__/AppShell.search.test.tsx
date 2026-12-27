// @vitest-environment jsdom
/** T-4632 (slice 3 of docs/bp/platform-side-menu.md): the quick search over the side menu, requirements R2.2 to R2.9,
 *  through the real AppShell with a stubbed GET /api/v1/me/menu. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import { render, screen, cleanup, act, fireEvent, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useLocation } from 'react-router-dom'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import type { MenuResponse } from '@/api/me'
import type { UiLocale } from '@/i18n/uiLocaleStore'

expect.extend(jestDomMatchers)

const getMenu = vi.hoisted(() => vi.fn())
const shell = vi.hoisted(() => ({ collapsed: false }))
vi.mock('@/api/me', () => ({
  meApi: {
    getMenu,
    listInstalledModules: () => Promise.resolve({ installed_modules: [{ module_id: 'stock', version: '0.30.0' }] }),
  },
}))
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
  localStorage.clear()
  const { resetDefaultLayoutStore } = await import('@/hooks/useLayoutPrefs')
  resetDefaultLayoutStore()
  const { useUiLocaleStore } = await import('@/i18n/uiLocaleStore')
  act(() => useUiLocaleStore.getState().setLocale('en'))
})

const words = (en: string, ru: string, kk: string) => ({ en, ru, kk })
const item = (path: string, label: ReturnType<typeof words>, parent: string, order: number) => ({
  key: `stock.${path}`, module: 'stock', parent: `stock.${parent}`, order, route: `/admin/stock/${path}`, permission: 'StockRead', label,
})
const ANSWER: MenuResponse = {
  modules: ['stock'],
  groups: [
    { key: 'stock.warehouse', module: 'stock', order: 10, label: words('Warehouse', 'Склад', 'Қойма') },
    { key: 'stock.operations', module: 'stock', parent: 'stock.warehouse', order: 10, label: words('Operations', 'Операции', 'Операциялар') },
    { key: 'stock.reports', module: 'stock', parent: 'stock.warehouse', order: 20, label: words('Reports', 'Отчёты', 'Есептер') },
  ],
  items: [
    item('documents', words('Stock documents', 'Складские документы', 'Қойма құжаттары'), 'operations', 10),
    item('counts', words('Counts', 'Инвентаризации', 'Түгендеулер'), 'operations', 20),
    item('balances', words('Balances', 'Остатки', 'Қалдықтар'), 'reports', 10),
    item('movements', words('Movements', 'Движения', 'Қозғалыстар'), 'reports', 20),
  ],
}

function Where() {
  return <output data-testid="where">{useLocation().pathname}</output>
}

async function renderShell(at = '/nowhere') {
  getMenu.mockResolvedValue(ANSWER)
  if (shell.collapsed) localStorage.setItem('lf.prefs.ui.layout.v1.anon', JSON.stringify({ v: 1, shell: { sidenav: { collapsed: true } }, screens: {} }))
  const { resetDefaultLayoutStore } = await import('@/hooks/useLayoutPrefs')
  resetDefaultLayoutStore()
  const { AppShell } = await import('../AppShell')
  const { BrandingProvider } = await import('@/theming/BrandingProvider')
  const { AccessStateProvider } = await import('@/auth/access/AccessContext')
  const { accessState } = await import('@/auth/access/fixtures')
  const ready = accessState('tenantAdmin')
  if (ready.status !== 'ready') throw new Error('fixture is not ready')
  const permissions = [...ready.info.permissions, 'StockRead'] as typeof ready.info.permissions
  render(
    <AccessStateProvider state={{ status: 'ready', info: { ...ready.info, permissions } }}>
      <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
        <BrandingProvider>
          <MemoryRouter initialEntries={[at]}>
            <AppShell />
            <Where />
          </MemoryRouter>
        </BrandingProvider>
      </QueryClientProvider>
    </AccessStateProvider>,
  )
  // The stock records are drawn: the Warehouse group is there (not in the rail, which has no groups).
  if (!shell.collapsed) await screen.findByTestId('nav-branch-stock.warehouse')
}

const sidenav = () => within(screen.getByTestId('sidenav'))
const field = () => sidenav().getByTestId('nav-search-input') as HTMLInputElement
const type = (text: string) => fireEvent.change(field(), { target: { value: text } })
/** REQ-957: the button that opens the drawer of the side menu. Its accessible name is the word of the shell
 *  ('Open menu' while it is closed), and the name is exact: the trigger of the menu of the person carries
 *  the word 'Account menu' in its own accessible name, so a loose name would match two buttons. */
const drawerButton = () => screen.getByRole('button', { name: 'Open menu', expanded: false })
const links = () =>
  Array.from(screen.getByTestId('sidenav').querySelectorAll<HTMLAnchorElement>('nav a.lf-sidenav__item'))
    .filter((a) => a.closest('[hidden]') == null)
    .map((a) => a.getAttribute('href'))
const locale = async (code: UiLocale) => {
  const { useUiLocaleStore } = await import('@/i18n/uiLocaleStore')
  act(() => useUiLocaleStore.getState().setLocale(code))
}

// The first test pays the cold import of the whole AppShell, which passes the 5 s default on a loaded host.
describe('the search over the side menu', { timeout: 30_000 }, () => {
  it('R2.1 the field is between the company name and the links, outside the part that scrolls', async () => {
    await renderShell()
    const nav = sidenav().getByRole('navigation')
    expect(nav).not.toContainElement(field())
    expect(field().compareDocumentPosition(nav) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    const brand = screen.getByTestId('sidenav').querySelector('.lf-sidenav__brand')!
    expect(brand.compareDocumentPosition(field()) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
  })

  it('R2.3 a matching link is drawn under its open parents, and nothing else is', async () => {
    await renderShell()
    type('balanc')
    expect(links()).toEqual(['/admin/stock/balances'])
    expect(sidenav().getByTestId('nav-branch-stock.warehouse')).toHaveAttribute('aria-expanded', 'true')
    expect(sidenav().getByTestId('nav-branch-stock.reports')).toHaveAttribute('aria-expanded', 'true')
    expect(sidenav().queryByTestId('nav-branch-stock.operations')).toBeNull()
  })

  it('R2.3 a match on the name of a group keeps the whole group', async () => {
    await renderShell()
    type('operat')
    expect(links()).toEqual(['/admin/stock/documents', '/admin/stock/counts'])
  })

  it('R2.3 a section heading with no match is not shown', async () => {
    await renderShell()
    expect(sidenav().getByTestId('nav-group-tenantAdmin')).toBeVisible()
    type('balanc')
    expect(sidenav().getByTestId('nav-group-tenantAdmin')).not.toBeVisible()
    expect(sidenav().getByTestId('nav-group-work')).toBeVisible()
  })

  it('a group of the results can be closed by hand, and the next text opens it again', async () => {
    await renderShell()
    type('balanc')
    fireEvent.click(sidenav().getByTestId('nav-branch-stock.reports'))
    expect(links()).toEqual([])
    type('balance')
    expect(links()).toEqual(['/admin/stock/balances'])
  })

  it('R2.2 it matches the words of the language in use and not the other two', async () => {
    await renderShell()
    await locale('ru')
    type('balances')
    expect(links()).toEqual([])
    type('ОСТАТ')
    expect(links()).toEqual(['/admin/stock/balances'])
    type('отчеты')
    // "е" finds "ё": the platform's own "Отчёты" link and the stock group of the same name with everything in it.
    expect(links()).toEqual(['/reports', '/admin/stock/balances', '/admin/stock/movements'])
  })

  it('R2.2 it matches the translated words of a platform item', async () => {
    await renderShell()
    await locale('ru')
    type('пользовател')
    expect(links()).toEqual(['/admin/users'])
  })

  it.each([
    ['en', 'zzzz', 'Nothing found', 'Search the menu'],
    ['ru', 'яяяя', 'Ничего не найдено', 'Поиск по меню'],
    ['kk', 'яяяя', 'Ештеңе табылмады', 'Мәзірден іздеу'],
  ] as const)('R2.4 %s: with no match the menu says so', async (code, text, nothing, placeholder) => {
    await renderShell()
    await locale(code)
    expect(field()).toHaveAttribute('placeholder', placeholder)
    expect(sidenav().queryByTestId('nav-search-empty')).toBeNull()
    type(text)
    expect(links()).toEqual([])
    expect(sidenav().getByTestId('nav-search-empty')).toHaveTextContent(nothing)
  })

  it('R2.2 kk: a stock link is found by its Kazakh words', async () => {
    await renderShell()
    await locale('kk')
    type('қалдық')
    expect(links()).toEqual(['/admin/stock/balances'])
  })

  it('R2.5 it narrows only what the person has, and sends no request', async () => {
    await renderShell()
    const calls = getMenu.mock.calls.length
    type('tenants')
    expect(links()).toEqual([])
    expect(getMenu.mock.calls.length).toBe(calls)
  })

  it('R2.6 Arrow Down goes from the field to the first link, the arrows move between links and back to the field', async () => {
    await renderShell()
    type('operat')
    field().focus()
    fireEvent.keyDown(field(), { key: 'ArrowDown' })
    const first = sidenav().getByText('Stock documents').closest('a')!
    const second = sidenav().getByText('Counts').closest('a')!
    expect(first).toHaveFocus()
    fireEvent.keyDown(first, { key: 'ArrowDown' })
    expect(second).toHaveFocus()
    fireEvent.keyDown(second, { key: 'ArrowUp' })
    expect(first).toHaveFocus()
    fireEvent.keyDown(first, { key: 'ArrowUp' })
    expect(field()).toHaveFocus()
  })

  it('R2.6 the field is in the Tab order', async () => {
    await renderShell()
    expect(field().tabIndex).toBe(0)
  })

  it('R2.6 Enter in the field opens the first shown link', async () => {
    await renderShell()
    type('movem')
    fireEvent.keyDown(field(), { key: 'Enter' })
    expect(screen.getByTestId('where')).toHaveTextContent('/admin/stock/movements')
  })

  it('R2.6 Enter with no match opens nothing', async () => {
    await renderShell()
    type('zzzz')
    fireEvent.keyDown(field(), { key: 'Enter' })
    expect(screen.getByTestId('where')).toHaveTextContent('/nowhere')
  })

  it('R2.6 Escape clears the text first and closes the drawer only with an empty field', async () => {
    await renderShell()
    fireEvent.click(drawerButton())
    expect(screen.getByTestId('nav-scrim')).toBeInTheDocument()
    type('bal')
    fireEvent.keyDown(field(), { key: 'Escape' })
    expect(field().value).toBe('')
    expect(screen.getByTestId('nav-scrim')).toBeInTheDocument()
    fireEvent.keyDown(field(), { key: 'Escape' })
    expect(screen.queryByTestId('nav-scrim')).toBeNull()
  })

  it('R2.7 the number of results is announced only after the person stops typing', async () => {
    await renderShell()
    type('operat')
    const status = sidenav().getByTestId('nav-search-status')
    expect(status).toHaveAttribute('role', 'status')
    expect(status).toHaveTextContent('')
    await waitFor(() => expect(status).toHaveTextContent('Found: 2'), { timeout: 2000 })
  })

  it('R2.8 opening a page from the menu clears the text', async () => {
    await renderShell()
    type('balanc')
    fireEvent.click(sidenav().getByText('Balances'))
    expect(screen.getByTestId('where')).toHaveTextContent('/admin/stock/balances')
    expect(field().value).toBe('')
  })

  it('R2.8 after clearing, the tree is as it was before typing', async () => {
    await renderShell()
    fireEvent.click(sidenav().getByTestId('nav-branch-stock.warehouse'))
    fireEvent.click(sidenav().getByTestId('nav-branch-stock.reports'))
    const before = links()
    expect(before).toContain('/admin/stock/balances')
    expect(before).not.toContain('/admin/stock/counts')
    type('users')
    type('')
    expect(links()).toEqual(before)
    expect(sidenav().getByTestId('nav-branch-stock.operations')).toHaveAttribute('aria-expanded', 'false')
  })

  it('R2.9 the rail has a search icon and no field; pressing it expands the menu with the cursor in the field', async () => {
    shell.collapsed = true
    await renderShell()
    expect(sidenav().queryByTestId('nav-search-input')).toBeNull()
    const open = sidenav().getByTestId('nav-search-open')
    expect(open).toHaveAccessibleName('Search the menu')
    fireEvent.click(open)
    await waitFor(() => expect(field()).toHaveFocus())
  })

  it('390 px: the field does not take the cursor when the drawer opens', async () => {
    await renderShell()
    fireEvent.click(drawerButton())
    expect(field()).not.toHaveFocus()
  })
})
