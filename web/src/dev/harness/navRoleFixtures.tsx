/** Harness screens of the role-based sidebar (T-1522): nav-role-admin | storekeeper | worker | scoped. Each renders the real
 *  AppShell + route tree for that role's access set (navRoleAccess.ts, pinned to the permission matrix). Unmatched /api/ reads
 *  answer an empty 200 list, so a denied page can only come from a guard. Lazy: the shell's import chain reads `window`. */
import { lazy, Suspense } from 'react'
import type { FixtureRoute, HarnessScreen } from './types'
import { ALL_MODULE_IDS, STARTABLE_SAMPLE, type NavRole } from './navRoleAccess'
import type { DrawerStep } from './navRoleShell'

const Shell = lazy(() => import('./navRoleShell'))

const routes: FixtureRoute[] = [
  { match: (p) => p === '/health', reply: () => ({ status: 200, body: { status: 'ok' } }) },
  { match: (p) => p === '/api/v1/me/modules', reply: () => ({ status: 200, body: { installed_modules: ALL_MODULE_IDS.map((m) => ({ module_id: m, version: '1' })) } }) },
  { match: (p) => p === '/api/v1/definitions/startable', reply: () => ({ status: 200, body: STARTABLE_SAMPLE }) },
  { match: (p) => p.startsWith('/api/'), reply: () => ({ status: 200, body: { items: [], rows: [], next_cursor: null, count: 0 } }) },
]

const screen = (role: NavRole): HarnessScreen => {
  const name = `nav-role-${role}`
  return { name, routes, render: ({ state }) => <Suspense fallback={null}><Shell screen={name} role={role} state={state} /></Suspense> }
}

/** T-2216: phone drawer on the page that is already shown (Instances). `nav-drawer-open` = menu opened; `nav-drawer-tapped` =
 *  the entry of the shown page tapped afterwards, the drawer closed and the page visible. Same real AppShell and route tree. */
const drawerScreen = (name: string, drawer: 'open' | 'tapped'): HarnessScreen => ({
  name,
  routes,
  render: ({ state }) => <Suspense fallback={null}><Shell screen={name} role="admin" state={state} at="/instances" drawer={drawer} /></Suspense>,
})

/** T-2239: a page a role opens from the menu, shown inside the real shell (phone: drawer tapped, page visible). The storekeeper
 *  opens Quick count (StockQuickCount) and sees Balances without the Excel load button (StockWorkbookApply is administrators only). */
const pageScreen = (name: string, role: NavRole, at: string): HarnessScreen => ({
  name,
  routes,
  render: ({ state }) => <Suspense fallback={null}><Shell screen={name} role={role} state={state} at={at} drawer="tapped" /></Suspense>,
})

/** T-3298: the start page a process entry of the menu opens, inside the real shell. `-menu` keeps the phone drawer open on
 *  it; `-loading` never gets the list, `-error` gets a failed read, `-cut` a list the server cut (drawer open);
 *  `-blocked` and `-missing` are the other answers. A page with no menu entry keeps the drawer closed. */
const startScreen = (name: string, process: string, drawer: DrawerStep, startable?: Omit<FixtureRoute, 'match'>): HarnessScreen => ({
  name,
  routes: startable ? [{ match: (p) => p === '/api/v1/definitions/startable', ...startable }, ...routes] : routes,
  render: ({ state }) => <Suspense fallback={null}><Shell screen={name} role="admin" state={state} at={`/start/${process}`} drawer={drawer} /></Suspense>,
})

export const navRoleScreens: HarnessScreen[] = [
  startScreen('nav-start', 'leave_request', 'tapped'),
  startScreen('nav-start-menu', 'leave_request', 'open'),
  startScreen('nav-start-blocked', 'vendor_review', 'tapped'),
  startScreen('nav-start-missing', 'not_listed', 'none'),
  startScreen('nav-start-loading', 'leave_request', 'none', { pending: true, reply: () => ({ status: 200, body: STARTABLE_SAMPLE }) }),
  startScreen('nav-start-error', 'leave_request', 'none', { reply: () => ({ status: 500, body: { title: 'error' } }) }),
  startScreen('nav-start-cut', 'leave_request', 'open', { reply: () => ({ status: 200, body: { ...STARTABLE_SAMPLE, truncated: true } }) }),
  ...(['admin', 'storekeeper', 'worker', 'scoped'] as const).map(screen),
  drawerScreen('nav-drawer-open', 'open'),
  drawerScreen('nav-drawer-tapped', 'tapped'),
  pageScreen('nav-role-storekeeper-quick-count', 'storekeeper', '/admin/stock/quick-count'),
  pageScreen('nav-role-storekeeper-balances', 'storekeeper', '/admin/stock/balances'),
  pageScreen('nav-role-admin-balances', 'admin', '/admin/stock/balances'),
]
