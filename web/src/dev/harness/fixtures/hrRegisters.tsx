/** Harness fixtures of the registers of the hiring (HR slice H3, row B10; BP-HR-34): the contract
 *  register with its rows, the empty register, the assignment register, the states the user meets on
 *  the way there: the skeleton of the loading, the banner of the load error with its retry and the
 *  missing permission. Invented employees only (D-261). Own file (one registry line). */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { RequirePermission } from '@/auth/access'
import HrEmployeeCardPage from '@/modules/hr/HrEmployeeCardPage'
import HrEmployeesPage from '@/modules/hr/HrEmployeesPage'
import HrRegistersPage from '@/modules/hr/HrRegistersPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

/** The rows of the contract register: a number, a date, an employee, a kind and a state. */
const CONTRACTS = [
  {
    record_id: 'cr-1',
    number: '01',
    contract_date: '2026-03-01',
    employee: 'Testov Aman',
    kind: 'open_ended',
    start_date: '2026-03-15',
    end_date: null,
    state: 'valid',
  },
  {
    record_id: 'cr-2',
    number: '02',
    contract_date: '2026-04-10',
    employee: 'Ivanova Saule',
    kind: 'fixed_term',
    start_date: '2026-04-15',
    end_date: '2027-04-15',
    state: 'valid',
  },
  {
    record_id: 'cr-3',
    number: '03',
    contract_date: '2025-11-02',
    employee: 'Sarsembayev Arman',
    kind: 'fixed_term',
    start_date: '2025-11-03',
    end_date: '2026-11-03',
    state: 'ended',
  },
]

/** The rows of the assignment register: an employee, a unit, a position and the two dates. */
const ASSIGNMENTS = [
  {
    record_id: 'as-1',
    employee: 'Testov Aman',
    unit: 'Production',
    position: 'Engineer',
    from_date: '2026-03-15',
    to_date: null,
  },
  {
    record_id: 'as-2',
    employee: 'Ivanova Saule',
    unit: 'Warehouse',
    position: 'Storekeeper',
    from_date: '2026-04-15',
    to_date: null,
  },
  {
    record_id: 'as-3',
    employee: 'Sarsembayev Arman',
    unit: 'Production',
    position: 'Engineer',
    from_date: '2025-11-03',
    to_date: '2026-11-03',
  },
]

/** An invented card of the company (D-261): the card page shows the print menu of its documents. */
const CARD = {
  record_id: 'card-1',
  personnel_number: '000001',
  org_unit_id: 'unit-1',
  position_id: 'pos-1',
  surname: 'Testov',
  name: 'Aman',
  patronymic: 'Inventovich',
  gender: 'male',
  status: 'working',
}

const employeesRoute: FixtureRoute = {
  match: (path, method) => path.split('?')[0] === '/api/v1/modules/hr/employees' && method === 'GET',
  reply: () => ({ status: 200, body: { items: [CARD], next_cursor: null } }),
}
const cardRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/employees/card-1' && method === 'GET',
  reply: () => ({ status: 200, body: CARD }),
}
/** The units and the positions of the company (the card names them). */
const orgRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
  reply: (_state, _path, body) => ({
    status: 200,
    body: {
      items:
        (body as { entity_type?: string })?.entity_type === 'org_position'
          ? [{ record_id: 'pos-1', field_values: { name: 'Engineer', code: 'P-1' } }]
          : [{ record_id: 'unit-1', field_values: { name: 'Production', code: 'U-1' } }],
      next_cursor: null,
    },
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

const contractsRoute = (items: unknown[]): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/registers/contracts' && method === 'GET',
  reply: () => ({ status: 200, body: { items, truncated: false } }),
})
const assignmentsRoute = (items: unknown[]): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/registers/assignments' && method === 'GET',
  reply: () => ({ status: 200, body: { items, truncated: false } }),
})
/** The list of the register that the server never answers: the screen shows the skeleton of the loading. */
const pendingContractsRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/registers/contracts' && method === 'GET',
  pending: true,
  reply: () => ({ status: 200, body: { items: [], truncated: false } }),
}
/** The list of the register that the server refuses: 500 is the banner with the retry, 403 the missing
 *  permission. */
const failingContractsRoute = (status: number): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/registers/contracts' && method === 'GET',
  reply: () => ({ status, body: { title: 'Fixture refusal', status, detail: 'field_invalid' } }),
})
/** The zone of the tenant: the date fields of the period read it. */
const settingsRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/tenant/settings' && method === 'GET',
  reply: () => ({
    status: 200,
    body: { tenant_id: 'harness-tenant', app_name: 'Steppe Supply LLP', timezone: 'Asia/Almaty' },
  }),
}

/** A print the server refuses (the template of the company is out of date): the page shows the reason. */
const refusedPrintRoute = (path: string): FixtureRoute => ({
  match: (p, method) => p.split('?')[0] === path && method === 'GET',
  reply: () => ({ status: 422, body: { title: 'Fixture refusal', status: 422, detail: 'form_template_outdated' } }),
})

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

/** Harness only: clicks the elements with these test ids once each exists, in order (a shot cannot click). */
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

export const hrRegistersScreens: HarnessScreen[] = [
  {
    name: 'hr-registers',
    routes: [contractsRoute(CONTRACTS), assignmentsRoute(ASSIGNMENTS), settingsRoute],
    render: () => page(<HrRegistersPage tab="contracts" />),
  },
  {
    name: 'hr-registers-empty',
    routes: [contractsRoute([]), assignmentsRoute(ASSIGNMENTS), settingsRoute],
    render: () => page(<HrRegistersPage tab="contracts" />),
  },
  {
    name: 'hr-registers-assignments',
    routes: [contractsRoute(CONTRACTS), assignmentsRoute(ASSIGNMENTS), settingsRoute],
    render: () => page(<HrRegistersPage tab="assignments" />),
  },
  {
    name: 'hr-registers-loading',
    routes: [pendingContractsRoute, assignmentsRoute(ASSIGNMENTS), settingsRoute],
    render: () => page(<HrRegistersPage tab="contracts" />),
  },
  {
    name: 'hr-registers-error',
    routes: [failingContractsRoute(500), assignmentsRoute(ASSIGNMENTS), settingsRoute],
    render: () => page(<HrRegistersPage tab="contracts" />),
  },
  {
    name: 'hr-employee-card-print',
    routes: [cardRoute, orgRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-employee-card-print']}>
          <HrEmployeeCardPage id="card-1" />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-employees-print-empty',
    routes: [employeesRoute, cardRoute, orgRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-employees-print-empty']}>
          <HrEmployeesPage />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-employee-card-print-refused',
    routes: [refusedPrintRoute('/api/v1/modules/hr/employees/card-1/print'), cardRoute, orgRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-employee-card-print', 'hr-employee-card-print-hr_contract-pdf-ru']}>
          <HrEmployeeCardPage id="card-1" />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-employees-print-refused',
    routes: [refusedPrintRoute('/api/v1/modules/hr/employees/print-empty'), employeesRoute, cardRoute, orgRoute, settingsRoute],
    render: () =>
      page(
        <ClickTestIds ids={['hr-employees-print-empty', 'hr-employees-print-empty-hr_contract-pdf-ru']}>
          <HrEmployeesPage />
        </ClickTestIds>,
      ),
  },
  {
    name: 'hr-registers-denied',
    routes: [failingContractsRoute(403), assignmentsRoute(ASSIGNMENTS), settingsRoute],
    render: () => page(<HrRegistersPage tab="contracts" />),
  },
]
