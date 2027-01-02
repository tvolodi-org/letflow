// @vitest-environment jsdom
/**
 * T-1522 / D-114(1): the walk. For each role the real AppShell and the real route tree (guards included) render with the
 * role's access set; every link the sidebar shows is opened and the page must be neither the permission-denied page, the
 * access-error page nor the not-found page. Same screens and access sets as the harness screens nav-role-* (shots).
 * Direct URLs stay refused: a storekeeper opening an org page gets the permission-denied page.
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { AppShell } from '../AppShell'
import { appRoutes } from '@/router'
import { REGISTERED_MODULES } from '@/modules/registry'
import { MENU_BASELINE } from '@/test-utils/menuBaseline'
import { ALL_MODULE_IDS, NAV_ROLE_PERMISSIONS, STARTABLE_SAMPLE, type NavRole } from '@/dev/harness/navRoleAccess'
expect.extend(jestDomMatchers)

const auth = {
  session: { tenant_id: 't1', token: 't', display_name: 'Test User', loginSource: null, tenant_slug: 'demo', tenant_display_name: 'Demo', tenant_type: 'production' },
  isAuthenticated: true, isLoading: false, loginSource: null,
  login: async () => undefined, logout: () => undefined, setSession: () => undefined,
  switchTenant: async () => 'ok', switchingToTenantSlug: null,
} as unknown as AuthContextValue

/** T-4631, T-4634: GET /me/menu as the server answers it for every module, so the walk goes through the groups of the
 *  menu: stock as its manifest declares it, each other module with several items under one group, codes and
 *  procurement (one item each) flat. */
const word = (text: string) => ({ en: text, ru: text, kk: text })
const stockItem = (path: string, text: string, parent: 'operations' | 'reports', order: number, permission = 'StockRead') => ({
  key: `stock.${path}`, module: 'stock', parent: `stock.${parent}`, order, route: `/admin/stock/${path}`, permission, label: word(text),
})
const MENU = {
  modules: ['stock'],
  groups: [
    { key: 'stock.warehouse', module: 'stock', order: 10, label: word('Warehouse') },
    { key: 'stock.operations', module: 'stock', parent: 'stock.warehouse', order: 10, label: word('Operations') },
    { key: 'stock.reports', module: 'stock', parent: 'stock.warehouse', order: 20, label: word('Reports') },
  ],
  items: [
    stockItem('documents', 'Stock documents', 'operations', 10),
    stockItem('balances', 'Balances', 'reports', 20),
    stockItem('movements', 'Movements', 'reports', 30),
    stockItem('counts', 'Counts', 'operations', 40),
    stockItem('low-stock', 'Low stock', 'reports', 50),
    stockItem('conclusions', 'Conclusions', 'operations', 60),
    stockItem('quick-count', 'Quick count', 'operations', 70, 'StockQuickCount'),
  ],
}

const MOVED = REGISTERED_MODULES.filter((m) => m.id !== 'stock').map((m) => ({ id: m.id, navItems: MENU_BASELINE[m.id] ?? [] }))
const GROUPED = MOVED.filter((m) => m.navItems.length > 1)
const ALL_MENU = {
  modules: [...MENU.modules, ...MOVED.map((m) => m.id)],
  groups: [...MENU.groups, ...GROUPED.map((m) => ({ key: `${m.id}.group`, module: m.id, order: 10, label: word(`group ${m.id}`) }))],
  items: [
    ...MENU.items,
    ...MOVED.flatMap((m) =>
      m.navItems.map((n, i) => ({
        key: `${m.id}.item_${i}`, module: m.id, ...(GROUPED.includes(m) ? { parent: `${m.id}.group` } : {}),
        order: (i + 1) * 10, route: n.to, permission: n.permission, label: word(n.label),
      }))),
  ],
}

function reply(url: string): Response {
  const body = url.includes('/api/v1/me/menu')
    ? ALL_MENU
    : url.includes('/api/v1/me/modules')
    ? { installed_modules: ALL_MODULE_IDS.map((m) => ({ module_id: m, version: '1' })) }
    : url.includes('/api/v1/definitions/startable')
      ? STARTABLE_SAMPLE
      : { items: [], rows: [], next_cursor: null, count: 0 }
  return new Response(JSON.stringify(body), { status: 200, headers: { 'content-type': 'application/json' } })
}

