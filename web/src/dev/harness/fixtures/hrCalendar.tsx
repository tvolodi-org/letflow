/** Harness fixtures of the working calendar (HR slice H9, build rows H9-3 and H9-4; BP-HR-91 to -94): the days of a year with
 *  the state of the year, the day that is open in the panel, the take-over of the country default and the
 *  states the officer meets on the way there: the year the country has no default for, the skeleton of the
 *  loading, the banner of the load error with its retry, the missing permission, the module that is not
 *  installed and the refusal of the take-over.
 *  The dates are clock-relative (the year of the screen is the year of the day), invented names only
 *  (D-261). Own file (one registry line). */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { RequirePermission } from '@/auth/access'
import HrCalendarPage from '@/modules/hr/HrCalendarPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const BASE = '/api/v1/modules/hr/working-calendar'

const pad = (n: number) => String(n).padStart(2, '0')
/** The year the screen opens on: the year of the day (the fixtures carry no literal calendar date). */
const YEAR = new Date().getUTCFullYear()
const MONTH = new Date().getUTCMonth() + 1
/** An invented date of the year of the screen: the day of the month. */
const day = (n: number) => `${YEAR}-${pad(MONTH)}-${pad(n)}`
/** The day of the "server" of the fixture: the payload carries it (the grid marks it as "today"). */
const TODAY = `${YEAR}-${pad(MONTH)}-${pad(new Date().getUTCDate())}`

/** The company's own days of an invented year: a holiday, a day off moved and the Saturday worked instead. */
const OWN_YEAR = {
  items: [
    {
      id: 'd-1',
      date: day(1),
      kind: 'public_holiday',
      name: 'The first day of the month',
      state: 'active',
      source: 'company',
      pair_id: null,
      changed_by: 'u-1',
      changed_by_name: 'Aigerim Sadykova',
      updated_at: `${TODAY}T09:00:00Z`,
    },
    {
      id: 'd-2',
      date: day(8),
      kind: 'day_off_moved',
      name: 'The day off of the 8th is worked on the 15th',
      state: 'active',
      source: 'company',
      pair_id: 'd-3',
      changed_by: 'u-1',
      changed_by_name: 'Aigerim Sadykova',
      updated_at: `${TODAY}T09:00:00Z`,
    },
    {
      id: 'd-3',
      date: day(15),
      kind: 'worked_instead',
      name: 'Worked instead of the day off',
      state: 'active',
      source: 'company',
      pair_id: 'd-2',
      changed_by: 'u-1',
      changed_by_name: 'Aigerim Sadykova',
      updated_at: `${TODAY}T09:00:00Z`,
    },
  ],
  year: YEAR,
  source: 'company',
  schedule: { hours_per_day: 8 },
  today: TODAY,
}

/** The change log of the open day (REQ-956): the lines of the tenant's own audit chain, newest first.
 *  The correction of the name alone writes a line whose old and new values are the same (the chain
 *  carries no name), so the first line shows no difference. */
const HISTORY = {
  items: [
    {
      action: 'hr_calendar_day.changed',
      timestamp: `${TODAY}T09:30:00Z`,
      actor_name: 'Aigerim Sadykova',
      before_state: { date: day(1), kind: 'public_holiday', state: 'active' },
      after_state: { date: day(1), kind: 'public_holiday', state: 'active' },
    },
    {
      action: 'hr_calendar_day.created',
      timestamp: `${TODAY}T09:00:00Z`,
      actor_name: 'Aigerim Sadykova',
      before_state: null,
      after_state: { date: day(1), kind: 'public_holiday', state: 'active' },
    },
  ],
  truncated: false,
}

/** The rows of the country default: they carry no id, so there is no day of them to open. */
const COUNTRY_YEAR = {
  ...OWN_YEAR,
  items: OWN_YEAR.items.map((row) => ({
    ...row,
    id: null,
    source: 'country',
    pair_id: null,
    changed_by: null,
    changed_by_name: null,
    updated_at: null,
  })),
  source: 'country',
}

/** A year the country has no default for (the pack holds no file for it): the list carries no row and
 *  the screen says that the country has no default for that year. */
const NO_DEFAULT_YEAR = {
  ...OWN_YEAR,
  items: [],
  source: 'country',
}

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] },
}

