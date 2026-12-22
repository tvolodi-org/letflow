/** Harness fixtures of the plans screen (BP-MAINTENANCE-26, M-7 B): the plan of every equipment class with its
 *  status actions, and the same table for a reader without MaintenancePlanManage. Invented data only.
 *  Own file (one registry line). */
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import MaintenancePlansPage from '@/modules/maintenance/MaintenancePlansPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const work = (key: string, name: string, period: number, unit: 'day' | 'month') => ({
  key,
  name,
  period_value: period,
  period_unit: unit,
  checklist: '',
})

const CLASSES = [
  {
    id: 'k-1',
    code: 'VAN',
    name: 'Delivery vans',
    active: true,
    plan_status: 'active',
    plan_resumed_on: '2026-08-03',
    work_types: [
      work('oil', 'Oil and filter change', 90, 'day'),
      work('inspection', 'Annual technical inspection', 12, 'month'),
    ],
    created_at: '2026-06-01T09:00:00Z',
  },
  {
    id: 'k-2',
    code: 'PRESS',
    name: 'Hydraulic presses',
    active: true,
    plan_status: 'paused',
    plan_resumed_on: null,
    work_types: [work('hydraulics', 'Hydraulics check', 30, 'day')],
    created_at: '2026-06-02T09:00:00Z',
  },
  {
    id: 'k-3',
    code: 'COMPR',
    name: 'Compressors',
    active: true,
    plan_status: 'ended',
    plan_resumed_on: null,
    work_types: [work('belt', 'Belt and filter change', 60, 'day')],
    created_at: '2026-06-03T09:00:00Z',
  },
]

const routes: FixtureRoute[] = [
  {
    match: (path, method) => path.startsWith('/api/v1/modules/maintenance/classes') && method === 'GET',
    // The screen pages the list: the server answers at most 50 classes at a time and names the next page with
    // the cursor of the last code. The harness seam gives a route the path only (no query string), so the
    // fixture cannot read the cursor it is asked for and always answers "there is a next page": the Load more
    // action of the screen shows, which is the state this screen is reviewed in (owner checklist item 15 — a
    // limit is shown, not hidden). The paging itself is proved by the unit test of the screen.
    reply: (state) => ({
      status: 200,
      body: { rows: state === 'empty' ? [] : CLASSES, next_cursor: state === 'empty' ? null : 'COMPR' },
    }),
  },
  {
    match: (path, method) => path.startsWith('/api/v1/modules/maintenance/classes/') && method === 'PUT',
    reply: () => ({ status: 200, body: CLASSES[0] }),
  },
]

const AUTH = { session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession, isAuthenticated: true } as unknown as AuthContextValue
const access = (permissions: string[]) => ({ status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions } })
const PLANNER = access(['MaintenanceRead', 'MaintenancePlanManage'])
const READER = access(['MaintenanceRead'])

const withAuth = (state: typeof PLANNER): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={state}>
      <div className="lf-main">
        <main className="lf-content">
          <MaintenancePlansPage />
        </main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

const base = { initialPath: '/plans', routePattern: '/plans', routes }

export const maintenancePlansScreens: HarnessScreen[] = [
  { name: 'maintenance-plans', ...base, render: () => withAuth(PLANNER) },
  { name: 'maintenance-plans-readonly', ...base, render: () => withAuth(READER) },
]
