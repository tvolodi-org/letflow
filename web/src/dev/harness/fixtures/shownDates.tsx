/** Harness fixtures of T-5425 (every shown date uses the shared date format). Invented data only.
 *  `shown-dates-release-check`: the release check panel (blocked and clean).
 *  `shown-dates-event-history`: the event history with an applied range.
 *  `<screen>-framed`: an existing list screen inside the real AppShell, for the wide capture. */
import { useEffect, type ReactElement } from 'react'
import ReleaseCheckPanel from '@/components/canvas/ReleaseCheckPanel'
import { EventHistoryPanel } from '@/components/instances/EventHistoryPanel'
import { AuthContext } from '@/auth/AuthContext'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'
import { hrCalendarScreens } from './hrCalendar'
import { hrHiringsScreens } from './hrHirings'
import { hrOrdersScreens } from './hrOrders'
import { integrationMappingsScreens } from './integrationMappings'
import { AUTH, makeRoutes } from './layoutBase'
import { inShell } from './listDetailSlice5'
import { maintenanceOrdersScreens } from './maintenanceOrders'
import { procurementScreens } from './procurement'

const EVENTS = [
  { event_id: 'ev-1', sequence_number: 1, event_type: 'INSTANCE_STARTED', actor_id: null, created_at: '2026-11-09T09:00:00Z', payload: {} },
  { event_id: 'ev-2', sequence_number: 2, event_type: 'NODE_ENTERED', actor_id: null, created_at: '2026-11-09T09:30:00Z', payload: { node_id: 'submit' } },
]

const eventRoutes: FixtureRoute[] = [
  { match: (p) => /\/instances\/[^/]+\/history$/.test(p), reply: () => ({ status: 200, body: EVENTS }) },
  { match: (p) => /\/instances\/[^/]+\/timeline$/.test(p), reply: () => ({ status: 200, body: { items: [], next_cursor: null } }) },
]

/** A shot cannot type: fills the range of the filter bar and presses Apply. */
function ApplyRange({ children }: { children: ReactElement }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    const write = (input: HTMLInputElement, value: string): void => {
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(input, value)
      input.dispatchEvent(new Event('input', { bubbles: true }))
    }
    const typing = window.setTimeout(() => {
      const bar = document.querySelector('[data-testid="event-history-filter-bar"]')
      const inputs = Array.from(bar?.querySelectorAll('input') ?? [])
      const dayFirst = document.documentElement.lang !== 'en'
      const days = dayFirst ? ['01112026', '30112026'] : ['20261101', '20261130']
      ;[days[0], '0900', days[1], '1800'].forEach((value, i) => inputs[i] && write(inputs[i], value))
    }, 300)
    // T-5459: the button is found by its test id, not by its English word: the word of the button is
    // the word of the language of the screen (the shot of a ru or a kk screen has no "Apply" to find).
    const apply = window.setTimeout(() => {
      (document.querySelector('[data-testid="event-history-apply"]') as HTMLButtonElement | null)?.click()
    }, 600)
    const done = window.setTimeout(release, 1100)
    return () => {
      window.clearTimeout(typing)
      window.clearTimeout(apply)
      window.clearTimeout(done)
      release()
    }
  }, [])
  return children
}

/** Keeps the ready signal back while the screen's own clicks open the dialog. */
function Settle({ children }: { children: ReactElement }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    const done = window.setTimeout(release, 2000)
    return () => {
      window.clearTimeout(done)
      release()
    }
  }, [])
  return children
}

/** The cancellation dialog of the order menu, captured only after it has opened. */
function cancelDialog(): HarnessScreen {
  const screen = hrOrdersScreens.find((s) => s.name === 'hr-orders-new-menu-cancel') as HarnessScreen
  return { ...screen, name: 'shown-dates-cancel-order', render: (ctx) => <Settle>{screen.render(ctx)}</Settle> }
}

const VIOLATIONS = [{ message: 'The step "Approve" has no assignee.' }] as never

function framed(screens: HarnessScreen[], name: string, permissions: string[]): HarnessScreen {
  const screen = screens.find((s) => s.name === name) as HarnessScreen
  return {
    ...screen,
    name: `${name}-framed`,
    frame: 'own', // inShell mounts AppShell
    routes: [...screen.routes, ...makeRoutes(null)],
    render: (ctx) => inShell({ status: 'ready', info: { roles: [], platform_tenant: false, permissions } }, screen.render(ctx))({ lang: ctx.lang, state: ctx.state }),
  }
}

export const shownDatesScreens: HarnessScreen[] = [
  {
    name: 'shown-dates-release-check',
    routes: [],
    render: () => (
      <>
        <ReleaseCheckPanel state={{ phase: 'blocked', checkedAt: '2026-11-09T09:30:00Z', violations: VIOLATIONS }} />
        <ReleaseCheckPanel state={{ phase: 'clean', checkedAt: '2026-11-09T09:45:00Z' }} />
      </>
    ),
  },
  {
    name: 'shown-dates-event-history',
    routes: eventRoutes,
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <ApplyRange>
          <EventHistoryPanel instanceId="inst-dates" />
        </ApplyRange>
      </AuthContext.Provider>
    ),
  },
]

/** A function, not a list: the registry reads it after every fixture module is loaded. */
export function framedDateScreens(): HarnessScreen[] {
  return [
    cancelDialog(),
    framed(hrOrdersScreens, 'hr-orders', ['HrAccess']),
    framed(hrOrdersScreens, 'hr-orders-director', ['HrOrdersSignRead']),
    framed(hrHiringsScreens, 'hr-hirings', ['HrAccess']),
    framed(hrCalendarScreens, 'hr-calendar', ['HrAccess']),
    framed(maintenanceOrdersScreens, 'maintenance-orders', ['MaintenanceRead', 'MaintenanceWrite']),
    framed(procurementScreens, 'procurement-request', ['ProcurementRequestRead', 'ProcurementRequestWrite']),
    framed(integrationMappingsScreens, integrationMappingsScreens[0].name, ['TenantAdmin']),
  ]
}
