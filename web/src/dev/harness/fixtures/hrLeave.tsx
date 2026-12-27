/** Harness fixtures of the leave screens (HR slice H5, build row H5-6; BP-HR-51, BP-HR-52): the tab
 *  "Leave" of the employee card, the application with the server's count and warnings, the correction
 *  with a refusal, and the leave order as a draft and as an approved order. Invented people only (D-261).
 *  Own file (one registry line). */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import HrEmployeesPage from '@/modules/hr/HrEmployeesPage'
import HrOrdersPage from '@/modules/hr/HrOrdersPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessLang, HarnessScreen } from '../types'

const card = (status: string) => ({
  record_id: 'card-1',
  personnel_number: '000001',
  surname: 'Invented',
  name: 'Employee',
  patronymic: 'Testovich',
  gender: 'male',
  status,
})

const at = (path: string, method: string, body: unknown, status = 200): FixtureRoute => ({
  match: (p, m) => p === `/api/v1/modules/hr${path}` && m === method,
  reply: () => ({ status, body }),
})

const MOVEMENTS = {
  employee_card_id: 'card-1',
  balance: '-3.50',
  movements: [
    { id: 'm1', date: '2026-06-10', kind: 'taken', days: '-5.00' },
    { id: 'm2', date: '2026-05-02', kind: 'correction', days: '1.50', reason: 'Invented opening balance' },
  ],
  as_of: '2026-12-27',
  earned: '4.50',
  recalculated_balance: '1.00',
  accrual: [
    { date: '2026-10-01', days: '1.50' },
    { date: '2026-11-01', days: '1.50' },
    { date: '2026-12-01', days: '1.50' },
  ],
}
/** A card with no assignment row: the accrual starts at the first assignment, so there are no
 *  earned days and no accrual line (the server sends earned null). */
const NO_ASSIGNMENT = {
  employee_card_id: 'card-1',
  balance: '0.00',
  movements: [],
  as_of: '2026-12-27',
  earned: null,
  recalculated_balance: '0.00',
  accrual: [],
}
const PREVIEW = {
  count: { days: 11, excluded: ['2026-03-09'], setting: 'excluded' },
  balance: '10.00',
  warnings: [{ code: 'balance_exceeded', excess: '1.00' }, { code: 'colleague_on_leave' }],
}
const order = (state: string, body: object, extra: object = {}) => ({
  record_id: 'order-9',
  kind: 'leave',
  series: 'k',
  state,
  order_date: '2026-02-20',
  basis: 'Invented application',
  employees: ['card-1'],
  body: { application_id: 'app-1', leave_type: 'annual_leave', date_from: '2026-03-02', date_to: '2026-03-13', ...body },
  ...extra,
})

const cardRoutes = (status = 'working', movements: unknown = MOVEMENTS, balanceStatus = 200): FixtureRoute[] => [
  at('/employees', 'GET', { items: [card(status)], next_cursor: null }),
  at('/employees/card-1', 'GET', card(status)),
  at('/employees/card-1/leave-balance', 'GET', movements, balanceStatus),
  {
    match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
    reply: () => ({ status: 200, body: { items: [], next_cursor: null } }),
  },
]

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] },
}

const page = (element: ReactElement): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={ACCESS}>
      <div className="lf-main">
        <main className="lf-content">{element}</main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

/** One step of a scripted screen: press the element of a test id, or type into the nth date field. */
type Step = { click: string } | { type: [number, string] }

/** The shot tool presses nothing, so the fixture does: each step waits until its element is there. */
function Play({ steps }: { steps: Step[] }): null {
  useEffect(() => {
    let i = 0
    const timer = window.setInterval(() => {
      const step = steps[i]
      if (!step) return window.clearInterval(timer)
      if ('click' in step) {
        const el = document.querySelector<HTMLButtonElement>(`[data-testid="${step.click}"]`)
        if (!el || el.disabled) return
        el.click()
      } else {
        const el = document.querySelectorAll<HTMLInputElement>('[aria-labelledby="hr-leave-application-title"] .lf-date input[type="text"]')[step.type[0]]
        if (!el) return
        Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(el, step.type[1])
        el.dispatchEvent(new Event('input', { bubbles: true }))
      }
      i += 1
    }, 10)
    return () => window.clearInterval(timer)
  }, [steps])
  return null
}

const day = (lang: HarnessLang, iso: string) => (lang === 'en' ? iso : iso.split('-').reverse().join('-'))
const application = (lang: HarnessLang): Step[] => [
  { click: 'hr-leave-start' },
  { type: [1, day(lang, '2026-03-02')] },
  { type: [2, day(lang, '2026-03-13')] },
  { click: 'hr-leave-save' },
]
const STEPS: Record<HarnessLang, Step[]> = { en: application('en'), ru: application('ru'), kk: application('kk') }
const CORRECTION: Step[] = [{ click: 'hr-leave-correct' }, { click: 'hr-leave-correction-save' }]

const tab = (name: string, routes: FixtureRoute[], steps?: (lang: HarnessLang) => Step[]): HarnessScreen => ({
  name,
  initialPath: '/admin/hr/employees/card-1',
  routePattern: '/admin/hr/employees/:id',
  routes,
  render: ({ lang }) => (
    <>
      {page(<HrEmployeesPage employeeId="card-1" initialTab="leave" />)}
      {steps && <Play steps={steps(lang)} />}
    </>
  ),
})
const orderScreen = (name: string, value: unknown): HarnessScreen => ({
  name,
  initialPath: '/admin/hr/orders/order-9',
  routePattern: '/admin/hr/orders/:id',
  routes: [
    at('/orders', 'GET', { items: [value], truncated: false }),
    at('/orders/order-9', 'GET', value),
    at('/employees/card-1', 'GET', card('working')),
  ],
  render: () => page(<HrOrdersPage orderId="order-9" />),
})

export const hrLeaveScreens: HarnessScreen[] = [
  tab('hr-leave-balance', cardRoutes()),
  tab('hr-leave-empty', cardRoutes('working', NO_ASSIGNMENT)),
  tab('hr-leave-error', cardRoutes('working', { detail: 'the balance cannot be read' }, 500)),
  tab('hr-leave-not-working', cardRoutes('candidate')),
  tab('hr-leave-application', [...cardRoutes(), at('/leave-applications', 'POST', { record_id: 'app-1', state: 'draft', ...PREVIEW }, 201)], (lang) => STEPS[lang]),
  tab('hr-leave-recount', [...cardRoutes(), at('/leave-applications', 'POST', { record_id: 'app-1', state: 'draft', ...PREVIEW }, 201)], (lang) => [
    ...STEPS[lang],
    { click: 'hr-leave-days' },
    { type: [2, day(lang, '2026-03-20')] },
  ]),
  tab(
    'hr-leave-correction',
    [...cardRoutes(), at('/employees/card-1/leave-balance/corrections', 'POST', { detail: 'reason_required' }, 422)],
    () => CORRECTION,
  ),
  orderScreen('hr-leave-order-draft', order('draft', {}, PREVIEW)),
  orderScreen('hr-leave-order-approved', order('approved', { counted_days: 11, excluded_holidays: 1 }, { number: 'К-000002' })),
]
