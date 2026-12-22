/** Harness fixtures of the meters tab (BP-MAINTENANCE-28, M-8, REQ-923 part 3): the meters of an equipment card
 *  with the last reading of each, the form that enters one reading, the empty state and the other tab of the
 *  same page (the plan of the equipment, the tab the page opened before this task). Invented data only.
 *  Own file (one registry line). */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import MaintenancePlanPage from '@/modules/maintenance/MaintenancePlanPage'
import type { UserSession } from '@/types/api'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'

const CARD = { id: 'c-1', inventory_number: 'FA-1', name: 'Press machine' }

const METERS = {
  card: CARD,
  meters: [
    {
      id: 'm-1',
      asset_card_id: 'c-1',
      code: 'HOURS',
      name: 'Run hours',
      unit: 'h',
      active: true,
      created_at: '2026-12-01T09:00:00Z',
      last: { value: '120.5', read_at: '2026-12-20T08:00:00Z', read_by: 'u-1', read_by_name: 'Aliya', correction: false },
    },
    {
      id: 'm-2',
      asset_card_id: 'c-1',
      code: 'CYCLES',
      name: 'Cycles of the press',
      unit: 'cycles',
      active: true,
      created_at: '2026-12-01T09:00:00Z',
      last: { value: '8400', read_at: '2026-12-19T16:30:00Z', read_by: 'u-2', read_by_name: 'Dmitry', correction: false },
    },
    {
      id: 'm-3',
      asset_card_id: 'c-1',
      code: 'KM',
      name: 'Distance',
      unit: 'km',
      active: true,
      created_at: '2026-12-01T09:00:00Z',
      last: null,
    },
  ],
}

const PLAN = {
  card_id: 'c-1',
  class: { id: 'k-1', code: 'PRESS', name: 'Presses' },
  combine_mode: 'absorb',
  works: [
    { key: 'oil', name: 'Oil change' },
    { key: 'inspection', name: 'Annual technical inspection' },
  ],
  due: [
    { date: '2027-01-15', work_key: 'oil', includes: [] },
    { date: '2027-03-15', work_key: 'inspection', includes: ['oil'] },
  ],
}

const routes: FixtureRoute[] = [
  {
    match: (path, method) => /\/modules\/maintenance\/cards\/[^/]+\/meters$/.test(path) && method === 'GET',
    reply: (state) => ({ status: 200, body: state === 'empty' ? { card: CARD, meters: [] } : METERS }),
  },
  {
    match: (path, method) => /\/modules\/maintenance\/cards\/[^/]+\/plan$/.test(path) && method === 'GET',
    reply: () => ({ status: 200, body: PLAN }),
  },
  {
    match: (path, method) => path.startsWith('/api/v1/modules/maintenance/') && method !== 'GET',
    reply: () => ({
      status: 201,
      body: {
        id: 'rd-1',
        meter_id: 'm-1',
        value: '121',
        read_at: '2026-12-22T09:00:00Z',
        read_by: 'u-1',
        read_by_name: 'Aliya',
        note: null,
        correction: false,
        previous_value: '120.5',
        created_at: '2026-12-22T09:00:00Z',
      },
    }),
  },
]

const AUTH = { session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession, isAuthenticated: true } as unknown as AuthContextValue
/** The routes of the tab `Plan`: the plan of the card, and the empty plan (the equipment has no class yet). */
const planRoutes: FixtureRoute[] = [
  {
    match: (path, method) => /\/modules\/maintenance\/cards\/[^/]+\/plan$/.test(path) && method === 'GET',
    reply: (state) => ({ status: 200, body: state === 'empty' ? { ...PLAN, class: null, works: [], due: [] } : PLAN }),
  },
  {
    match: (path, method) => path.startsWith('/api/v1/modules/maintenance/') && method !== 'GET',
    reply: () => ({ status: 200, body: {} }),
  },
]
const access = (permissions: string[]) => ({ status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions } })
/** The technician of the row: the narrow atom and the read right, nothing else. */
const TECHNICIAN = access(['MaintenanceRead', 'MaintenanceMeterReadingEnter'])
const withAuth = (page: ReactElement): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={TECHNICIAN}>
      <div className="lf-main">
        <main className="lf-content">{page}</main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

/** Harness only: opens the tab with the meters (a shot cannot click) and holds the ready signal until the list
 *  has drawn. Without the hold the shot can catch the loading skeleton of the tab: the tab strip is there
 *  before the query of the meters has answered. */
function OpenMetersTab({ children }: { children: ReactElement }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    let stop = false
    let tries = 0
    const step = (): void => {
      if (stop) return
      const tabs = document.querySelectorAll<HTMLElement>('[role="tab"]')
      const last = tabs[tabs.length - 1]
      if (last) last.click()
      const drawn =
        document.querySelector('[data-testid="meters-row"]') ?? document.querySelector('[data-testid="meters-empty"]')
      if (!drawn) {
        // The tab or the list is not there yet: look again (the bound is the 10 s of the harness gate).
        if (tries > 200) {
          release()
          return
        }
        tries += 1
        window.setTimeout(step, 50)
        return
      }
      window.setTimeout(release, 250)
    }
    step()
    return () => {
      stop = true
      release()
    }
  }, [])
  return children
}

/** Harness only: holds the ready signal until the tab `Plan` has drawn (the panel of the tab is there before the
 *  query of the plan has answered, so a shot without the hold catches the loading skeleton). */
function HoldPlanReady({ children }: { children: ReactElement }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    let stop = false
    let tries = 0
    const step = (): void => {
      if (stop) return
      const drawn =
        document.querySelector('[data-testid="plan-row"]') ?? document.querySelector('[data-testid="plan-empty"]')
      if (!drawn) {
        // The panel is not there yet: look again (the bound is the 10 s of the harness gate).
        if (tries > 200) {
          release()
          return
        }
        tries += 1
        window.setTimeout(step, 50)
        return
      }
      window.setTimeout(release, 250)
    }
    step()
    return () => {
      stop = true
      release()
    }
  }, [])
  return children
}

const base = { initialPath: '/plan/c-1', routePattern: '/plan/:cardId', routes }

export const maintenanceMetersScreens: HarnessScreen[] = [
  { name: 'maintenance-meters', ...base, render: () => withAuth(<OpenMetersTab><MaintenancePlanPage /></OpenMetersTab>) },
  {
    name: 'maintenance-plan-tab',
    initialPath: '/plan/c-1',
    routePattern: '/plan/:cardId',
    routes: planRoutes,
    render: () => withAuth(<HoldPlanReady><MaintenancePlanPage /></HoldPlanReady>),
  },
]
