/** Harness fixtures of the equipment classes (BP-MAINTENANCE-24, M-6): the list with the record open, the list
 *  with no record open, the empty list, the record that is still being read and the record whose read failed.
 *  Invented data only. Own file (one registry line). */
import type { ReactElement } from 'react'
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

const listRoute = (rows: unknown[]): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/maintenance/classes' && method === 'GET',
  reply: (state) => ({ status: 200, body: { rows: state === 'empty' ? [] : rows, next_cursor: null } }),
})

const recordRoute = (mode: RecordMode): FixtureRoute => ({
  match: (path, method) => /\/modules\/maintenance\/classes\/[^/]+$/.test(path) && method === 'GET',
  // The read of the record never answers: the pane keeps its loading skeleton.
  pending: mode === 'pending',
  reply: (_s, path) => {
    if (mode === 'error') {
      return { status: 500, body: { type: 'about:blank', title: 'Fixture error', status: 500 } }
    }
    const id = decodeURIComponent(path.split('/').slice(-1)[0] ?? '')
    const found = CLASSES.find((c) => c.id === id) ?? CLASSES[0]
    return { status: 200, body: { ...found, card_count: 12 } }
  },
})

const routes = (rows: unknown[], mode: RecordMode = 'ok'): FixtureRoute[] => [
  listRoute(rows),
  recordRoute(mode),
]

/** The empty list: the server answers no class at all. */
const emptyRoutes: FixtureRoute[] = [listRoute([])]

const AUTH = { session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession, isAuthenticated: true } as unknown as AuthContextValue
const READER = { status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions: ['MaintenanceRead'] } }
const page = (): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={READER}>
      <div className="lf-main">
        <main className="lf-content lf-content--fluid">
          <MaintenanceClassesPage />
        </main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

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
]
