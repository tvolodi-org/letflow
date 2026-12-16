/** Harness fixtures of the month timesheet screen (HR slice H6, row H6-4; BP-PLATFORM-60): the grid of
 *  the month, the dialog of a cell, the print menu, the closed month and the empty month, the
 *  confirmation of the close, the dialog of the reopening, the tab of the history and the warnings of
 *  the month with the refusal of the print. Invented people only (D-261).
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

/** What the sheet of the fixture carries. The default sheet is the sheet of an open month with two
 *  invented employees; the other screens of this task need the warnings of the month, a cell that holds
 *  two kinds of time at once (the conflict of the server) or no rows at all. */
interface SheetOptions {
  state: 'open' | 'closed'
  /** No row at all (the empty month). */
  withoutRows?: boolean
  /** The fifth day of the first row holds two kinds of time: the conflict the screen names. */
  withConflict?: boolean
  /** The warnings of the month: the conflicts, the kinds without a code, the missing calendar. */
  warnings?: {
    conflicts?: { card_id: string; date: string }[]
    kinds_without_code?: string[]
    calendar_missing?: boolean
  }
}

/** The sheet of the month the screen asks for: one cell per day, the totals and the legend of the codes.
 *  The year and the month come from the path of the request, so the sheet of the fixture is the month the
 *  picker of the screen shows (the one before today). */
function sheetOf(options: SheetOptions, asked?: { year: number; month: number }) {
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
  // A day with two kinds of time at once (a sick leave and an approved order of another kind): the
  // server calls it a conflict and the screen names it with a word and a glyph.
  const conflict = {
    ...cells[4],
    kind: 'sick_leave',
    kinds: ['sick_leave', 'overtime'],
    code: 'Б',
    source: 'order',
    hours: null,
    conflict: true,
  }
  const rows = options.withoutRows
    ? []
    : EMPLOYEES.map((e, i) => ({
        ...e,
        personnel_number: null,
        position_id: null,
        cells:
          i === 0
            ? cells.map((c, d) => (d === 2 ? sick : options.withConflict && d === 4 ? conflict : c))
            : cells,
        totals: { days: 20, hours: '160', counts: { sick_leave: i === 0 ? 1 : 0 } },
      }))
  const warnings = options.warnings ?? {}
  return {
    year,
    month,
    state: options.state,
    country: 'KZ',
    norm: { working_days: 20, hours: '160' },
    rows,
    hour_kinds: ['holiday_work', 'overtime', 'shortened_day', 'worked_day'],
    legend: [
      { kind: 'worked_day', code: 'hours', legend: null },
      { kind: 'day_off', code: 'В', legend: 'Выходной день' },
      { kind: 'sick_leave', code: 'Б', legend: 'Больничный (временная нетрудоспособность)' },
    ],
    warnings: {
      conflicts: warnings.conflicts ?? [],
      kinds_without_code: warnings.kinds_without_code ?? [],
      calendar_missing: warnings.calendar_missing ?? false,
    },
    month_id: '33333333-3333-3333-3333-333333333333',
  }
}

const sheetRoute = (options: SheetOptions): FixtureRoute => ({
  match: (path, method) => path.includes('/api/v1/modules/hr/timesheets/') && method === 'GET' && !path.endsWith('/history'),
  reply: (_state, path) => {
    const m = path.match(/\/timesheets\/(\d{4})\/(\d{1,2})/)
    const asked = m ? { year: Number(m[1]), month: Number(m[2]) } : undefined
    return { status: 200, body: sheetOf(options, asked) }
  },
})
const historyRoute: FixtureRoute = {
  match: (path, method) => path.includes('/api/v1/modules/hr/timesheets/') && method === 'GET' && path.endsWith('/history'),
  reply: () => ({
    status: 200,
    body: {
      items: [
        { event: 'close', actor_id: 'officer-1', actor_display_name: 'Invented Officer', at: '2026-12-02T10:00:00Z' },
        { event: 'reopen', actor_id: 'officer-1', actor_display_name: 'Invented Officer', at: '2026-12-03T10:00:00Z', reason: 'A wrong day' },
        { event: 'correction', actor_id: 'officer-1', actor_display_name: 'Invented Officer', at: '2026-12-04T10:00:00Z', reason: 'Doctor\'s note', card_id: CARD_A, date: '2026-11-03', old: { kind: 'worked_day', hours: '6' }, new: { kind: 'sick_leave' } },
        { event: 'correction_removed', actor_id: 'officer-1', actor_display_name: 'Invented Officer', at: '2026-12-05T10:00:00Z', card_id: CARD_A, date: '2026-11-04', old: { kind: 'sick_leave' } },
      ],
    },
  }),
}
const writeRoute: FixtureRoute = {
  match: (path) => path.includes('/api/v1/modules/hr/timesheets/'),
  reply: () => ({ status: 200, body: { id: CORRECTION_ID } }),
}
/** The print of the month is refused (the route of the print is build row H6-5, it is not on the trunk
 *  yet): the screen answers with the refusal of the form. It comes first, the sheet route would
 *  answer the print path with the sheet of the month. */
