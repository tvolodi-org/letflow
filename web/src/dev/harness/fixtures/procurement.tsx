/** Harness fixtures of the purchase request screen (BP-PROCUREMENT-14): the list with the record, the record by
 *  URL, the empty list. Invented data only. Own file (one registry line). */
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { RequirePermission } from '@/auth/access'
import PurchaseRequestsPage from '@/modules/procurement/PurchaseRequestsPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const ROW = (n: number, status: string) => ({
  document_id: `d-${n}`, number: `PR-2026-00000${n}`, status, requester: 'ann', version_no: 1 + (n % 2), line_count: n + 1,
  updated_at: `2026-12-0${n}T09:30:00Z`,
})
const ROWS = [ROW(5, 'approved'), ROW(4, 'submitted'), ROW(3, 'returned'), ROW(2, 'rejected'), ROW(1, 'draft')]
const DETAIL = {
  document_id: 'd-5', current_version_no: 2, state: 'approved', approved: true, fulfilment_status: 'partial',
  decisions: [{ decision: 'return', version_no: 1, performer: 'cy', decided_at: '2026-12-02T10:00:00Z' }, { decision: 'approve', version_no: 2, performer: 'cy', decided_at: '2026-12-03T10:00:00Z' }],
}
const LINE = {
  document_id: 'd-5', line_no: 1, quantity: '4', fulfilled_quantity: '0', status: 'open',
  officer: { performer: 'cy', recorded_at: '2026-12-03T11:00:00Z', version_no: 2, user_id: 'ann' }, supplier: null,
  procurement_document: null, cancelled: null,
  history: { officer: [{ performer: 'cy', recorded_at: '2026-12-03T11:00:00Z', version_no: 2, user_id: 'ann' }], supplier: [], procurement_document: [] },
}
const lineRoute: FixtureRoute = {
  match: (path, method) => /\/lines\/\d+$/.test(path) && method === 'GET',
  reply: () => ({ status: 200, body: LINE }),
}
// The line read fails (a 500 problem body): the section shows its load-error state with a retry.
const lineErrorRoute: FixtureRoute = {
  match: (path, method) => /\/lines\/\d+$/.test(path) && method === 'GET',
  reply: () => ({ status: 500, body: { title: 'Fixture error', status: 500 } }),
}
// A line with no recorded event: the history block shows its 'no event yet' sentence.
const noEventsRoute: FixtureRoute = {
  match: (path, method) => /\/lines\/\d+$/.test(path) && method === 'GET',
  reply: () => ({ status: 200, body: { ...LINE, officer: null, history: { officer: [], supplier: [], procurement_document: [] } } }),
}
const routes: FixtureRoute[] = [
  {
    match: (path, method) => path === '/api/v1/modules/procurement/purchase-requests' && method === 'GET',
    reply: (state) => state === 'error'
      ? { status: 500, body: { title: 'Fixture error', status: 500 } }
      : { status: 200, body: { items: state === 'empty' ? [] : ROWS, next_cursor: null } },
  },
  {
    match: (path, method) => /\/purchase-requests\/[^/]+$/.test(path) && method === 'GET',
    reply: () => ({ status: 200, body: DETAIL }),
  },
]
const loadingRoutes: FixtureRoute[] = [routes[0], { ...routes[1], pending: true }]
const closedRoutes: FixtureRoute[] = [routes[0], { ...routes[1], reply: () => ({ status: 200, body: { ...DETAIL, fulfilment_status: 'closed' } }) }, lineRoute]
const withLines: FixtureRoute[] = [...routes, lineRoute]
const AUTH = { session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession, isAuthenticated: true } as unknown as AuthContextValue
const ACCESS = { status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions: ['ProcurementRequestRead'] } }
const page = (permissions = ['ProcurementRequestRead']): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={{ ...ACCESS, info: { ...ACCESS.info, permissions } }}>
      <div className="lf-main">
        <main className="lf-content">
          <RequirePermission permission="ProcurementRequestRead">
            <PurchaseRequestsPage />
          </RequirePermission>
        </main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

const listScreen = (name: string): HarnessScreen => ({ name, initialPath: '/requests', routePattern: '/requests', routes, render: () => page() })

export const procurementScreens: HarnessScreen[] = [
  listScreen('procurement-requests'),
  listScreen('procurement-requests-list'),
  listScreen('procurement-requests-empty'),
  listScreen('procurement-requests-error'),
  { name: 'procurement-requests-denied', routes, render: () => page([]) },
  { name: 'procurement-request-loading', initialPath: '/d-5', routePattern: '/:id', routes: loadingRoutes, render: () => page() },
  { name: 'procurement-request', initialPath: '/d-5', routePattern: '/:id', routes, render: () => page() },
  { name: 'procurement-request-lines', initialPath: '/d-5', routePattern: '/:id', routes: withLines, render: () => page(['ProcurementRequestRead', 'ProcurementLineRecord']) },
  { name: 'procurement-request-lines-closed', initialPath: '/d-5', routePattern: '/:id', routes: closedRoutes, render: () => page(['ProcurementRequestRead', 'ProcurementLineRecord']) },
  { name: 'procurement-request-lines-loading', initialPath: '/d-5', routePattern: '/:id', routes: [...routes, { ...lineRoute, pending: true }], render: () => page(['ProcurementRequestRead', 'ProcurementLineRecord']) },
  { name: 'procurement-request-lines-error', initialPath: '/d-5', routePattern: '/:id', routes: [...routes, lineErrorRoute], render: () => page(['ProcurementRequestRead', 'ProcurementLineRecord']) },
  { name: 'procurement-request-lines-no-events', initialPath: '/d-5', routePattern: '/:id', routes: [...routes, noEventsRoute], render: () => page(['ProcurementRequestRead', 'ProcurementLineRecord']) },
]
