/** Harness fixtures of the order screens (HR slice H2, row W1; BP-HR-21 to BP-HR-23): the register with its
 *  orders, the empty register, the truncated register (more orders exist than the screen reads), the draft of
 *  an order, the approved order with its number and the approved
 *  order with the cancelling section open, and the states the user meets on the way there: the skeleton of
 *  the loading, the banner of the load error with its retry, the missing permission of the register and of
 *  the order, the refusal under the field of the basis and the refusal of the server. The transfer order
 *  (the gap analysis P-10, BP-HR-81) has its own states: the new draft, the saved draft, the refusal of
 *  the server, the empty date the move begins and the print menu of the approved order. Invented employees
 *  only (D-261). Own file (one registry line). */
import { signerChoicesRoute } from './hrSignerChoices'
import { useEffect, type ReactElement } from 'react'
import { OpenPicker } from './openPicker'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { RequirePermission } from '@/auth/access'
import { inShell } from './listDetailSlice5'
import HrOrdersPage from '@/modules/hr/HrOrdersPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

/** An invented approved order of the К series and its draft. */
const ORDER = {
  record_id: 'o-1',
  kind: 'bonus',
  series: 'k',
  state: 'approved',
  order_date: '2026-12-01',
  basis: 'Plan of the quarter',
  body: { reason: 'Quarterly bonus', lines: [{ employee_id: 'c-1', amount: '1500.50' }] },
  employees: ['c-1', 'c-2'],
  number: 'HR-2026-03-К',
  signer_snapshot: {
    signer_id: 's-1',
    name: 'Invented Director',
    title: 'Директор',
    title_kk: 'Директор',
    basis: 'charter',
  },
}
const DRAFT = {
  record_id: 'o-2',
  kind: 'bonus',
  series: 'k',
  state: 'draft',
  order_date: '2026-12-01',
  basis: 'Plan of the quarter',
  body: { reason: 'Quarterly bonus', lines: [{ employee_id: 'c-1', amount: '1500.50' }] },
  employees: ['c-1'],
}
/** The draft without a basis: the screen refuses the save under the field, without a request. */
const DRAFT_NO_BASIS = { ...DRAFT, record_id: 'o-3', basis: '' }
/** The draft of a business trip without its dates: the screen names each empty date under its field. */
const DRAFT_NO_DATES = {
  ...DRAFT,
  record_id: 'o-4',
  kind: 'business_trip',
  series: 'p',
  body: { destination: 'Astana' },
}
/** The draft of an overtime over 2 hours on one day: the form warns and still lets the officer save. */
const DRAFT_LONG_OVERTIME = {
  ...DRAFT,
  record_id: 'o-5',
  kind: 'overtime',
  body: { date: '2026-12-07', hours: '3.50', pay_multiplier: '1.5' },
}
/** An invented leave order of the К series: its kind column reads the wording of the catalog
 *  ("Leave" / "Отпуск" / "Демалыс"), never the key of the kind. */
const LEAVE = {
  record_id: 'o-6',
  kind: 'leave',
  series: 'k',
  state: 'approved',
  order_date: '2026-11-30',
  basis: 'Plan of the leave',
  body: {},
  employees: ['c-3'],
  number: 'HR-2026-04-К',
}
/** An invented closed order of the К series: the server cancels an approved, a printed OR a closed
 *  order (`Letflow.Modules.Hr.Orders`), so the picker of the cancellation offers it too (T-4750). */
const CLOSED = {
  record_id: 'o-7',
  kind: 'bonus',
  series: 'k',
  state: 'closed',
  order_date: '2026-11-30',
  basis: 'Plan of the quarter',
  body: { reason: 'Quarterly bonus', lines: [{ employee_id: 'c-1', amount: '1500.50' }] },
  employees: ['c-1'],
  number: 'HR-2026-05-К',
}
const ORDERS = [ORDER, DRAFT, LEAVE, CLOSED]
/** An invented draft of a transfer order (the gap analysis P-10, BP-HR-81): the new unit, the new
 *  position and the date the move begins are in its body, its employee is its own field. */
const TRANSFER_DRAFT = {
  record_id: 'o-8',
  kind: 'transfer',
  series: 'k',
  state: 'draft',
  order_date: '2026-12-01',
  basis: 'Plan of the reorganisation',
  body: { new_unit_id: 'u-2', new_position_id: 'p-2', from_date: '2026-12-15' },
  employees: ['c-1'],
}
/** The same draft without the date the move begins: the screen names the empty date under its field
 *  and writes nothing (the server refuses it: `field_invalid`). */
const TRANSFER_DRAFT_NO_DATE = {
  ...TRANSFER_DRAFT,
  record_id: 'o-10',
  body: { new_unit_id: 'u-2', new_position_id: 'p-2', from_date: '' },
}
/** The approved transfer order: it has its number of the К series, so it can be printed (the kind
 *  has a print form, `hr_order_transfer`). */
