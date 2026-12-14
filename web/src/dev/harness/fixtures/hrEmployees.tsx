/** Harness fixtures of the employee screens (HR slice H1, build row W2; BP-HR-03): the list of the cards, the
 *  empty list, the create form, the card and the change log of the card. Invented employees only (D-261):
 *  no name of a real person is in this file. Own file (one registry line). */
import { useEffect, type ReactElement } from 'react'
import { useIntl } from 'react-intl'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { dismissToast, getToastSnapshot, useToast } from '@/hooks/useToast'
import HrEmployeeCardPage from '@/modules/hr/HrEmployeeCardPage'
import HrEmployeeCreatePage from '@/modules/hr/HrEmployeeCreatePage'
import HrEmployeesPage from '@/modules/hr/HrEmployeesPage'
import { HrIntlProvider } from '@/modules/hr/hrMessages'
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
  family_data: 'Invented family',
  education: 'Invented education',
  pensioner: false,
  disability: false,
}

const CARDS = [CARD, { ...CARD, record_id: 'card-2', personnel_number: '000002', surname: 'Invented', name: 'Second' }]

const UNIT = { record_id: 'unit-1', field_values: { name: 'Invented Unit', code: 'U-1' } }
const POSITION = { record_id: 'pos-1', field_values: { name: 'Invented Position', code: 'P-1' } }

const employeesRoute = (cards: unknown[]): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/employees' && method === 'GET',
  reply: () => ({ status: 200, body: { items: cards, next_cursor: null } }),
})
const cardRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/card-1' && method === 'GET',
  reply: () => ({ status: 200, body: CARD }),
}
const historyRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/card-1/history' && method === 'GET',
  reply: () => ({
    status: 200,
    body: {
      items: [
        {
          field: 'residence_address',
          old_value: 'Invented Street 1',
          new_value: 'Invented Street 2',
          actor_id: 'u-1',
          actor_display_name: 'Invented Officer',
          changed_at: '2026-12-01T09:00:00Z',
        },
      ],
      truncated: false,
    },
  }),
}
const orgUnitRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
  reply: (_state, _path, body) => ({
    status: 200,
    body: { items: (body as { entity_type?: string })?.entity_type === 'org_position' ? [POSITION] : [UNIT], next_cursor: null },
  }),
}

/** The lists of the units and of the positions are a part of the company: the read of the screen stops at its
 *  bound and the screen says so (owner checklist 15). The fixture answers a next page for ever, so the read
 *  of the hook reaches its bound. */
const orgUnitPagedRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
  reply: (_state, _path, body) => ({
    status: 200,
    body: {
      items: (body as { entity_type?: string })?.entity_type === 'org_position' ? [POSITION] : [UNIT],
      next_cursor: 'next-page',
    },
  }),
}

/** The warning of the server after a create that another card of the company has the same full name (A-31).
 *  The create page fires this toast itself when the answer of the server carries the warning; the shot tool
 *  cannot press the Save button, so the fixture fires the same toast, in the language of the screen.
 *
 *  The toast of the shell closes itself after four seconds, while the shot tool takes its picture at a moment
 *  of its own: the fixture keeps ONE warning on the screen (the previous one is dismissed before the next is
 *  fired) instead of losing it before the picture. The picture is of the shell's own toast, unchanged. */
function ServerWarningToast(): ReactElement {
  const toast = useToast()
  const intl = useIntl()
  const message = intl.formatMessage({ id: 'hr.employees.warning.sameFullName' })
  useEffect(() => {
    let current: string | undefined
    const fire = () => {
      if (current) dismissToast(current)
      toast.warning(message)
      current = getToastSnapshot()[0]?.id
    }
    fire()
    const timer = window.setInterval(fire, 1500)
    return () => {
      window.clearInterval(timer)
      if (current) dismissToast(current)
    }
  }, [message, toast])
  return <ToastContainer />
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

export const hrEmployeeScreens: HarnessScreen[] = [
  { name: 'hr-employees', routes: [employeesRoute(CARDS), orgUnitRoute], render: () => page(<HrEmployeesPage />) },
  { name: 'hr-employees-empty', routes: [employeesRoute([]), orgUnitRoute], render: () => page(<HrEmployeesPage />) },
  {
    // A search that matched nobody: the list is empty and the search is applied, so the screen says that the
    // search found nothing (not that the company has no employees).
    name: 'hr-employees-no-match',
    routes: [employeesRoute([]), orgUnitRoute],
    render: () => page(<HrEmployeesPage initialSearch={{ by: 'surname', value: 'NoSuchEmployee' }} />),
  },
  { name: 'hr-employees-create', routes: [employeesRoute(CARDS), orgUnitRoute], render: () => page(<HrEmployeeCreatePage />) },
  {
    // The create form after a save that the server answered with the warning of the same full name (A-31).
    name: 'hr-employees-create-warning',
    routes: [employeesRoute(CARDS), orgUnitRoute],
    render: () => (
      <>
        {page(<HrEmployeeCreatePage />)}
        <HrIntlProvider>
          <ServerWarningToast />
        </HrIntlProvider>
      </>
    ),
  },
  {
    // The create form of a company whose lists of the units and of the positions are longer than the read of
    // the screen: the screen says that the lists are a part.
    name: 'hr-employees-create-limited',
    routes: [employeesRoute(CARDS), orgUnitPagedRoute],
    render: () => page(<HrEmployeeCreatePage />),
  },
  {
    name: 'hr-employee-card',
    initialPath: '/admin/hr/employees/card-1',
    routePattern: '/admin/hr/employees/:id',
    routes: [cardRoute, historyRoute, orgUnitRoute],
    render: () => page(<HrEmployeeCardPage />),
  },
  {
    name: 'hr-employee-card-history',
    initialPath: '/admin/hr/employees/card-1',
    routePattern: '/admin/hr/employees/:id',
    routes: [cardRoute, historyRoute, orgUnitRoute],
    render: () => page(<HrEmployeeCardPage initialTab="history" />),
  },
]
