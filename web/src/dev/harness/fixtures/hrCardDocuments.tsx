/** Harness fixtures of the tab "Documents" of the employee card (HR slice H7, build row H7-3; BP-HR-71):
 *  the list of the documents of the employee, the empty list, the menu "New document" open and the load
 *  error. Invented employees and invented orders only (D-261): no name of a real person is in this file.
 *  Own file (one registry line). */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import HrEmployeesPage from '@/modules/hr/HrEmployeesPage'
import HrOrdersPage from '@/modules/hr/HrOrdersPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

/** An invented card of the company. */
const CARD = {
  record_id: 'card-1',
  personnel_number: '000001',
  org_unit_id: 'unit-1',
  position_id: 'pos-1',
  surname: 'Invented',
  name: 'Employee',
  patronymic: 'Testovich',
  gender: 'male',
  status: 'working',
  birth_date: '1990-01-15',
  citizenship: 'Inventedland',
  iin: '000000000001',
  registration_address: 'Invented Street 1',
  residence_address: 'Invented Street 1',
  pensioner: false,
  disability: false,
}

const CARDS = [CARD]

/** An invented bonus order of the company: an approved one with a number and a draft one without. */
const APPROVED_ORDER = {
  record_id: 'order-1',
  kind: 'bonus',
  series: 'k',
  state: 'approved',
  order_date: '2026-12-01',
  number: 'К-000001',
  title: 'Invented bonus',
  body: { reason: 'Invented reason', lines: [{ employee_id: 'card-1', amount: '1500.50' }] },
  employees: ['card-1'],
}

const DRAFT_ORDER = {
  record_id: 'order-2',
  kind: 'bonus',
  series: 'k',
  state: 'draft',
  order_date: '2026-12-02',
  body: { reason: 'Invented reason', lines: [{ employee_id: 'card-1', amount: '1500.50' }] },
  employees: ['card-1'],
}

const UNIT = { record_id: 'unit-1', field_values: { name: 'Invented Unit', code: 'U-1' } }
const POSITION = { record_id: 'pos-1', field_values: { name: 'Invented Position', code: 'P-1' } }

const employeesRoute: FixtureRoute = {
  match: (path, method) => path.split('?')[0] === '/api/v1/modules/hr/employees' && method === 'GET',
  reply: () => ({ status: 200, body: { items: CARDS, next_cursor: null } }),
}
const cardRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/card-1' && method === 'GET',
  reply: () => ({ status: 200, body: CARD }),
}
/** The documents of the card: the orders that name the employee or carry it in a line, and the kinds the
 *  company offers under "New document" (the module setting `unlinked_kinds`). The default is the list the
 *  server stores today (the five kinds written by hand: the bonus, the work on a day off, the overtime, the
 *  business trip and the transfer). */
const documentsRoute = (
  orders: unknown[],
  kinds: string[] = ['bonus', 'weekend_work', 'overtime', 'business_trip', 'transfer'],
): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/employees/card-1/documents' && method === 'GET',
  reply: () => ({ status: 200, body: { items: orders, truncated: false, unlinked_kinds: kinds } }),
})
const orgUnitRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
  reply: (_state, _path, body) => ({
    status: 200,
    body: {
      items: (body as { entity_type?: string })?.entity_type === 'org_position' ? [POSITION] : [UNIT],
      next_cursor: null,
    },
  }),
}
/** The registry of the kinds the caller may create (T-5096): the answer of the server, in the order the
 *  server lists them (the kinds sorted by their name). The menu "New document" of the card is built
 *  from this list: the kinds of the company's list whose start is a draft. */
const orderKindsRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/order-kinds' && method === 'GET',
  reply: () => ({
    status: 200,
    body: {
      items: [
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
        { kind: 'transfer', available: true, start: 'draft', permission: 'HrAccess' },
        { kind: 'weekend_work', available: true, start: 'draft', permission: 'HrAccess' },
      ],
    },
  }),
}
/** The register of the orders: the draft form of the card opens in the pane of the register. */
const ordersRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/orders' && method === 'GET',
  reply: () => ({ status: 200, body: { items: [APPROVED_ORDER], truncated: false } }),
}
/** The zone of the tenant: the date of a new order is today in this zone. */
const settingsRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/tenant/settings' && method === 'GET',
  reply: () => ({
    status: 200,
    body: { tenant_id: 'harness-tenant', app_name: 'Invented Company', timezone: 'Asia/Almaty' },
  }),
}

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

