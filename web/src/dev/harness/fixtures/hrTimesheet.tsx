/** Harness fixtures of the month timesheet screen (HR slice H6, row H6-4; BP-PLATFORM-60): the grid of
 *  the month, the dialog of a cell, the print menu, the closed month and the empty month. Invented people only (D-261).
 *  Own file (one registry line). */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { RequirePermission } from '@/auth/access'
import TimesheetPage from '@/modules/hr/TimesheetPage'
import type { UserSession } from '@/types/api'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'

/** Two invented employees of the company and the codes of the month. */
const CARD_A = '11111111-1111-1111-1111-111111111111'
const CARD_B = '22222222-2222-2222-2222-222222222222'
/** The id of the correction of the third day of the first row (the cell the dialog of the fixture opens:
 *  a corrected cell, so the dialog shows the "back to computed" action of the design's state list). */
const CORRECTION_ID = '44444444-4444-4444-4444-444444444444'
const EMPLOYEES = [
  { card_id: CARD_A, full_name: 'Invented Person One' },
  { card_id: CARD_B, full_name: 'Invented Person Two' },
]

const pad = (n: number) => String(n).padStart(2, '0')

/** The month the screen opens: the one before today (a month is closed after its last day, design D8). */
function previousMonth(): { year: number; month: number } {
  const now = new Date()
  const month = now.getMonth()
  return month === 0 ? { year: now.getFullYear() - 1, month: 12 } : { year: now.getFullYear(), month }
}

/** The sheet of the month the screen asks for: one cell per day, the totals and the legend of the codes.
 *  The year and the month come from the path of the request, so the sheet of the fixture is the month the
 *  picker of the screen shows (the one before today). */
function sheetOf(state: 'open' | 'closed', withRows = true, asked?: { year: number; month: number }) {
  const { year, month } = asked ?? previousMonth()
  const days = new Date(year, month, 0).getDate()
  const cells = Array.from({ length: days }, (_, i) => ({
    date: `${year}-${pad(month)}-${pad(i + 1)}`,
    kind: 'worked_day',
    kinds: ['worked_day'],
    hours: '8',
    code: 'hours',
    source: 'calendar',
    conflict: false,
    extra: [],
    correction_id: null,
  })).map((c) => {
    // Saturdays and Sundays are days off, as the server derives them from the working calendar
    const weekday = new Date(`${c.date}T00:00:00Z`).getUTCDay()
    return weekday === 0 || weekday === 6 ? { ...c, kind: 'day_off', kinds: ['day_off'], hours: null, code: 'В' } : c
  })
  const sick = {
    ...cells[2],
    kind: 'sick_leave',
    kinds: ['sick_leave'],
    code: 'Б',
    source: 'correction',
    hours: null,
    correction_id: CORRECTION_ID,
  }
  const rows = withRows
    ? EMPLOYEES.map((e, i) => ({
        ...e,
        personnel_number: null,
        position_id: null,
        cells: i === 0 ? cells.map((c, d) => (d === 2 ? sick : c)) : cells,
        totals: { days: 20, hours: '160', counts: { sick_leave: i === 0 ? 1 : 0 } },
      }))
    : []
  return {
    year,
    month,
    state,
    country: 'KZ',
    norm: { working_days: 20, hours: '160' },
    rows,
    legend: [
      { kind: 'worked_day', code: 'hours', legend: null },
      { kind: 'day_off', code: 'В', legend: 'Выходной день' },
      { kind: 'sick_leave', code: 'Б', legend: 'Больничный (временная нетрудоспособность)' },
    ],
    warnings: { conflicts: [], kinds_without_code: [], calendar_missing: false },
    month_id: '33333333-3333-3333-3333-333333333333',
  }
}

const sheetRoute = (state: 'open' | 'closed', withRows = true): FixtureRoute => ({
  match: (path, method) => path.includes('/api/v1/modules/hr/timesheets/') && method === 'GET' && !path.endsWith('/history'),
  reply: (_state, path) => {
    const m = path.match(/\/timesheets\/(\d{4})\/(\d{1,2})/)
    const asked = m ? { year: Number(m[1]), month: Number(m[2]) } : undefined
    return { status: 200, body: sheetOf(state, withRows, asked) }
  },
})
const historyRoute: FixtureRoute = {
  match: (path, method) => path.includes('/api/v1/modules/hr/timesheets/') && method === 'GET' && path.endsWith('/history'),
  reply: () => ({
    status: 200,
    body: {
      items: [
        { event: 'close', actor_id: 'officer-1', at: '2026-12-02T10:00:00Z' },
        { event: 'reopen', actor_id: 'officer-1', at: '2026-12-03T10:00:00Z', reason: 'A wrong day' },
      ],
    },
  }),
}
const writeRoute: FixtureRoute = {
  match: (path) => path.includes('/api/v1/modules/hr/timesheets/'),
  reply: () => ({ status: 200, body: { id: CORRECTION_ID } }),
}

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] },
}

const page = (): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={ACCESS}>
      <div className="lf-main">
        <main className="lf-content">
          <RequirePermission permission="HrAccess">
            <TimesheetPage />
          </RequirePermission>
        </main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

/** Clicks the element of `testId` once the sheet is drawn: the cell dialog or the print menu of the screen. */
function Drive({ testId }: { testId: string }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    let tries = 0
    const timer = window.setInterval(() => {
      const target = document.querySelector<HTMLButtonElement>(`[data-testid="${testId}"]`)
      if (target) {
        target.click()
        window.clearInterval(timer)
        release()
        return
      }
      if (++tries > 300) {
        window.clearInterval(timer)
        release()
      }
    }, 50)
    return () => {
      window.clearInterval(timer)
      release()
    }
  }, [testId])
  return <TimesheetPage />
}

const drivenPage = (testId: string): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={ACCESS}>
      <div className="lf-main">
        <main className="lf-content">
          <RequirePermission permission="HrAccess">
            <Drive testId={testId} />
          </RequirePermission>
        </main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

export const hrTimesheetScreens: HarnessScreen[] = [
  { name: 'hr-timesheet', routes: [sheetRoute('open'), historyRoute], render: () => page() },
  { name: 'hr-timesheet-cell', routes: [sheetRoute('open'), historyRoute, writeRoute], render: () => drivenPage('hr-timesheet-cell-0-3') },
  { name: 'hr-timesheet-print', routes: [sheetRoute('open'), historyRoute], render: () => drivenPage('hr-timesheet-print') },
  { name: 'hr-timesheet-closed', routes: [sheetRoute('closed'), historyRoute], render: () => page() },
  { name: 'hr-timesheet-empty', routes: [sheetRoute('open', false), historyRoute], render: () => page() },
]
