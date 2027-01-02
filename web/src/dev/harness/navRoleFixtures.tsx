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
  // No /api/v1/me/menu route: the catch-all answer below has no `modules` key, so these screens draw NO module
  // entry (the web has no module list of its own since T-4711), only the platform's own items.
  { match: (p) => p.startsWith('/api/'), reply: () => ({ status: 200, body: { items: [], rows: [], next_cursor: null, count: 0 } }) },
]

const screen = (role: NavRole): HarnessScreen => {
  const name = `nav-role-${role}`
  return { name, routes, render: ({ state }) => <Suspense fallback={null}><Shell screen={name} role={role} state={state} /></Suspense> }
}

/** T-4513: the platform operator's side bar. The access set is the platform tenant's own (the product's platform access
 *  fixture), so the group Platform is visible and holds the platform tools - Promotion Reviews and DLQ among them. The
 *  role's own set does not apply to this screen: the `platform` flag replaces it. */
const platformScreen = (name: string): HarnessScreen => ({
  name,
  routes,
  render: ({ state }) => <Suspense fallback={null}><Shell screen={name} role="admin" state={state} platform /></Suspense>,
})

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

/** T-3300: the Start action. The start page after a press of its button (`-starting` never gets the answer, `-failed` is
 *  refused), the Start button of the instance and definition pages (the supplier check cannot be started now), and the
 *  first task a start opens. */
const startGraph = { nodes: [], edges: [] }
const startActionRoutes = (process: string): FixtureRoute[] => [
  { match: (p) => p === '/api/v1/instances/inst-1', reply: () => ({ status: 200, body: { instance_id: 'inst-1', definition_id: 'def-1', status: 'ACTIVE', current_nodes: ['form'], definition_snapshot: startGraph, variables: {}, started_at: '2026-11-29T09:00:00Z' } }) },
  { match: (p) => p === '/api/v1/definitions/def-1', reply: () => ({ status: 200, body: { id: 'def-1', name: process, version: '1.0.0', status: 'ACTIVE', graph: startGraph, created_at: '2026-11-20T09:00:00Z', updated_at: '2026-11-20T09:00:00Z' } }) },
  { match: (p) => p === '/api/v1/tasks/task-1', reply: () => ({ status: 200, body: { id: 'task-1', instance_id: 'inst-1', token_id: 'k', node_id: 'form', node_name: 'Leave details', definition_name: 'leave_request', status: 'PENDING', assignee_type: 'STARTER', is_starter: true, created_at: '2026-11-29T09:00:00Z', form_schema: { type: 'object', required: ['reason'], properties: { reason: { type: 'string', title: 'Reason' }, days: { type: 'number', title: 'Days' } } } } }) },
  { match: (p) => p.endsWith('/history') || p.endsWith('/timeline'), reply: () => ({ status: 200, body: { items: [], next_cursor: null, count: 0 } }) },
]
const actionScreen = (name: string, at: string, opts: { process?: string; click?: string; start?: Omit<FixtureRoute, 'match'> } = {}): HarnessScreen => ({
  name,
  routes: [
    ...(opts.start ? [{ match: (p: string, m: string) => p === '/api/v1/instances' && m === 'POST', ...opts.start }] : []),
    ...startActionRoutes(opts.process ?? 'leave_request'),
    ...routes,
  ],
  render: ({ state }) => <Suspense fallback={null}><Shell screen={name} role="admin" state={state} at={at} drawer="none" click={opts.click} /></Suspense>,
})
const pressStart = '[data-testid="start-entry-button"]'

/** T-5732: Official forms, the target of the old Print templates address, inside the real shell (the group of the menu that
 *  held the removed entry is open). `-menu` keeps the phone drawer open; `-denied` is a role without the permission. */
const formsScreen = (name: string, role: NavRole, drawer: 'open' | 'tapped'): HarnessScreen => ({
  name,
  routes,
  render: ({ state }) => <Suspense fallback={null}><Shell screen={name} role={role} state={state} at="/admin/official-forms" drawer={drawer} /></Suspense>,
})

export const navRoleScreens: HarnessScreen[] = [
  formsScreen('nav-forms', 'admin', 'tapped'),
  formsScreen('nav-forms-menu', 'admin', 'open'),
  formsScreen('nav-forms-denied', 'worker', 'tapped'),
  actionScreen('start-action-starting', '/start/leave_request', { click: pressStart, start: { pending: true, reply: () => ({ status: 201, body: {} }) } }),
  actionScreen('start-action-failed', '/start/leave_request', { click: pressStart, start: { reply: () => ({ status: 404, body: { title: 'not found' } }) } }),
  actionScreen('start-action-instance', '/instances/inst-1'),
  actionScreen('start-action-instance-blocked', '/instances/inst-1', { process: 'vendor_review' }),
  actionScreen('start-action-definition', '/definitions/def-1'),
  actionScreen('start-action-definition-blocked', '/definitions/def-1', { process: 'vendor_review' }),
  actionScreen('start-action-task', '/tasks?task=task-1'),
  startScreen('nav-start', 'leave_request', 'tapped'),
  startScreen('nav-start-menu', 'leave_request', 'open'),
  startScreen('nav-start-blocked', 'vendor_review', 'tapped'),
  startScreen('nav-start-missing', 'not_listed', 'none'),
  startScreen('nav-start-loading', 'leave_request', 'none', { pending: true, reply: () => ({ status: 200, body: STARTABLE_SAMPLE }) }),
  startScreen('nav-start-error', 'leave_request', 'none', { reply: () => ({ status: 500, body: { title: 'error' } }) }),
  startScreen('nav-start-cut', 'leave_request', 'open', { reply: () => ({ status: 200, body: { ...STARTABLE_SAMPLE, truncated: true } }) }),
  ...(['admin', 'storekeeper', 'worker', 'scoped'] as const).map(screen),
  platformScreen('nav-role-platform'),
  drawerScreen('nav-drawer-open', 'open'),
  drawerScreen('nav-drawer-tapped', 'tapped'),
  pageScreen('nav-role-storekeeper-quick-count', 'storekeeper', '/admin/stock/quick-count'),
  pageScreen('nav-role-storekeeper-balances', 'storekeeper', '/admin/stock/balances'),
  pageScreen('nav-role-admin-balances', 'admin', '/admin/stock/balances'),
]