/** The menu "New document" open: the shot tool cannot press the button, so the fixture presses it
 *  itself. The button appears only when the server has answered with the kinds of the company, so
 *  the poll repeats until the trigger is there (the pattern of `ClickButton` in assetsDocuments). */
function OpenNewDocumentMenu(): null {
  useEffect(() => {
    const timer = window.setInterval(() => {
      const trigger = document.querySelector('[data-testid="hr-employee-documents-new"]')
      if (trigger instanceof HTMLElement) {
        trigger.click()
        window.clearInterval(timer)
      }
    }, 100)
    return () => window.clearInterval(timer)
  }, [])
  return null
}

export const hrCardDocumentScreens: HarnessScreen[] = [
  {
    // The tab "Documents" of the card: the documents of the employee with their kind, number, date and state.
    name: 'hr-employee-documents',
    initialPath: '/admin/hr/employees/card-1',
    routePattern: '/admin/hr/employees/:id',
    routes: [employeesRoute, cardRoute, documentsRoute([APPROVED_ORDER, DRAFT_ORDER]), orderKindsRoute, orgUnitRoute],
    render: () => page(<HrEmployeesPage employeeId="card-1" initialTab="documents" />),
  },
  {
    // A company whose employee has no document yet: the empty state of the tab with the button that starts one.
    name: 'hr-employee-documents-empty',
    initialPath: '/admin/hr/employees/card-1',
    routePattern: '/admin/hr/employees/:id',
    routes: [employeesRoute, cardRoute, documentsRoute([]), orderKindsRoute, orgUnitRoute],
    render: () => page(<HrEmployeesPage employeeId="card-1" initialTab="documents" />),
  },
  {
    // The menu of the kinds the company offers: the trigger of "New document" and its five items.
    name: 'hr-employee-documents-menu',
    initialPath: '/admin/hr/employees/card-1',
    routePattern: '/admin/hr/employees/:id',
    routes: [employeesRoute, cardRoute, documentsRoute([APPROVED_ORDER, DRAFT_ORDER]), orderKindsRoute, orgUnitRoute],
    render: () => (
      <>
        {page(<HrEmployeesPage employeeId="card-1" initialTab="documents" />)}
        <OpenNewDocumentMenu />
      </>
    ),
  },
  {
    // The documents of the employee cannot be read: the banner of the load error with its retry.
    name: 'hr-employee-documents-error',
    initialPath: '/admin/hr/employees/card-1',
    routePattern: '/admin/hr/employees/:id',
    routes: [
      employeesRoute,
      cardRoute,
      {
        match: (path, method) => path === '/api/v1/modules/hr/employees/card-1/documents' && method === 'GET',
        reply: () => ({ status: 500, body: { detail: 'the documents cannot be read' } }),
      },
      orderKindsRoute,
      orgUnitRoute,
    ],
    render: () => page(<HrEmployeesPage employeeId="card-1" initialTab="documents" />),
  },
  {
    // The registry of the kinds cannot be read (T-5096): the menu "New document" shows nothing and the
    // section carries the load error of the system (a danger banner with the one line and the retry).
    name: 'hr-employee-documents-kinds-error',
    initialPath: '/admin/hr/employees/card-1',
    routePattern: '/admin/hr/employees/:id',
    routes: [
      employeesRoute,
      cardRoute,
      documentsRoute([APPROVED_ORDER, DRAFT_ORDER]),
      {
        match: (path, method) => path === '/api/v1/modules/hr/order-kinds' && method === 'GET',
        reply: () => ({ status: 500, body: { detail: 'the kinds cannot be read' } }),
      },
      orgUnitRoute,
    ],
    render: () => page(<HrEmployeesPage employeeId="card-1" initialTab="documents" />),
  },
  {
    // The draft form of a document that starts from the card: the first line carries the employee of the
    // card already (the "New document" menu of the card opens it with `?kind=bonus&employee=card-1`).
    name: 'hr-order-prefilled',
    initialPath: '/admin/hr/orders/new?kind=bonus&employee=card-1',
    routePattern: '/admin/hr/orders/new',
    routes: [ordersRoute, settingsRoute],
    render: () => page(<HrOrdersPage newOrder />),
  },
]
