/** Harness fixtures of the due-work calendar (BP-MAINTENANCE-30, M-10): the month with orders, due dates and an
 *  overdue one, the empty month, the truncated notice, the week view (with items and empty) and the two filters of
 *  the screen (the type and the class). Dates are relative to the current month. Invented data. */
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import MaintenanceCalendarPage from '@/modules/maintenance/MaintenanceCalendarPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'
import { OpenPicker } from '../fixtureFocus'

const MONTH = new Date().toISOString().slice(0, 7)
const day = (n: number) => `${MONTH}-${String(n).padStart(2, '0')}`
const asset = (id: string, inv: string, name: string) => ({ id, inventory_number: inv, name })

const pad = (n: number) => String(n).padStart(2, '0')
const isoOf = (d: Date) => `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`
/** The Monday of the week that holds the date (the rule of the grid). */
const mondayOf = (iso: string): string => {
  const [y, m, d] = iso.split('-').map(Number)
  const lead = (new Date(Date.UTC(y, m - 1, d)).getUTCDay() + 6) % 7
  return isoOf(new Date(Date.UTC(y, m - 1, d - lead)))
}
/** The anchor of the week fixture: a date inside the month of the fixture, so the whole week is inside it. */
const WEEK_ANCHOR = day(10)
const wday = (i: number): string => {
  const [y, m, d] = mondayOf(WEEK_ANCHOR).split('-').map(Number)
  return isoOf(new Date(Date.UTC(y, m - 1, d + i)))
}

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

// The week view: two orders, a due date and an overdue one, all of them inside the same week.
const WEEK_ORDERS = [
  { id: 'w-1', number: 'WO-0021', status: 'open', planned_date: wday(1), asset: asset('c-1', 'INV-001', 'Delivery van 1') },
  { id: 'w-2', number: 'WO-0022', status: 'open', planned_date: wday(3), asset: asset('c-3', 'INV-020', 'Compressor') },
]
const WEEK_DUE = [
  { date: wday(0), overdue: true, asset: asset('c-1', 'INV-001', 'Delivery van 1'), class: klass, work_key: 'oil', work_name: 'Oil change', includes: [] },
  { date: wday(2), overdue: false, asset: asset('c-2', 'INV-014', 'Hydraulic press'), class: klass, work_key: 'inspection', work_name: 'Annual inspection', includes: [] },
]

// The classes of the tenant (the pick of the class filter): the active ones. The screen asks for the active
// classes (?active=true), so a retired class is not in the list it sees.
const CLASSES = [
  { id: 'k-1', code: 'VAN', name: 'Delivery vans', active: true },
  { id: 'k-2', code: 'PRS', name: 'Presses', active: true },
]

const routes = (orders: unknown[], due: unknown[], truncated: boolean): FixtureRoute[] => [
  {
    match: (path, method) => path.startsWith('/api/v1/modules/maintenance/plans/due') && method === 'GET',
    reply: (state) => ({ status: 200, body: { today: day(10), truncated, rows: state === 'empty' ? [] : due } }),
  },
  {
    match: (path, method) => path.startsWith('/api/v1/modules/maintenance/orders') && method === 'GET',
    reply: (state) => ({ status: 200, body: { rows: state === 'empty' ? [] : orders, next_cursor: null } }),
  },
  {
    match: (path, method) => path.startsWith('/api/v1/modules/maintenance/classes') && method === 'GET',
    reply: () => ({ status: 200, body: { rows: CLASSES, next_cursor: null } }),
  },
]

const AUTH = { session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession, isAuthenticated: true } as unknown as AuthContextValue
const READER = { status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions: ['MaintenanceRead'] } }
const page = (): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={READER}>
      <>
        
          <MaintenanceCalendarPage />
      </>
    </AccessStateProvider>
  </AuthContext.Provider>
)

const base = { initialPath: '/calendar', routePattern: '/calendar', render: page }
// The week view is opened by its URL: the view and the week it shows.
const weekBase = { initialPath: `/calendar?view=week&date=${WEEK_ANCHOR}`, routePattern: '/calendar', render: page }
// The filters are opened by the URL as well: the type and the class. The two filtered screens choose a
// different class, so that the capture of the empty one is not the capture of the empty state of the other.
const filteredBase = (classId: string) => ({
  initialPath: `/calendar?type=preventive&class_id=${classId}`,
  routePattern: '/calendar',
  render: page,
})

// The filtered month: one preventive order and the due row of the chosen class.
const FILTERED_ORDERS = [
  { id: 'o-f1', number: 'WO-0031', status: 'open', type: 'preventive', planned_date: day(15), asset: asset('c-1', 'INV-001', 'Delivery van 1') },
]
const FILTERED_DUE = [
  { date: day(15), overdue: false, asset: asset('c-1', 'INV-001', 'Delivery van 1'), class: klass, work_key: 'oil', work_name: 'Oil change', includes: [] },
]

export const maintenanceCalendarScreens: HarnessScreen[] = [
  {
    // REQ-970: the class filter of the calendar, the list of the picker open (a shot cannot click). On a
    // phone the filters stand behind the button of the bar, so the sheet opens first and the list of the
    // class opens in it (the design of 1 Jan 2027: the calendar at 390 px with the filters open and the
    // list of the classes open).
    name: 'maintenance-calendar-class',
    initialPath: '/calendar',
    routePattern: '/calendar',
    routes: routes(ORDERS, DUE, false),
    render: () => (
      <OpenPicker picker="calendar-filter-class" click="filter-bar-filters">
        {page()}
      </OpenPicker>
    ),
  },
  { name: 'maintenance-calendar', ...base, routes: routes(ORDERS, DUE, false) },
  { name: 'maintenance-calendar-empty', ...base, routes: routes([], [], false) },
  { name: 'maintenance-calendar-truncated', ...base, routes: routes(ORDERS, DUE, true) },
  { name: 'maintenance-calendar-week', ...weekBase, routes: routes(WEEK_ORDERS, WEEK_DUE, false) },
  { name: 'maintenance-calendar-week-empty', ...weekBase, routes: routes([], [], false) },
  { name: 'maintenance-calendar-filtered', ...filteredBase(CLASSES[0].id), routes: routes(FILTERED_ORDERS, FILTERED_DUE, false) },
  { name: 'maintenance-calendar-filtered-empty', ...filteredBase(CLASSES[1].id), routes: routes([], [], false) },
]