const TRANSFER_APPROVED = {
  ...TRANSFER_DRAFT,
  record_id: 'o-11',
  state: 'approved',
  number: 'HR-2026-06-К',
}
/** The save of the transfer the server refuses: the banner of the order says why (the data checks of
 *  the placement: the employee is already in that unit and in that position). */
const refusedTransferSaveRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/orders/o-8' && method === 'PATCH',
  reply: () => ({
    status: 422,
    body: { title: 'Fixture refusal', status: 422, detail: 'transfer_no_change' },
  }),
}
/** The draft of an order of an old year (T-5689): its date is older than the December of the year
 *  before the approval, so the server refuses the approval of it. */
const DRAFT_OLD_YEAR = { ...DRAFT, record_id: 'o-23', order_date: '2025-11-30' }
/** The approval the server refuses: the banner of the order says why (the year of the order date
 *  and the year of the approval, the rule of the year). */
const refusedApproveRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/orders/o-23/approve' && method === 'POST',
  reply: () => ({
    status: 422,
    body: { title: 'Fixture refusal', status: 422, detail: 'order_date_outside_period' },
  }),
}

/** The facts of the life of an invented order (T-4829, the gap analysis P-03; the route of the gap
 *  analysis P-02): the oldest first, with the actor and the instant of every fact. The last fact has
 *  no actor: a system write shows nothing but the instant. */
const HISTORY = [
  { event: 'created', actor_id: 'u-1', actor_display_name: 'Invented Officer', at: '2026-12-01T09:15:00Z' },
  { event: 'approved', actor_id: 'u-1', actor_display_name: 'Invented Officer', at: '2026-12-01T09:20:00Z' },
  { event: 'printed', actor_id: null, actor_display_name: null, at: '2026-12-01T10:05:00Z' },
]

/** The history of the order in a state of its own (T-4829): no fact at all, a history that is cut or a
 *  history the server refuses. The route stands before the route of the order, which answers the path
 *  of the history as well. */
const historyRoute = (body: unknown, status = 200): FixtureRoute => ({
  match: (path, method) =>
    path.startsWith('/api/v1/modules/hr/orders/') && path.endsWith('/history') && method === 'GET',
  reply: () => ({ status, body }),
})

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] },
}

const listRoute = (items: unknown[], truncated = false): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/orders' && method === 'GET',
  reply: () => ({ status: 200, body: { items, truncated } }),
})
/** One order by its id: the screen reads the order of the route it shows. The route answers the path of
 *  the history of the order too (the path of the history is under `/orders/`), so every screen of an
 *  order shows its history; the route of the history in a state of its own stands before it. */
const orderRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/modules/hr/orders/') && method === 'GET',
  reply: (_state, path) =>
    path.endsWith('/history')
      ? { status: 200, body: { items: HISTORY, truncated: false } }
      : {
          status: 200,
          body: [
            ...ORDERS,
            DRAFT_NO_BASIS,
            DRAFT_NO_DATES,
            DRAFT_LONG_OVERTIME,
            DRAFT_OLD_YEAR,
            TRANSFER_DRAFT,
            TRANSFER_DRAFT_NO_DATE,
            TRANSFER_APPROVED,
          ].find((o) => path.endsWith(o.record_id)) ?? ORDER,
        },
}
/** The list of the register that the server never answers: the screen shows the skeleton of the loading. */
const pendingListRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/orders' && method === 'GET',
  pending: true,
  reply: () => ({ status: 200, body: { items: [], truncated: false } }),
}
/** The list of the register that the server refuses: 500 is the banner with the retry, 403 the missing
 *  permission. It stands before the list of the orders, so it answers first. */
const failingListRoute = (status: number): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/orders' && method === 'GET',
  reply: () => ({ status, body: { title: 'Fixture refusal', status, detail: 'employees_invalid' } }),
})
/** One order that the server does not give: 403 is the state of the missing permission. */
const deniedOrderRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/modules/hr/orders/') && method === 'GET',
  reply: () => ({ status: 403, body: { title: 'Fixture refusal', status: 403, detail: 'employees_invalid' } }),
}
/** The print the server refuses: the banner of the order says why. */
const refusedPrintRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/modules/hr/orders/o-1/print') && method === 'POST',
  reply: () => ({ status: 422, body: { title: 'Fixture refusal', status: 422, detail: 'form_template_outdated' } }),
}
/** The empty form the server refuses: the banner of the register says why. */
const refusedEmptyRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/modules/hr/orders/print-empty') && method === 'GET',
  reply: () => ({ status: 422, body: { title: 'Fixture refusal', status: 422, detail: 'form_template_outdated' } }),
}
/** The kinds of the register the caller may create, with the start of each one (T-4750): the
 *  answer of the server, invented here (the registry of the module owns it). A kind with one form per
 *  type names its types (the dismissal). The list is in the order of the registry
 *  (`Letflow.Modules.Hr.OrderKinds.kinds/0` sorts the kinds by name), so the capture of the menu
 *  shows the order the user reads. */
