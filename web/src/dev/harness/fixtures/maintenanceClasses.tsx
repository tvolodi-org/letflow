/** Harness fixtures of the equipment classes (BP-MAINTENANCE-24, M-6): the list with the record open, the list
 *  with no record open, the empty list, the record that is still being read, the record whose read failed, the
 *  form of a new class and the form of a change of a class.
 *  Invented data only. Own file (one registry line). */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import MaintenanceClassesPage from '@/modules/maintenance/MaintenanceClassesPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const CLASSES = [
  {
    id: 'k-1',
    code: 'VAN',
    name: 'Delivery vans',
    active: true,
    plan_status: 'active',
    plan_resumed_on: null,
    created_at: '2026-11-02T08:00:00Z',
    work_types: [
      { key: 'oil', name: 'Oil and filter change', period_value: 30, period_unit: 'day', checklist: 'Drain the oil, check the filter' },
      { key: 'inspection', name: 'Annual technical inspection', period_value: 12, period_unit: 'month', checklist: '' },
    ],
  },
  {
    id: 'k-2',
    code: 'PRESS',
    name: 'Hydraulic presses with a long name for the wrapping check',
    active: false,
    plan_status: 'paused',
    plan_resumed_on: null,
    created_at: '2026-11-04T08:00:00Z',
    work_types: [
      { key: 'seal', name: 'Seal check', period_value: 1, period_unit: 'month', checklist: 'Check the seal of the cylinder' },
    ],
  },
  {
    id: 'k-3',
    code: 'PUMP',
    name: 'Water pumps',
    active: true,
    plan_status: 'ended',
    plan_resumed_on: null,
    created_at: '2026-11-06T08:00:00Z',
    work_types: [],
  },
]

/** What the read of one class answers: the class, nothing yet, or a failure. */
type RecordMode = 'ok' | 'pending' | 'error'

/** Twenty work types: the widest list the server accepts — the form of a change at 390 px. */
const MANY_WORKS = Array.from({ length: 20 }, (_, i) => ({
  key: `work_${i + 1}`,
  name: `Work number ${i + 1} of the class`,
  period_value: i % 2 === 0 ? 30 : 12,
  period_unit: i % 2 === 0 ? ('day' as const) : ('month' as const),
  checklist: i === 0 ? 'Check the oil level, the filter and the belt of the machine' : '',
}))

const listRoute = (rows: unknown[]): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/maintenance/classes' && method === 'GET',
  reply: (state) => ({ status: 200, body: { rows: state === 'empty' ? [] : rows, next_cursor: null } }),
})

const recordRoute = (mode: RecordMode, rows: unknown[] = CLASSES): FixtureRoute => ({
  match: (path, method) => /\/modules\/maintenance\/classes\/[^/]+$/.test(path) && method === 'GET',
  // The read of the record never answers: the pane keeps its loading skeleton.
  pending: mode === 'pending',
  reply: (_s, path) => {
    if (mode === 'error') {
      return { status: 500, body: { type: 'about:blank', title: 'Fixture error', status: 500 } }
    }
    const id = decodeURIComponent(path.split('/').slice(-1)[0] ?? '')
    const list = rows as Record<string, unknown>[]
    const found = list.find((c) => c['id'] === id) ?? list[0] ?? {}
    return { status: 200, body: { ...found, card_count: 12 } }
  },
})

/** The write of a class: the harness answers a save with the class that was sent. */
const writeRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/modules/maintenance/classes') && method !== 'GET',
  reply: (_s, _path, body) => ({ status: 200, body: { ...CLASSES[0], ...(body as Record<string, unknown>) } }),
}

const routes = (rows: unknown[], mode: RecordMode = 'ok'): FixtureRoute[] => [
  listRoute(rows),
  recordRoute(mode, rows),
  writeRoute,
]

/** The empty list: the server answers no class at all. */
const emptyRoutes: FixtureRoute[] = [listRoute([])]

const AUTH = { session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession, isAuthenticated: true } as unknown as AuthContextValue
const READER = { status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions: ['MaintenanceRead'] } }
/** The planner of the maintenance: the screen offers the new class and the change of a class. */
const PLANNER = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['MaintenanceRead', 'MaintenancePlanManage'] },
}
const withAuth = (screen: ReactElement, state = READER): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={state}>
      <div className="lf-main">
        <main className="lf-content lf-content--fluid">{screen}</main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)
const page = (): ReactElement => withAuth(<MaintenanceClassesPage />)

/** Harness only: clicks the element with this test id once it exists (a shot cannot click). */
function ClickTestId({ id, children }: { id: string; children: ReactElement }): ReactElement {
  useEffect(() => {
    const timer = window.setInterval(() => {
      const el = document.querySelector<HTMLElement>(`[data-testid="${id}"]`)
      if (el) {
        el.click()
        window.clearInterval(timer)
      }
    }, 150)
    return () => window.clearInterval(timer)
  }, [id])
  return children
}

export const maintenanceClassesScreens: HarnessScreen[] = [
  // The list with the record of the first class open in its pane (the rule 2a).
  { name: 'maintenance-classes', initialPath: '/classes/k-1', routePattern: 'classes/:id', routes: routes(CLASSES), render: page },
  // The list with rows and NO record open: the first view of the screen on a phone (under 900 px the list
  // comes first and a record replaces it only when one is open).
  { name: 'maintenance-classes-list', initialPath: '/classes', routePattern: 'classes', routes: routes(CLASSES), render: page },
  { name: 'maintenance-classes-empty', initialPath: '/classes', routePattern: 'classes', routes: emptyRoutes, render: page },
  // The record of the open class is still being read: the pane shows its skeleton.
  { name: 'maintenance-classes-loading', initialPath: '/classes/k-1', routePattern: 'classes/:id', routes: routes(CLASSES, 'pending'), render: page },
  // The read of the open class failed: the pane shows the banner and the retry.
  { name: 'maintenance-classes-error', initialPath: '/classes/k-1', routePattern: 'classes/:id', routes: routes(CLASSES, 'error'), render: page },
  // The form of a new class in the pane of the list (the rule 2a).
  {
    name: 'maintenance-class-new',
    initialPath: '/classes/new',
    routePattern: 'classes/new',
    routes: routes(CLASSES),
    render: () => withAuth(<MaintenanceClassesPage newClass />, PLANNER),
  },
  // The form of a change of a class, with the widest list the server accepts (twenty work types): the
  // pane of the record turns into the form.
  {
    name: 'maintenance-class-edit',
    initialPath: '/classes/k-1',
    routePattern: 'classes/:id',
    routes: routes([{ ...CLASSES[0], work_types: MANY_WORKS }]),
    render: () =>
      withAuth(
        <ClickTestId id="class-edit">
          <MaintenanceClassesPage />
        </ClickTestId>,
        PLANNER,
      ),
  },
]
