/** Harness fixtures of the due-work calendar (BP-MAINTENANCE-30, M-10): the month with orders, due dates and an
 *  overdue one, the empty month and the truncated notice. Dates are relative to the current month. Invented data. */
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import MaintenanceCalendarPage from '@/modules/maintenance/MaintenanceCalendarPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const MONTH = new Date().toISOString().slice(0, 7)
const day = (n: number) => `${MONTH}-${String(n).padStart(2, '0')}`
const asset = (id: string, inv: string, name: string) => ({ id, inventory_number: inv, name })

const ORDERS = [
  { id: 'o-1', number: 'WO-0007', status: 'open', planned_date: day(12), asset: asset('c-1', 'INV-001', 'Delivery van 1') },
  { id: 'o-2', number: 'WO-0008', status: 'open', planned_date: day(12), asset: asset('c-2', 'INV-014', 'Hydraulic press with a long name for the wrapping check') },
  { id: 'o-3', number: 'WO-0009', status: 'open', planned_date: day(24), asset: asset('c-3', 'INV-020', 'Compressor') },
]
const klass = { id: 'k-1', code: 'VAN', name: 'Delivery vans' }
const DUE = [
  { date: day(3), overdue: true, asset: asset('c-1', 'INV-001', 'Delivery van 1'), class: klass, work_key: 'oil', work_name: 'Oil change', includes: [] },
  { date: day(18), overdue: false, asset: asset('c-2', 'INV-014', 'Hydraulic press'), class: klass, work_key: 'inspection', work_name: 'Annual inspection', includes: [] },
  { date: day(27), overdue: false, asset: asset('c-3', 'INV-020', 'Compressor'), class: klass, work_key: 'oil', work_name: 'Oil change', includes: [] },
]

const routes = (orders: unknown[], due: unknown[], truncated: boolean): FixtureRoute[] => [
  {
    match: (path, method) => path.startsWith('/api/v1/modules/maintenance/plans/due') && method === 'GET',
    reply: () => ({ status: 200, body: { today: day(10), truncated, rows: due } }),
  },
  {
    match: (path, method) => path.startsWith('/api/v1/modules/maintenance/orders') && method === 'GET',
    reply: () => ({ status: 200, body: { rows: orders, next_cursor: null } }),
  },
]

const AUTH = { session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession, isAuthenticated: true } as unknown as AuthContextValue
const READER = { status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions: ['MaintenanceRead'] } }
const page = (): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={READER}>
      <div className="lf-main">
        <main className="lf-content lf-content--fluid">
          <MaintenanceCalendarPage />
        </main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

const base = { initialPath: '/calendar', routePattern: '/calendar', render: page }

export const maintenanceCalendarScreens: HarnessScreen[] = [
  { name: 'maintenance-calendar', ...base, routes: routes(ORDERS, DUE, false) },
  { name: 'maintenance-calendar-empty', ...base, routes: routes([], [], false) },
  { name: 'maintenance-calendar-truncated', ...base, routes: routes(ORDERS, DUE, true) },
]