const KINDS = [
  { kind: 'business_trip', available: true, start: 'draft', permission: 'HrAccess' },
  { kind: 'bonus', available: true, start: 'draft', permission: 'HrAccess' },
  { kind: 'cancellation', available: true, start: 'cancel_order', permission: 'HrAccess' },
  {
    kind: 'dismissal',
    available: true,
    start: 'employee_tab',
    tab: 'dismissal',
    types: ['agreement', 'probation_failed'],
    permission: 'HrAccess',
  },
  { kind: 'hiring', available: true, start: 'hiring', permission: 'HrAccess' },
  { kind: 'leave', available: true, start: 'employee_tab', tab: 'leave', permission: 'HrAccess' },
  { kind: 'overtime', available: true, start: 'draft', permission: 'HrAccess' },
  // The transfer order (the gap analysis P-10, BP-HR-81): it opens as a draft in the register, like
  // the bonus and the three kinds of the working time.
  { kind: 'transfer', available: true, start: 'draft', permission: 'HrAccess' },
  { kind: 'weekend_work', available: true, start: 'draft', permission: 'HrAccess' },
]
const kindsRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/order-kinds' && method === 'GET',
  reply: () => ({ status: 200, body: { items: KINDS } }),
}
/** The registry of the kinds that the server never answers: the menu of the register says it is
 *  loading instead of opening empty (T-4750). */
const pendingKindsRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/order-kinds' && method === 'GET',
  pending: true,
  reply: () => ({ status: 200, body: { items: [] } }),
}
/** The registry of the kinds that the server refuses: the menu of the register shows the banner with
 *  the retry (T-4750). */
const failingKindsRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/order-kinds' && method === 'GET',
  reply: () => ({ status: 500, body: { title: 'Fixture refusal', status: 500, detail: 'employees_invalid' } }),
}
/** The zone of the tenant: the date of a new order is today in this zone. */
const settingsRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/tenant/settings' && method === 'GET',
  reply: () => ({
    status: 200,
    body: { tenant_id: 'harness-tenant', app_name: 'Steppe Supply LLP', timezone: 'Asia/Almaty' },
  }),
}

/** The org structure of the company: the units and the positions the form of the transfer names
 *  (the gap analysis P-10, BP-HR-81). The read is the generic entity query, the same read the
 *  employee card form uses (`useHrOrgOptions`). Invented data only (D-261); a retired unit and a
 *  retired position are in the list, so the pickers show that they are not offered. */
const ORG_UNITS = [
  { record_id: 'u-1', field_values: { name: 'Production', code: 'PRD', active: true } },
  { record_id: 'u-2', field_values: { name: 'Sales', code: 'SLS', active: true } },
  { record_id: 'u-3', field_values: { name: 'Retired unit', code: 'OLD', active: false } },
]
const ORG_POSITIONS = [
  { record_id: 'p-1', field_values: { name: 'Engineer', code: 'ENG', active: true, org_unit_id: 'u-1' } },
  { record_id: 'p-2', field_values: { name: 'Manager', code: 'MGR', active: true, org_unit_id: 'u-2' } },
  { record_id: 'p-3', field_values: { name: 'Retired post', code: 'RET', active: false, org_unit_id: 'u-2' } },
]
const orgRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
  reply: (_state, _path, body) => ({
    status: 200,
    body: {
      items: (body as { entity_type?: string })?.entity_type === 'org_position' ? ORG_POSITIONS : ORG_UNITS,
      next_cursor: null,
    },
  }),
}
/** The org structure of the company that the server never answers: the pickers of the transfer then
 *  show the load error (the danger banner with its retry, the rule 3 of the design system). */
const failingOrgRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
  reply: () => ({ status: 500, body: { title: 'Fixture refusal', status: 500, detail: 'employees_invalid' } }),
}

const page = (children: ReactElement): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={ACCESS}>
      <>
        
          <RequirePermission permission="HrAccess">{children}</RequirePermission>
      </>
    </AccessStateProvider>
  </AuthContext.Provider>
)

/** How many polls the button must have been there before it is clicked.
 *
 *  The screen fills its form in an effect that runs AFTER the render that shows the button (the
 *  basis, the date the move begins, the body of the transfer). A click that beats that effect
 *  finds an empty form: the screen then refuses the save itself, under the field, and the
 *  refusal of the server never comes (the checks step of 22 Dec 2026 met that under the load of
 *  the host: the test waited its whole 30 s for a banner that the click had lost). The button
 *  must therefore have been there for a few polls: one poll is a race, because the effect runs
 *  in the task after the render. */
const SETTLE_POLLS = 3

/** Harness only: clicks the elements with these test ids once each exists, in order (a shot cannot click).
 *  The cancelling section of the order screen opens on a click of "Cancel by order". */