beforeEach(() => {
  vi.stubGlobal('fetch', vi.fn((input: RequestInfo | URL) => Promise.resolve(reply(String(input instanceof Request ? input.url : input)))))
})
afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
})

function Pages() {
  const children = appRoutes.find((r) => r.path === '/')?.children ?? []
  return useRoutes([{ element: <AppShell />, children }])
}

function mount(role: NavRole, at: string) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AuthContext.Provider value={auth}>
        <AccessStateProvider state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: [...NAV_ROLE_PERMISSIONS[role]] } }}>
          <MemoryRouter initialEntries={[at]}>
            <Pages />
          </MemoryRouter>
        </AccessStateProvider>
      </AuthContext.Provider>
    </QueryClientProvider>,
  )
}

/** The sidebar links of the Main nav, with every group opened first (a closed group draws no links). */
function navLinks(): { href: string; label: string }[] {
  for (;;) {
    const closed = screen.getByRole('navigation', { name: 'Main' }).querySelector('.lf-sidenav__branch[aria-expanded="false"]')
    if (closed == null) break
    fireEvent.click(closed)
  }
  return Array.from(screen.getByRole('navigation', { name: 'Main' }).querySelectorAll('a')).map((a) => ({ href: a.getAttribute('href') ?? '', label: a.textContent ?? '' }))
}

const REFUSED = ['permission-denied', 'access-error', 'not-found-page']

// admin holds the start permission: its fixed and module entries plus the two startable processes (T-3298; T-4249 adds the
// assets settings entry; T-4368 adds the maintenance calendar; T-4409 adds the HR officers entry, which T-4555 removes again with the list it belonged to). T-4774 adds the Dictionaries entry (59). T-4513: Promotion
// Reviews and DLQ left the company administrator's menu (they are tools of the platform now), so the count is two lower.
// REQ-780: the storekeeper (CodesRead) sees Codes, so 13.
// T-4953 adds the two maintenance entries of the classes and the settings (61). T-4957 adds the plans entry (62). T-5732 removes Print templates (61).
const EXPECTED_COUNT: Record<NavRole, number> = { admin: 61, storekeeper: 13, worker: 4, scoped: 2 }

describe('T-1522 walk: every visible sidebar entry opens a page, for each role', () => {
  it.each(['admin', 'storekeeper', 'worker', 'scoped'] as const)('%s', async (role) => {
    const first = mount(role, '/')
    await waitFor(() => expect(navLinks().length).toBe(EXPECTED_COUNT[role]))
    const links = navLinks()
    first.unmount()
    // T-3298: one entry per startable process, only for a role that holds the start permission.
    const starts = (NAV_ROLE_PERMISSIONS[role] as readonly string[]).includes('InstancesStart') ? STARTABLE_SAMPLE.items : []
    expect(links.filter((l) => l.href.startsWith('/start/')).map((l) => l.label).sort()).toEqual(starts.map((e) => e.label.en).sort())
    for (const link of links) {
      const view = mount(role, link.href)
      await waitFor(() => expect(screen.getByRole('navigation', { name: 'Main' })).toBeInTheDocument())
      // let the guards and lazy module routes settle
      await waitFor(() => expect(screen.getByRole('main')).toBeInTheDocument())
      await new Promise((r) => setTimeout(r, 30))
      for (const id of REFUSED) expect(screen.queryByTestId(id), `${role}: ${link.label} (${link.href}) shows ${id}`).toBeNull()
      view.unmount()
    }
  }, 240_000)

  it('negative control: a storekeeper opening an org page directly is refused by the guard', async () => {
    mount('storekeeper', '/admin/org/units')
    await waitFor(() => expect(screen.getByTestId('permission-denied')).toBeInTheDocument())
  })

  it('negative control: a task worker opening Import data directly is refused', async () => {
    mount('worker', '/admin/import')
    await waitFor(() => expect(screen.getByTestId('permission-denied')).toBeInTheDocument())
  })
})
