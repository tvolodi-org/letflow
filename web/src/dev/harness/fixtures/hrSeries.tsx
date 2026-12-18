/** Harness fixtures of the order numbering (HR slice H2, row W2; BP-HR-24): the three HR series with their
 *  last used number and the number that follows it, the gap log of the series, the dialog of the change and
 *  the states the officer meets on the way there: the skeleton of the loading, the banner of the load error
 *  with its retry, the missing permission of the screen, the module not installed and the refusal of the
 *  server under the field of the number. Invented numbers only (D-261). Own file (one registry line). */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { RequirePermission } from '@/auth/access'
import HrSeriesPage from '@/modules/hr/HrSeriesPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

/** The numbering of an invented company: three series and one line of its gap log. */
const NUMBERING = {
  series: [
    { series: 'ls', key: 'hr.order.ls', letters: 'Л/С', period: 'none', counter: 21, next_number: 22 },
    { series: 'k', key: 'hr.order.k', letters: 'К', period: 'year', counter: 3, next_number: 4 },
    { series: 'p', key: 'hr.order.p', letters: 'П', period: 'year', counter: 0, next_number: 1 },
  ],
  gap_log: [{ number: 3, formatted: 'HR-03-К', series: 'k', outcome: 'gap', inserted_at: '2026-12-01T10:00:00Z' }],
}

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] },
}

/** A gap log at the cap of the server (50 lines): the screen says the list is cut. */
const LONG_GAP_NUMBERING = {
  ...NUMBERING,
  gap_log: Array.from({ length: 50 }, (_, i) => ({
    number: 60 - i,
    formatted: `HR-${60 - i}-К`,
    series: 'k',
    outcome: 'gap',
    inserted_at: '2026-12-01T10:00:00Z',
  })),
}
const longGapRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/series' && method === 'GET',
  reply: () => ({ status: 200, body: LONG_GAP_NUMBERING }),
}

/** The numbering of the company: the screen reads it on open. */
const seriesRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/series' && method === 'GET',
  reply: () => ({ status: 200, body: NUMBERING }),
}
/** The numbering of a company whose series were never numbered: the list of the series is empty. */
const emptySeriesRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/series' && method === 'GET',
  reply: () => ({ status: 200, body: { series: [], gap_log: [] } }),
}
/** The numbering that the server never answers: the screen shows the skeleton of the loading. */
const pendingSeriesRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/series' && method === 'GET',
  pending: true,
  reply: () => ({ status: 200, body: NUMBERING }),
}
/** The numbering that the server refuses: 500 is the banner with the retry, 403 the missing permission and
 *  404 the module that is not installed in this company. It answers before the series of the company. */
const failingSeriesRoute = (status: number): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/series' && method === 'GET',
  reply: () => ({ status, body: { title: 'Fixture refusal', status, detail: 'not_found' } }),
})
/** The change of the counter that the server refuses (a number below one already issued). */
const refusingCounterRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/number-sequences/') && method === 'PUT',
  reply: () => ({ status: 422, body: { title: 'Fixture refusal', status: 422, detail: 'below_issued' } }),
}
/** The change of the counter that the server takes. */
const counterRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/number-sequences/') && method === 'PUT',
  reply: () => ({ status: 200, body: { key: 'hr.order.ls', period: 'none', old: 21, new: 21 } }),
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
 *  The dialog of the change opens on a click of "Set the last used number". */
function ClickTestIds({ ids, children }: { ids: string[]; children: ReactElement }): ReactElement {
  useEffect(() => {
    let next = 0
    const t = window.setInterval(() => {
      const el = document.querySelector<HTMLElement>(`[data-testid="${ids[next]}"]`)
      if (el) {
        el.click()
        next += 1
        if (next >= ids.length) window.clearInterval(t)
      }
    }, 30)
    return () => window.clearInterval(t)
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  return children
}

/** Harness only: opens the dialog of the change, writes a number below one already issued and saves it, so
 *  the shot shows the refusal of the server under the field of the number (a shot cannot type). */
function SaveTooLow({ children }: { children: ReactElement }): ReactElement {
  useEffect(() => {
    let step = 0
    const t = window.setInterval(() => {
      if (step === 0) {
        const open = document.querySelector<HTMLElement>('[data-testid="hr-series-set-ls"]')
        if (open) {
          open.click()
          step = 1
        }
        return
      }
      if (step === 1) {
        const number = document.querySelector<HTMLInputElement>('[data-testid="hr-series-number"]')
        const reason = document.querySelector<HTMLInputElement>('[data-testid="hr-series-reason"]')
        if (number && reason) {
          const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set
          setter?.call(number, '20')
          number.dispatchEvent(new Event('input', { bubbles: true }))
          setter?.call(reason, 'The number below one already issued')
          reason.dispatchEvent(new Event('input', { bubbles: true }))
          step = 2
        }
        return
      }
      if (step === 2) {
        const confirm = document.querySelector<HTMLButtonElement>('[data-testid="hr-series-set-dialog-confirm"]')
        if (confirm && !confirm.disabled) {
          confirm.click()
          step = 3
          window.clearInterval(t)
        }
      }
    }, 30)
    return () => window.clearInterval(t)
  }, [])
  return children
}

export const hrSeriesScreens: HarnessScreen[] = [
  {
    name: 'hr-series',
    routes: [seriesRoute, counterRoute],
    render: () => page(<HrSeriesPage />),
  },
  {
    name: 'hr-series-gap-cap',
    routes: [longGapRoute, counterRoute],
    render: () => page(<HrSeriesPage />),
  },
  {
    name: 'hr-series-empty',
    routes: [emptySeriesRoute, counterRoute],
    render: () => page(<HrSeriesPage />),
  },
  {
    name: 'hr-series-set',
    routes: [seriesRoute, counterRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-series-set-ls']}>
          <HrSeriesPage />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-series-refusal',
    routes: [seriesRoute, refusingCounterRoute],
    render: () =>
      page(
        <SaveTooLow>
          <HrSeriesPage />
        </SaveTooLow>,
      ),
  },
  {
    name: 'hr-series-loading',
    routes: [pendingSeriesRoute, counterRoute],
    render: () => page(<HrSeriesPage />),
  },
  {
    name: 'hr-series-error',
    routes: [failingSeriesRoute(500), counterRoute],
    render: () => page(<HrSeriesPage />),
  },
  {
    name: 'hr-series-denied',
    routes: [failingSeriesRoute(403), counterRoute],
    render: () => page(<HrSeriesPage />),
  },
  {
    name: 'hr-series-not-installed',
    routes: [failingSeriesRoute(404), counterRoute],
    render: () => page(<HrSeriesPage />),
  },
]