function ClickTestIds({ ids, children }: { ids: string[]; children: ReactElement }): ReactElement {
  useEffect(() => {
    let next = 0
    let seen = 0
    const t = window.setInterval(() => {
      const el = document.querySelector<HTMLElement>(`[data-testid="${ids[next]}"]`)
      if (!el) {
        seen = 0
        return
      }
      seen += 1
      if (seen < SETTLE_POLLS) return
      el.click()
      next += 1
      seen = 0
      if (next >= ids.length) window.clearInterval(t)
    }, 30)
    return () => window.clearInterval(t)
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  return children
}

/** Harness only: as `ClickTestIds`, with no wait between the clicks. A menu opens no request, so a shot is
 *  taken before a second click that waits (T-5637: the menu of the documents, then one document). */
function ClickAtOnce({ ids, children }: { ids: string[]; children: ReactElement }): ReactElement {
  useEffect(() => {
    let next = 0
    const t = window.setInterval(() => {
      const el = document.querySelector<HTMLElement>(`[data-testid="${ids[next]}"]`)
      if (!el) return
      el.click()
      next += 1
      if (next >= ids.length) window.clearInterval(t)
    }, 5)
    return () => window.clearInterval(t)
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])
  return children
}

/** The three drafts of the working time (HR slice H6, row H6-6): the address names the kind of the draft,
 *  so the form of that kind opens in the detail pane of the register. Invented data only (D-261). */
const timeDraft = (kind: string): HarnessScreen => ({
  name: `hr-order-${kind.replace('_', '-')}`,
  initialPath: `/orders/new?kind=${kind}`,
  routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute],
  render: () => page(<HrOrdersPage newOrder />),
})

/** The director (HrOrdersSignRead without HrAccess): the same register, read-only (T-4699, BP-HR-72). */
const SIGN_ROW = {
  id: 'o-1',
  kind: 'bonus',
  number: 'HR-2026-03-К',
  order_date: '2026-12-01',
  employee: 'Aidar B. +1',
  state: 'approved',
}
const DIRECTOR_ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['HrOrdersSignRead'] },
}
const signListRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/orders-for-signature' && method === 'GET',
  reply: () => ({ status: 200, body: { items: [SIGN_ROW], truncated: false } }),
}
const signOneRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/modules/hr/orders-for-signature/') && method === 'GET',
  reply: () => ({
    status: 200,
    body: {
      id: 'o-1',
      kind: 'bonus',
      state: 'approved',
      title: 'Quarterly bonus',
      number: 'HR-2026-03-К',
      order_date: '2026-12-01',
      basis: 'Plan of the quarter',
      // REQ-950: the answer of the sign-read route carries the names of the employees as ONE
      // string and the lines of the order as rows.
      employees: 'Aidar B., Saule K.',
      lines: [
        { no: '1', employee: 'Aidar B.', amount: '1500.50' },
        { no: '2', employee: 'Saule K.', amount: '2500.00' },
      ],
    },
  }),
}
const signEmptyRoute: FixtureRoute = {
  match: signListRoute.match,
  reply: () => ({ status: 200, body: { items: [], truncated: false } }),
}
const signErrorRoute: FixtureRoute = {
  match: signListRoute.match,
  reply: () => ({ status: 500, body: { error: 'server_error' } }),
}
const signNotFoundRoute: FixtureRoute = {
  match: signOneRoute.match,
  reply: () => ({ status: 404, body: { error: 'not_found' } }),
}
const directorPage = (children: ReactElement): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={DIRECTOR_ACCESS}>
      <>
        {children}
      </>
    </AccessStateProvider>
  </AuthContext.Provider>
)

/** The cards the picker finds (invented, D-261): the list answers by the filter, a card by its id. */
const PICKER_CARDS = [
  { record_id: 'c-1', surname: 'Invented', name: 'Employee', personnel_number: '000001', iin: '900101300123' },
  { record_id: 'c-2', surname: 'Invented', name: 'Second', personnel_number: '000002' },
]
const pickerListRoute = (items: unknown[], status = 200): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/employees' && method === 'GET',
  reply: () => ({ status, body: status === 200 ? { items, next_cursor: null } : { title: 'Fixture refusal', status } }),
})
const pickerCardRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/modules/hr/employees/') && method === 'GET',
  reply: (_s, path) => ({ status: 200, body: PICKER_CARDS.find((c) => path.endsWith(c.record_id)) ?? PICKER_CARDS[0] }),
}
/** Harness only: types a text into the picker of the first line and presses its Search button. */
function TypeInPicker({ text, children }: { text: string; children: ReactElement }): ReactElement {
  useEffect(() => {
    const t = window.setInterval(() => {
      const input = document.querySelector<HTMLInputElement>('[name="hr-order-employee-0"]')
      const button = document.querySelector<HTMLElement>('[data-testid="hr-order-employee-0-search"]')
      if (!input || !button) return
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(input, text)
      input.dispatchEvent(new Event('input', { bubbles: true }))
      window.setTimeout(() => button.click(), 30)
      window.clearInterval(t)
    }, 30)
    return () => window.clearInterval(t)
  }, [text])
  return children
}
const pickerScreen = (name: string, text: string, list: FixtureRoute, path = '/orders/new?kind=bonus'): HarnessScreen => ({
  name,
  initialPath: path,
  routes: [list, pickerCardRoute, listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute],
  render: () => page(text === '' ? <HrOrdersPage newOrder /> : <TypeInPicker text={text}><HrOrdersPage newOrder /></TypeInPicker>),
})

