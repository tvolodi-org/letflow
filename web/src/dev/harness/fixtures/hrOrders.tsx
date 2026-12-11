/** Harness fixtures of the order screens (HR slice H2, row W1; BP-HR-21 to BP-HR-23): the register with its
 *  orders, the empty register, the draft of an order and the approved order with its number. Invented
 *  employees only (D-261). Own file (one registry line). */
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { RequirePermission } from '@/auth/access'
import HrOrderPage from '@/modules/hr/HrOrderPage'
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
const ORDERS = [ORDER, DRAFT]

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] },
}

const listRoute = (items: unknown[]): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/modules/hr/orders' && method === 'GET',
  reply: () => ({ status: 200, body: { items, truncated: false } }),
})
/** One order by its id: the screen reads the order of the route it shows. */
const orderRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/modules/hr/orders/') && method === 'GET',
  reply: (_state, path) => ({
    status: 200,
    body: ORDERS.find((o) => path.endsWith(o.record_id)) ?? ORDER,
  }),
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

export const hrOrdersScreens: HarnessScreen[] = [
  {
    name: 'hr-orders',
    routes: [listRoute(ORDERS), orderRoute],
    render: () => page(<HrOrdersPage />),
  },
  {
    name: 'hr-orders-empty',
    routes: [listRoute([]), orderRoute],
    render: () => page(<HrOrdersPage />),
  },
  {
    name: 'hr-order-draft',
    routes: [listRoute(ORDERS), orderRoute],
    render: () => page(<HrOrderPage orderId="o-2" />),
  },
  {
    name: 'hr-order-approved',
    routes: [listRoute(ORDERS), orderRoute],
    render: () => page(<HrOrderPage orderId="o-1" />),
  },
]