const printRefusedRoute: FixtureRoute = {
  match: (path) => path.endsWith('/print') || path.endsWith('/print-empty'),
  reply: () => ({ status: 500, body: { title: 'The form could not be prepared.', status: 500 } }),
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

/** Clicks the elements of `click` one after another, each as soon as it is on the screen, and waits for
 *  the elements of `wait` before it lets the capture go: the cell dialog, the print menu, the
 *  confirmation of the close, the dialog of the reopening, the tab of the history. A step that starts
 *  with "#" is an id, the others are the `data-testid` of an element. */
function Drive({ click, wait }: { click: string; wait: string }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    const steps = click === '' ? [] : click.split(',')
    const waits = wait === '' ? [] : wait.split(',')
    let index = 0
    let tries = 0
    const timer = window.setInterval(() => {
      if (index >= steps.length) {
        if (waits.every((selector) => document.querySelector(selector) !== null)) {
          window.clearInterval(timer)
          release()
        } else if (++tries > 300) {
          window.clearInterval(timer)
          release()
        }
        return
      }
      const step = steps[index]
      const selector = step.startsWith('#') ? step : `[data-testid="${step}"]`
      const target = document.querySelector<HTMLElement>(selector)
      if (target) {
        target.click()
        index += 1
        tries = 0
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
  }, [click, wait])
  return <TimesheetPage />
}

const drivenPage = (click: string, wait = ''): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={ACCESS}>
      <div className="lf-main">
        <main className="lf-content">
          <RequirePermission permission="HrAccess">
            <Drive click={click} wait={wait} />
          </RequirePermission>
        </main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

/** The month of the fixture with a cell that holds two kinds of time (the conflict the screen names
 *  and the close dialog warns about). */
const conflictSheet = (state: 'open' | 'closed'): SheetOptions => ({
  state,
  withConflict: true,
  warnings: { conflicts: [{ card_id: CARD_A, date: `${previousMonth().year}-${pad(previousMonth().month)}-05` }] },
})

export const hrTimesheetScreens: HarnessScreen[] = [
  { name: 'hr-timesheet', routes: [sheetRoute({ state: 'open' }), historyRoute], render: () => page() },
  { name: 'hr-timesheet-cell', routes: [sheetRoute({ state: 'open' }), historyRoute, writeRoute], render: () => drivenPage('hr-timesheet-cell-0-3') },
  { name: 'hr-timesheet-print', routes: [sheetRoute({ state: 'open' }), historyRoute], render: () => drivenPage('hr-timesheet-print') },
  { name: 'hr-timesheet-closed', routes: [sheetRoute({ state: 'closed' }), historyRoute], render: () => page() },
  { name: 'hr-timesheet-empty', routes: [sheetRoute({ state: 'open', withoutRows: true }), historyRoute], render: () => page() },
  // The confirmation of the close: the dialog with the warning of the conflicts of the month.
  {
    name: 'hr-timesheet-close',
    routes: [sheetRoute(conflictSheet('open')), historyRoute, writeRoute],
    render: () => drivenPage('hr-timesheet-close', '[data-testid="hr-timesheet-close-dialog"]'),
  },
  // The dialog of the reopening: the reason and its refusal (the reason is required).
  {
    name: 'hr-timesheet-reopen',
    routes: [sheetRoute({ state: 'closed' }), historyRoute, writeRoute],
    render: () =>
      drivenPage(
        'hr-timesheet-reopen,hr-timesheet-reopen-dialog-confirm',
        '[data-testid="hr-timesheet-reopen-dialog"] .lf-error',
      ),
  },
  // The tab of the history: the close and the reopen with its reason.
  {
    name: 'hr-timesheet-history',
    routes: [sheetRoute({ state: 'open' }), historyRoute],
    render: () => drivenPage('#hr-timesheet-tab-history', '[data-testid="hr-timesheet-history-line"]'),
  },
  // The warnings of the month: the conflicts, the kinds without a code and the missing calendar.
  {
    name: 'hr-timesheet-warnings',
    routes: [
      sheetRoute({
        state: 'open',
        withConflict: true,
        warnings: {
          conflicts: [{ card_id: CARD_A, date: `${previousMonth().year}-${pad(previousMonth().month)}-05` }],
          kinds_without_code: ['overtime'],
          calendar_missing: true,
        },
      }),
      historyRoute,
    ],
    render: () => page(),
  },
  // The refusal of the print: the form could not be prepared.
  {
    name: 'hr-timesheet-print-error',
    routes: [printRefusedRoute, sheetRoute({ state: 'open' }), historyRoute, writeRoute],
    render: () =>
      drivenPage('hr-timesheet-print,hr-timesheet-print-filled-pdf-ru', '[data-testid="hr-timesheet-print-error"]'),
  },
]