/** T-5393 (BP-HR-21): approved orders are fixed text. A bonus order with two employees (no active
 *  amount, no "Remove", no "Add employee") and a work on a day off (no date is added or removed). */
const APPROVED_BONUS = {
  ...ORDER,
  record_id: 'o-12',
  state: 'approved',
  body: {
    reason: 'Quarterly bonus',
    lines: [
      { employee_id: 'c-1', amount: '1500.50' },
      { employee_id: 'c-2', amount: '2500.00' },
    ],
  },
  employees: ['c-1', 'c-2'],
  number: 'HR-2026-07-К',
}
const APPROVED_WEEKEND = {
  ...ORDER,
  record_id: 'o-13',
  kind: 'weekend_work',
  state: 'approved',
  body: { dates: [{ date: '2026-12-06', hours: '4' }], consent: true, pay_note: 'Double pay' },
  employees: ['c-1', 'c-2'],
  number: 'HR-2026-08-К',
}
/** The same order as a draft, to compare with the locked one. */
const DRAFT_BONUS = { ...APPROVED_BONUS, record_id: 'o-14', state: 'draft', number: '' }
/** A hiring order (no amount) and a cancelling order (the employees of the order it cancels), and an
 *  order that waits for its approval, which cannot be cancelled. */
const APPROVED_HIRING = {
  ...ORDER,
  record_id: 'o-15',
  kind: 'hiring',
  series: 'ls',
  body: { contract_id: 'k-1' },
  employees: ['c-1'],
  number: 'HR-2026-09-ЛС',
}
const APPROVED_CANCELLATION = {
  ...ORDER,
  record_id: 'o-16',
  kind: 'cancellation',
  body: { reason: 'Entered by mistake' },
  employees: ['c-1', 'c-2'],
  number: 'HR-2026-10-К',
}
const EXECUTED_BONUS = { ...APPROVED_BONUS, record_id: 'o-17', state: 'executed', number: '' }
/** The approved orders of the other kinds with fields of their own: overtime, business trip,
 *  transfer and leave. */
const APPROVED_OVERTIME = {
  ...ORDER,
  record_id: 'o-18',
  kind: 'overtime',
  body: { date: '2026-12-07', hours: '2.00', pay_multiplier: '1.5' },
  employees: ['c-1', 'c-2'],
  number: 'HR-2026-11-К',
}
const APPROVED_TRIP = {
  ...ORDER,
  record_id: 'o-19',
  kind: 'business_trip',
  series: 'p',
  body: {
    destination: 'Astana',
    purpose: 'Supplier meeting',
    from: '2026-12-08',
    to: '2026-12-10',
    daily_rate: '15000',
    expense_lines: 'Train, hotel',
  },
  employees: ['c-1', 'c-2'],
  number: 'HR-2026-12-П',
}
const APPROVED_TRANSFER = { ...TRANSFER_APPROVED, record_id: 'o-20' }
const APPROVED_LEAVE = {
  ...ORDER,
  record_id: 'o-21',
  kind: 'leave',
  body: {
    leave_type: 'annual_leave',
    date_from: '2026-12-14',
    date_to: '2026-12-25',
    pay_month: '2026-12',
    counted_days: 11,
    excluded_holidays: 1,
  },
  employees: ['c-1'],
  number: 'HR-2026-13-К',
}
const APPROVED_DISMISSAL = {
  ...ORDER,
  record_id: 'o-22',
  kind: 'dismissal',
  series: 'ls',
  body: { type: 'agreement', last_working_day: '2026-12-31', compensation_days: '3', compensation_amount: '45000' },
  employees: ['c-1'],
  number: 'HR-2026-14-ЛС',
}
const lockedScreen = (name: string, order: { record_id: string }): HarnessScreen => ({
  name,
  routes: [
    {
      match: (path, method) => path === `/api/v1/modules/hr/orders/${order.record_id}` && method === 'GET',
      reply: () => ({ status: 200, body: order }),
    },
    listRoute([order]),
    orderRoute,
    kindsRoute,
    settingsRoute,
    pickerCardRoute,
    orgRoute,
  ],
  render: () => page(<HrOrdersPage orderId={order.record_id} />),
})