/** The days of the year. */
const yearRoute: FixtureRoute = {
  match: (path, method) => path === BASE && method === 'GET',
  reply: () => ({ status: 200, body: OWN_YEAR }),
}
/** The days of a year the company has not opened: the country rows. */
const countryRoute: FixtureRoute = {
  match: (path, method) => path === BASE && method === 'GET',
  reply: () => ({ status: 200, body: COUNTRY_YEAR }),
}
/** A year without a day of its own. */
const emptyRoute: FixtureRoute = {
  match: (path, method) => path === BASE && method === 'GET',
  reply: () => ({ status: 200, body: { ...OWN_YEAR, items: [] } }),
}
/** A year the country has no default for: the country source and no row at all. */
const noDefaultRoute: FixtureRoute = {
  match: (path, method) => path === BASE && method === 'GET',
  reply: () => ({ status: 200, body: NO_DEFAULT_YEAR }),
}
/** The change log of the open day (REQ-956). The route is matched BEFORE the day itself: the path of the
 *  log starts with the path of the day. */
const historyRoute: FixtureRoute = {
  match: (path, method) => path.startsWith(`${BASE}/`) && path.endsWith('/history') && method === 'GET',
  reply: () => ({ status: 200, body: HISTORY }),
}
/** One day of the calendar, open in the panel. */
const dayRoute: FixtureRoute = {
  match: (path, method) => path.startsWith(`${BASE}/`) && method === 'GET',
  reply: () => ({ status: 200, body: OWN_YEAR.items[0] }),
}
/** One half of a swap (the day off moved), open in the panel: the Kind select is locked and the labels name the pair. */
const pairedDayRoute: FixtureRoute = {
  match: (path, method) => path.startsWith(`${BASE}/`) && method === 'GET',
  reply: () => ({ status: 200, body: OWN_YEAR.items[1] }),
}
/** The days the server never answers: the screen shows the skeleton of the loading. */
const pendingRoute: FixtureRoute = {
  match: (path, method) => path === BASE && method === 'GET',
  pending: true,
  reply: () => ({ status: 200, body: OWN_YEAR }),
}
/** The calendar the server refuses: 500 is the banner with the retry, 403 the missing permission and 404 the
 *  module that is not installed in this company. The body is the problem of the server (RFC 9457). */
const failingRoute = (status: number): FixtureRoute => ({
  match: (path, method) => path === BASE && method === 'GET',
  reply: () => ({ status, body: { type: 'about:blank', title: 'Fixture refusal', status, detail: 'request refused' } }),
})
/** The take-over the server takes. */
const takeOverRoute: FixtureRoute = {
  match: (path, method) => path.startsWith(`${BASE}/`) && path.endsWith('/take-over') && method === 'POST',
  reply: () => ({ status: 200, body: { id: 'y-1', year: YEAR, source: 'company' } }),
}
/** The take-over the server refuses: the year is already the company's own calendar. The body is the one the
 *  server sends: the code is in the extension `reason`, `detail` is the constant "request refused"
 *  (`RouterKit.unprocessable/3`). */
const refusingTakeOverRoute: FixtureRoute = {
  match: (path, method) => path.startsWith(`${BASE}/`) && path.endsWith('/take-over') && method === 'POST',
  reply: () => ({
    status: 422,
    body: { type: 'about:blank', title: 'Fixture refusal', status: 422, detail: 'request refused', reason: 'calendar_year_taken' },
  }),
}

/** One day that is cancelled: the panel shows the hint and the disabled Correct and Cancel buttons. */
const cancelledDayRoute: FixtureRoute = {
  match: (path, method) => path.startsWith(`${BASE}/`) && method === 'GET',
  reply: () => ({ status: 200, body: { ...OWN_YEAR.items[0], state: 'cancelled' } }),
}
/** The save the server refuses: the day of the date exists already (the code is in the extension `reason`). */
const refusingSaveRoute: FixtureRoute = {
  match: (path, method) => path.startsWith(`${BASE}/`) && method === 'PATCH',
  reply: () => ({
    status: 422,
    body: { type: 'about:blank', title: 'Fixture refusal', status: 422, detail: 'request refused', reason: 'calendar_day_exists' },
  }),
}

const page = (children: ReactElement): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={ACCESS}>
      <div className="lf-main">
        <main className="lf-content">
          <RequirePermission permission="HrAccess">{children}</RequirePermission>
        </main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

/** Harness only: clicks the elements with these test ids once each exists, in order (a shot cannot click).
 *  The dialog of the take-over opens on a click of "Take the country default over". */
