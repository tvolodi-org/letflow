/** Harness fixtures of the meters tab (BP-MAINTENANCE-28, M-8, REQ-923 part 3): the meters of an equipment card
 *  with the last reading of each, the form that enters one reading, the refusal of the server (a value below the
 *  last reading), the empty state and the other tab of the same page (the plan of the equipment, the tab the page
 *  opened before this task). Invented data only.
 *  Own file (one registry line). */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import MaintenancePlanPage from '@/modules/maintenance/MaintenancePlanPage'
import type { UserSession } from '@/types/api'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'
import { OpenPicker } from '../fixtureFocus'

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
    { key: 'oil', name: 'Oil change', period_value: 30, period_unit: 'day' },
    { key: 'inspection', name: 'Annual technical inspection', period_value: 12, period_unit: 'month' },
  ],
  due: [
    { date: '2027-01-15', work_key: 'oil', includes: [] },
    { date: '2027-03-15', work_key: 'inspection', includes: ['oil'] },
  ],
}

/** The class of the card (M-6): the class section of the tab Plan reads it (the code, the name and the work
 *  types it repeats). The section is part of the tab Plan since the trunk of M-6 (BP-MAINTENANCE-24), so every
 *  screen of this fixture answers the read of the class of the card. */
const CLASS_ROW = {
  id: 'k-1',
  code: 'PRESS',
  name: 'Presses',
  active: true,
  plan_status: 'active',
  plan_resumed_on: null,
  work_types: [
    { key: 'oil', name: 'Oil change', period_value: 30, period_unit: 'day', checklist: '' },
    { key: 'inspection', name: 'Annual technical inspection', period_value: 12, period_unit: 'month', checklist: '' },
  ],
  created_at: '2026-12-01T09:00:00Z',
}

/** The reads of the class section: the classes to pick and the class of the card. */
const classReads: FixtureRoute[] = [
  {
    match: (path, method) => path === '/api/v1/modules/maintenance/classes' && method === 'GET',
    reply: () => ({ status: 200, body: { rows: [CLASS_ROW], next_cursor: null } }),
  },
  {
    match: (path, method) => path === '/api/v1/modules/maintenance/classes/k-1' && method === 'GET',
    reply: () => ({ status: 200, body: CLASS_ROW }),
  },
]

const routes: FixtureRoute[] = [
  ...classReads,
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

/** The refusal of the server for a value below the last reading: the reason travels in the body of the
 *  problem (the server's own shape: the extensions of the problem are the members of the body). */
const REFUSED_LOWER_VALUE = {
  status: 422,
  body: { title: 'request refused', detail: 'request refused', status: 422, reason: 'value_below_last' },
}

/** The routes of the screen `maintenance-meters-refused`: the meters of the card, the plan of the card and the
 *  refusal of the reading (the value below the last one). */
const refusedRoutes: FixtureRoute[] = [
  ...classReads,
  {
    match: (path, method) => /\/modules\/maintenance\/cards\/[^/]+\/meters$/.test(path) && method === 'GET',
    reply: () => ({ status: 200, body: METERS }),
  },
  {
    match: (path, method) => /\/modules\/maintenance\/cards\/[^/]+\/plan$/.test(path) && method === 'GET',
    reply: () => ({ status: 200, body: PLAN }),
  },
  {
    match: (path, method) => path.startsWith('/api/v1/modules/maintenance/') && method !== 'GET',
    reply: () => REFUSED_LOWER_VALUE,
  },
]
/** The routes of the tab `Plan`: the plan of the card, and the empty plan (the equipment has no class yet). */
const planRoutes: FixtureRoute[] = [
  ...classReads,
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
      <>
        {page}
      </>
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

/** Harness only: opens the tab with the meters, enters a value the server refuses (a value below the last
 *  reading of the meter) and holds the ready signal until the refusal is on the screen. The value is written the
 *  way a browser writes it (the native setter and an input event), so the panel takes it as a typed value. */
function ShowRefusedReading({ children }: { children: ReactElement }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    let stop = false
    let tries = 0
    let sent = false
    const step = (): void => {
      if (stop) return
      if (document.querySelector('[data-testid="meters-error"]')) {
        // The refusal is on the screen: the shot may be taken.
        window.setTimeout(release, 250)
        return
      }
      const tabs = document.querySelectorAll<HTMLElement>('[role="tab"]')
      const last = tabs[tabs.length - 1]
      if (last) last.click()
      const input = document.querySelector<HTMLInputElement>('[data-testid="meters-value"]')
      if (!input) {
        // The tab or the form is not there yet: look again (the bound is the 10 s of the harness gate).
        if (tries > 200) {
          release()
          return
        }
        tries += 1
        window.setTimeout(step, 50)
        return
      }
      if (!sent) {
        sent = true
        const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value')?.set
        setter?.call(input, '90')
        input.dispatchEvent(new Event('input', { bubbles: true }))
        // The panel reads the value on the click: give React a frame to take the value in.
        window.setTimeout(() => {
          document.querySelector<HTMLElement>('[data-testid="meters-submit"]')?.click()
          window.setTimeout(step, 50)
        }, 100)
        return
      }
      if (tries > 200) {
        release()
        return
      }
      tries += 1
      window.setTimeout(step, 50)
    }
    step()
    return () => {
      stop = true
      release()
    }
  }, [])
  return children
}