export const hrOrdersScreens: HarnessScreen[] = [
  pickerScreen('hr-order-picker-empty', '', pickerListRoute([])),
  pickerScreen('hr-order-picker-results', '000001', pickerListRoute(PICKER_CARDS)),
  pickerScreen('hr-order-picker-nomatch', 'Nobody', pickerListRoute([])),
  pickerScreen('hr-order-picker-refused', '000001', pickerListRoute([], 403)),
  pickerScreen('hr-order-picker-chosen', '', pickerListRoute(PICKER_CARDS), '/orders/new?kind=bonus&employee=c-1'),
  lockedScreen('hr-order-bonus-approved', APPROVED_BONUS),
  // T-5396: the same approved order inside the real frame with the side menu (the wide list shot).
  { ...lockedScreen('hr-order-bonus-approved-shell', APPROVED_BONUS), render: inShell(ACCESS, <HrOrdersPage orderId="o-12" />) },
  lockedScreen('hr-order-weekend-approved', APPROVED_WEEKEND),
  lockedScreen('hr-order-bonus-draft', DRAFT_BONUS),
  lockedScreen('hr-order-hiring-approved', APPROVED_HIRING),
  lockedScreen('hr-order-cancellation-approved', APPROVED_CANCELLATION),
  lockedScreen('hr-order-bonus-executed', EXECUTED_BONUS),
  lockedScreen('hr-order-overtime-approved', APPROVED_OVERTIME),
  lockedScreen('hr-order-trip-approved', APPROVED_TRIP),
  lockedScreen('hr-order-transfer-approved', APPROVED_TRANSFER),
  lockedScreen('hr-order-leave-approved', APPROVED_LEAVE),
  lockedScreen('hr-order-dismissal-approved', APPROVED_DISMISSAL),
  {
    name: 'hr-orders',
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute],
    render: () => page(<HrOrdersPage />),
  },
  {
    name: 'hr-orders-new-menu',
    // The panel of the selected order reads the card of its employee, so the fixture answers that
    // read: the screen then shows the employee of the order and not its error state.
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute, pickerListRoute(PICKER_CARDS), pickerCardRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-orders-new']}>
          <HrOrdersPage />
        </ClickTestIds>,
      ),
  },
  {
    // T-4750: the "New order" menu of every kind of the registry; the leave entry opens the dialog
    // of the employee picker (the start of the leave order).
    name: 'hr-orders-new-menu-leave',
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute, pickerListRoute(PICKER_CARDS)],
    render: () =>
      page(
        <ClickTestIds ids={['hr-orders-new', 'hr-orders-new-leave']}>
          <HrOrdersPage />
        </ClickTestIds>,
      ),
  },
  {
    // T-4750: the cancellation entry opens the dialog of the order to cancel.
    name: 'hr-orders-new-menu-cancel',
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-orders-new', 'hr-orders-new-cancellation']}>
          <HrOrdersPage />
        </ClickTestIds>,
      ),
  },
  {
    // T-4750: the order to cancel is picked: the row of the dialog is marked.
    name: 'hr-orders-new-menu-cancel-picked',
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-orders-new', 'hr-orders-new-cancellation', 'hr-new-order-cancel-row-o-1']}>
          <HrOrdersPage />
        </ClickTestIds>,
      ),
  },
  {
    // T-4750: the registry of the kinds is still loading: the menu says so instead of opening empty.
    name: 'hr-orders-new-menu-loading',
    routes: [listRoute(ORDERS), orderRoute, pendingKindsRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-orders-new']}>
          <HrOrdersPage />
        </ClickTestIds>,
      ),
  },
  {
    // T-4750: the registry of the kinds cannot be read: the banner with the retry.
    name: 'hr-orders-new-menu-error',
    routes: [listRoute(ORDERS), orderRoute, failingKindsRoute, settingsRoute],
    render: () => page(<HrOrdersPage />),
  },
  {
    // T-4750: the dialog of the order to cancel while the list loads (the skeleton of the table).
    name: 'hr-orders-new-menu-cancel-loading',
    routes: [pendingListRoute, orderRoute, kindsRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-orders-new', 'hr-orders-new-cancellation']}>
          <HrOrdersPage />
        </ClickTestIds>,
      ),
  },
  {
    // T-4750: the dialog of the order to cancel over a cut register (the notice of the cap).
    name: 'hr-orders-new-menu-cancel-truncated',
    routes: [listRoute(ORDERS, true), orderRoute, kindsRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-orders-new', 'hr-orders-new-cancellation']}>
          <HrOrdersPage />
        </ClickTestIds>,
      ),
  },
  {
    // T-4750: the dialog of the order to cancel with no order to cancel (the empty state).
    name: 'hr-orders-new-menu-cancel-empty',
    routes: [listRoute([]), orderRoute, kindsRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-orders-new', 'hr-orders-new-cancellation']}>
          <HrOrdersPage />
        </ClickTestIds>,
      ),
  },
  {
    // T-4750: the dialog of the order to cancel when the server refuses the list (the banner with
    // its retry).
    name: 'hr-orders-new-menu-cancel-error',
    routes: [failingListRoute(500), orderRoute, kindsRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-orders-new', 'hr-orders-new-cancellation']}>
          <HrOrdersPage />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-orders-empty',
    routes: [listRoute([]), orderRoute, kindsRoute, settingsRoute],
    render: () => page(<HrOrdersPage />),
  },
  {
    name: 'hr-orders-truncated',
    routes: [listRoute(ORDERS, true), orderRoute, kindsRoute, settingsRoute],
    render: () => page(<HrOrdersPage />),
  },
  {
    name: 'hr-order-draft',
    routes: [signerChoicesRoute(), listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute],
    render: () => page(<HrOrdersPage orderId="o-2" />),
  },
  {
    name: 'hr-order-approved',
    routes: [signerChoicesRoute(), listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute],
    render: () => page(<HrOrdersPage orderId="o-1" />),
  },
  {
    // T-4829 (the gap analysis P-03): the section of the history under the order, with the facts of
    // the life of the order.
    name: 'hr-order-history',
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute],
    render: () => page(<HrOrdersPage orderId="o-1" />),
  },
  {
    // T-4829: the order has no fact yet: the empty state of the section.
    name: 'hr-order-history-empty',
    routes: [
      historyRoute({ items: [], truncated: false }),
      listRoute(ORDERS),
      orderRoute,
      kindsRoute,
      settingsRoute,
    ],
    render: () => page(<HrOrdersPage orderId="o-1" />),
  },
  {
    // T-4829: the history holds more facts than the page shows: the notice of the cut.
    name: 'hr-order-history-truncated',
    routes: [
      historyRoute({ items: HISTORY, truncated: true }),
      listRoute(ORDERS),
      orderRoute,
      kindsRoute,
      settingsRoute,
    ],
    render: () => page(<HrOrdersPage orderId="o-1" />),
  },
  {
    // T-4829: the server refuses the history: the banner with the retry.
    name: 'hr-order-history-error',
    routes: [
      historyRoute({ title: 'Fixture refusal', status: 500, detail: 'employees_invalid' }, 500),
      listRoute(ORDERS),
      orderRoute,
      kindsRoute,
      settingsRoute,
    ],
    render: () => page(<HrOrdersPage orderId="o-1" />),
  },
  {
    name: 'hr-order-cancelling',
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-order-cancel']}>
          <HrOrdersPage orderId="o-1" />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-orders-loading',
    routes: [pendingListRoute, orderRoute, kindsRoute, settingsRoute],
    render: () => page(<HrOrdersPage />),
  },
  {
    name: 'hr-orders-error',
    routes: [failingListRoute(500), orderRoute, settingsRoute],
    render: () => page(<HrOrdersPage />),
  },
  {
    name: 'hr-orders-denied',
    routes: [failingListRoute(403), orderRoute, settingsRoute],
    render: () => page(<HrOrdersPage />),
  },
  {
    name: 'hr-order-denied',
    routes: [listRoute(ORDERS), deniedOrderRoute, settingsRoute],
    render: () => page(<HrOrdersPage orderId="o-1" />),
  },
  {
    name: 'hr-order-refusal',
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-order-save']}>
          <HrOrdersPage orderId="o-3" />
        </ClickTestIds>,
      ),
  },
  {
    // T-5689: the approval the server refuses because the year of the order date is older than the
    // December of the year before the approval. The banner of the order says the rule.
    name: 'hr-order-refusal-date',
    routes: [listRoute(ORDERS), refusedApproveRoute, orderRoute, kindsRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-order-approve']}>
          <HrOrdersPage orderId="o-23" />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-order-missing-dates',
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-order-save']}>
          <HrOrdersPage orderId="o-4" />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-order-overtime-warning',
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute],
    render: () => page(<HrOrdersPage orderId="o-5" />),
  },
  {
    name: 'hr-order-print-menu',
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-order-print']}>
          <HrOrdersPage orderId="o-1" />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-order-print-refused',
    routes: [listRoute(ORDERS), refusedPrintRoute, orderRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-order-print', 'hr-order-print-pdf-ru']}>
          <HrOrdersPage orderId="o-1" />
        </ClickTestIds>,
      ),
  },
  // T-5637: the preview of an empty form on a phone, where the action is an item of the "⋯" menu.
  {
    name: 'hr-orders-print-empty-phone',
    // The panel of the selected order reads the card of its employee, so the fixture answers that
    // read: the screen then shows the employee of the order and not its error state.
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute, pickerListRoute(PICKER_CARDS), pickerCardRoute],
    render: () =>
      page(
        <ClickAtOnce ids={['hr-orders-print-empty', 'hr-orders-print-empty-bonus']}>
          <HrOrdersPage />
        </ClickAtOnce>,
      ),
  },  {
    name: 'hr-orders-print-empty',
    // The panel of the selected order reads the card of its employee, so the fixture answers that
    // read: the screen then shows the employee of the order and not its error state.
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute, pickerListRoute(PICKER_CARDS), pickerCardRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-orders-print-empty']}>
          <HrOrdersPage />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-orders-print-empty-refused',
    routes: [listRoute(ORDERS), refusedEmptyRoute, orderRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-orders-print-empty', 'hr-orders-print-empty-bonus']}>
          <HrOrdersPage />
        </ClickTestIds>,
      ),
  },
  timeDraft('weekend_work'),
  timeDraft('overtime'),
  timeDraft('business_trip'),
  {
    // The gap analysis P-10 (BP-HR-81): the transfer order opens as a draft in the register, with
    // the pickers of the units and of the positions of the chosen unit.
    name: 'hr-order-transfer',
    initialPath: '/orders/new?kind=transfer',
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute, orgRoute, pickerListRoute(PICKER_CARDS), pickerCardRoute],
    render: () => page(<HrOrdersPage newOrder />),
  },
  {
    // The gap analysis P-10 (BP-HR-81): the saved draft of a transfer, with the values of its body
    // and its employee.
    name: 'hr-order-transfer-draft',
    // The card of the employee is read by the panel of the order (the transfer names its employee in
    // the order itself), so the fixture answers the read of the card: the screen then shows the
    // employee of the order and not its error state.
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute, orgRoute, pickerListRoute(PICKER_CARDS), pickerCardRoute],
    render: () => page(<HrOrdersPage orderId="o-8" />),
  },
  {
    // The gap analysis P-10 (BP-HR-81): the server refuses the save of the transfer (the data
    // checks of the placement), so the panel shows the refusal in its banner.
    name: 'hr-order-transfer-refusal',
    routes: [
      refusedTransferSaveRoute,
      listRoute(ORDERS),
      orderRoute,
      kindsRoute,
      settingsRoute,
      orgRoute,
      pickerListRoute(PICKER_CARDS),
      pickerCardRoute,
    ],
    render: () =>
      page(
        <ClickTestIds ids={['hr-order-save']}>
          <HrOrdersPage orderId="o-8" />
        </ClickTestIds>,
      ),
  },
  {
    // The gap analysis P-10 (BP-HR-81): the transfer names no date the move begins: the screen
    // names the empty date under its field and writes nothing.
    name: 'hr-order-transfer-no-date',
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute, orgRoute, pickerListRoute(PICKER_CARDS), pickerCardRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-order-save']}>
          <HrOrdersPage orderId="o-10" />
        </ClickTestIds>,
      ),
  },
  {
    // The gap analysis P-10 (BP-HR-81): the org structure cannot be read, so the pickers of the
    // transfer show the load error (the danger banner with its retry).
    name: 'hr-order-transfer-units-unavailable',
    routes: [
      failingOrgRoute,
      listRoute(ORDERS),
      orderRoute,
      kindsRoute,
      settingsRoute,
      pickerListRoute(PICKER_CARDS),
      pickerCardRoute,
    ],
    render: () => page(<HrOrdersPage orderId="o-8" />),
  },
  {
    // The gap analysis P-10 (BP-HR-81): the approved transfer order with its print menu open (the
    // kind has a print form, so the button of a draft says "not approved yet" and the button of an
    // approved order opens the menu of the format and the language).
    name: 'hr-order-transfer-print-menu',
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute, orgRoute, pickerListRoute(PICKER_CARDS), pickerCardRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-order-print']}>
          <HrOrdersPage orderId="o-11" />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-orders-director',
    routes: [signListRoute, signOneRoute, settingsRoute],
    render: () => directorPage(<HrOrdersPage />),
  },
  {
    name: 'hr-order-director',
    routes: [signListRoute, signOneRoute, settingsRoute],
    render: () => directorPage(<HrOrdersPage orderId="o-1" />),
  },
  {
    name: 'hr-orders-director-empty',
    routes: [signEmptyRoute, signOneRoute, settingsRoute],
    render: () => directorPage(<HrOrdersPage />),
  },
  {
    name: 'hr-orders-director-error',
    routes: [signErrorRoute, signOneRoute, settingsRoute],
    render: () => directorPage(<HrOrdersPage />),
  },
  {
    name: 'hr-order-director-notfound',
    routes: [signListRoute, signNotFoundRoute, settingsRoute],
    render: () => directorPage(<HrOrdersPage orderId="o-9" />),
  },
  {
    // REQ-971: the open list of the new position of a transfer: the empty choice stands first.
    name: 'hr-picker-transfer-position',
    routes: [listRoute(ORDERS), orderRoute, kindsRoute, settingsRoute, orgRoute, pickerListRoute(PICKER_CARDS), pickerCardRoute],
    render: () =>
      page(
        <OpenPicker name="hr-transfer-position">
          <HrOrdersPage orderId="o-8" />
        </OpenPicker>,
      ),
  },
]