function ClickTestIds({ ids, children }: { ids: string[]; children: ReactElement }): ReactElement {
  useEffect(() => {
    let next = 0
    const timer = window.setInterval(() => {
      const el = document.querySelector<HTMLElement>(`[data-testid="${ids[next]}"]`)
      if (el) {
        el.click()
        next += 1
        if (next >= ids.length) window.clearInterval(timer)
      }
    }, 30)
    return () => window.clearInterval(timer)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  return children
}

export const hrCalendarScreens: HarnessScreen[] = [
  {
    name: 'hr-calendar',
    routes: [yearRoute, historyRoute, dayRoute, takeOverRoute],
    render: () => page(<HrCalendarPage />),
  },
  {
    name: 'hr-calendar-country',
    routes: [countryRoute, dayRoute, takeOverRoute],
    render: () => page(<HrCalendarPage />),
  },
  {
    name: 'hr-calendar-no-default',
    routes: [noDefaultRoute, dayRoute, takeOverRoute],
    render: () => page(<HrCalendarPage />),
  },
  {
    name: 'hr-calendar-empty',
    routes: [emptyRoute, dayRoute, takeOverRoute],
    render: () => page(<HrCalendarPage />),
  },
  {
    name: 'hr-calendar-day',
    routes: [yearRoute, historyRoute, dayRoute, takeOverRoute],
    initialPath: '/day/d-1',
    routePattern: '/day/:id',
    render: () => page(<HrCalendarPage />),
  },
  {
    name: 'hr-calendar-take-over',
    routes: [countryRoute, dayRoute, takeOverRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-calendar-take-over']}>
          <HrCalendarPage />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-calendar-refusal',
    routes: [countryRoute, dayRoute, refusingTakeOverRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-calendar-take-over', 'confirm-dialog-confirm']}>
          <HrCalendarPage />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-calendar-loading',
    routes: [pendingRoute, dayRoute, takeOverRoute],
    render: () => page(<HrCalendarPage />),
  },
  {
    name: 'hr-calendar-error',
    routes: [failingRoute(500), dayRoute, takeOverRoute],
    render: () => page(<HrCalendarPage />),
  },
  {
    name: 'hr-calendar-denied',
    routes: [failingRoute(403), dayRoute, takeOverRoute],
    render: () => page(<HrCalendarPage />),
  },
  {
    name: 'hr-calendar-not-installed',
    routes: [failingRoute(404), dayRoute, takeOverRoute],
    render: () => page(<HrCalendarPage />),
  },
  {
    name: 'hr-calendar-new-form',
    routes: [yearRoute, dayRoute, takeOverRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-calendar-new']}>
          <HrCalendarPage />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-calendar-swap-form',
    routes: [yearRoute, dayRoute, takeOverRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-calendar-new-swap']}>
          <HrCalendarPage />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-calendar-edit-form',
    routes: [yearRoute, dayRoute, takeOverRoute],
    initialPath: '/day/d-1',
    routePattern: '/day/:id',
    render: () =>
      page(
        <ClickTestIds ids={['hr-calendar-edit']}>
          <HrCalendarPage />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-calendar-cancel-confirm',
    routes: [yearRoute, dayRoute, takeOverRoute],
    initialPath: '/day/d-1',
    routePattern: '/day/:id',
    render: () =>
      page(
        <ClickTestIds ids={['hr-calendar-cancel']}>
          <HrCalendarPage />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-calendar-delete-confirm',
    routes: [yearRoute, dayRoute, takeOverRoute],
    initialPath: '/day/d-1',
    routePattern: '/day/:id',
    render: () =>
      page(
        <ClickTestIds ids={['hr-calendar-delete']}>
          <HrCalendarPage />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-calendar-cancelled-day',
    routes: [yearRoute, cancelledDayRoute, takeOverRoute],
    initialPath: '/day/d-1',
    routePattern: '/day/:id',
    render: () => page(<HrCalendarPage />),
  },
  {
    name: 'hr-calendar-save-refusal',
    routes: [yearRoute, dayRoute, refusingSaveRoute, takeOverRoute],
    initialPath: '/day/d-1',
    routePattern: '/day/:id',
    render: () =>
      page(
        <ClickTestIds ids={['hr-calendar-edit', 'hr-calendar-form-save']}>
          <HrCalendarPage />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-calendar-discard-confirm',
    routes: [yearRoute, dayRoute, takeOverRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-calendar-new-swap', 'hr-calendar-swap', 'hr-calendar-form-cancel']}>
          <HrCalendarPage />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-calendar-paired-edit',
    routes: [yearRoute, pairedDayRoute, takeOverRoute],
    initialPath: '/day/d-2',
    routePattern: '/day/:id',
    render: () =>
      page(
        <ClickTestIds ids={['hr-calendar-edit']}>
          <HrCalendarPage />
        </ClickTestIds>,
      ),
  },
]