/** Harness only: opens the tab with the meters, marks the entry as a correction (the flag of a wrong reading) with
 *  a note, and holds the ready signal until the flag and the note are on the screen. A correction needs a note,
 *  so both are written the way a browser writes them (the native setter and an input event). */
function ShowCorrectionReading({ children }: { children: ReactElement }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    let stop = false
    let tries = 0
    let sent = false
    const step = (): void => {
      if (stop) return
      const tabs = document.querySelectorAll<HTMLElement>('[role="tab"]')
      const last = tabs[tabs.length - 1]
      if (last) last.click()
      const flag = document.querySelector<HTMLInputElement>('[data-testid="meters-correction"]')
      const note = document.querySelector<HTMLInputElement>('[data-testid="meters-note"]')
      if (!flag || !note) {
        // The tab or the form is not there yet: look again (the bound is the 10 s of the harness gate).
        if (tries > 200) {
          release()
          return
        }
        tries += 1
        window.setTimeout(step, 50)
        return
      }
      if (!sent) {
        sent = true
        const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value')?.set
        setter?.call(note, 'the meter was read wrong')
        note.dispatchEvent(new Event('input', { bubbles: true }))
        flag.click()
        window.setTimeout(release, 250)
        return
      }
      if (tries > 200) {
        release()
        return
      }
      tries += 1
      window.setTimeout(step, 50)
    }
    step()
    return () => {
      stop = true
      release()
    }
  }, [])
  return children
}

/** Harness only: opens the tab with the meters and writes a note over the cap, so the field says it is too long
 *  and the button waits. */
function ShowLongNote({ children }: { children: ReactElement }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    let stop = false
    let tries = 0
    let sent = false
    const step = (): void => {
      if (stop) return
      const tabs = document.querySelectorAll<HTMLElement>('[role="tab"]')
      const last = tabs[tabs.length - 1]
      if (last) last.click()
      const note = document.querySelector<HTMLInputElement>('[data-testid="meters-note"]')
      if (note && !sent) {
        sent = true
        const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value')?.set
        setter?.call(note, 'Счётчик заменён после ремонта насоса. '.repeat(8))
        note.dispatchEvent(new Event('input', { bubbles: true }))
        window.setTimeout(release, 250)
        return
      }
      // The tab or the form is not there yet: look again (the bound is the 10 s of the harness gate).
      if (tries > 200) {
        release()
        return
      }
      tries += 1
      window.setTimeout(step, 50)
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
  {
    // REQ-970: the meter of a reading, the list of the picker open (a shot cannot click).
    name: 'maintenance-meters-meter',
    ...base,
    render: () => withAuth(<OpenMetersTab><OpenPicker picker="meters-picker"><MaintenancePlanPage /></OpenPicker></OpenMetersTab>),
  },
  { name: 'maintenance-meters', ...base, render: () => withAuth(<OpenMetersTab><MaintenancePlanPage /></OpenMetersTab>) },
  {
    name: 'maintenance-meters-refused',
    initialPath: '/plan/c-1',
    routePattern: '/plan/:cardId',
    routes: refusedRoutes,
    render: () => withAuth(<ShowRefusedReading><MaintenancePlanPage /></ShowRefusedReading>),
  },
  {
    name: 'maintenance-meters-correction',
    initialPath: '/plan/c-1',
    routePattern: '/plan/:cardId',
    routes,
    render: () => withAuth(<ShowCorrectionReading><MaintenancePlanPage /></ShowCorrectionReading>),
  },
  {
    name: 'maintenance-meters-long-note',
    ...base,
    render: () => withAuth(<ShowLongNote><MaintenancePlanPage /></ShowLongNote>),
  },
  {
    name: 'maintenance-plan-tab',
    initialPath: '/plan/c-1',
    routePattern: '/plan/:cardId',
    routes: planRoutes,
    render: () => withAuth(<HoldPlanReady><MaintenancePlanPage /></HoldPlanReady>),
  },
]
