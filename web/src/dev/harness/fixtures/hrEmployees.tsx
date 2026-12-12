/** Harness fixtures of the employee screens (HR slice H1, build row W2; BP-HR-03): the list of the cards, the
 *  empty list, the create form, the card and the change log of the card. Invented employees only (D-261):
 *  no name of a real person is in this file. Own file (one registry line). */
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import HrEmployeeCardPage from '@/modules/hr/HrEmployeeCardPage'
import HrEmployeeCreatePage from '@/modules/hr/HrEmployeeCreatePage'
import HrEmployeesPage from '@/modules/hr/HrEmployeesPage'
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
