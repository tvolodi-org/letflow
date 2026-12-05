/** Harness fixtures of the purchase request screen (BP-PROCUREMENT-14): the list with the record, the record by
 *  URL, the empty list, and the form of a request (BP-PROCUREMENT-15). Invented data only. Own file (one registry line). */
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { RequirePermission } from '@/auth/access'
import PurchaseRequestForm from '@/modules/procurement/PurchaseRequestForm'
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
/** The pickers of the form: the active org units and the active units of measure. */
const UNIT = { record_id: 'u-1', entity_type: 'org_unit', deleted: false, field_values: { code: 'WH', name: 'Warehouse' } }
const UOM = { record_id: 'm-1', entity_type: 'catalog_uom', deleted: false, field_values: { code: 'pcs', name: 'pieces' } }
const formRoutes: FixtureRoute[] = [...routes,
  {
    match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
    reply: (_state, _path, body) => {
      const type = (body as { entity_type?: string } | undefined)?.entity_type
      return { status: 200, body: { items: type === 'catalog_uom' ? [UOM] : [UNIT], next_cursor: null } }
    },
  },
]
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

/** The form of a request (BP-PROCUREMENT-15): the page a requester raises a request with. */
const formPage = (): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={{ ...ACCESS, info: { ...ACCESS.info, permissions: ['ProcurementRequestRead', 'ProcurementRequestWrite'] } }}>
      <div className="lf-main"><main className="lf-content">
        <RequirePermission permission="ProcurementRequestWrite"><PurchaseRequestForm /></RequirePermission>
      </main></div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

export const procurementScreens: HarnessScreen[] = [
  listScreen('procurement-requests'),
  listScreen('procurement-requests-list'),
  listScreen('procurement-requests-empty'),
  listScreen('procurement-requests-error'),
  { name: 'procurement-requests-denied', routes, render: () => page([]) },
  { name: 'procurement-request-loading', initialPath: '/d-5', routePattern: '/:id', routes: loadingRoutes, render: () => page() },
  { name: 'procurement-request', initialPath: '/d-5', routePattern: '/:id', routes, render: () => page() },
  { name: 'procurement-request-form', initialPath: '/new', routePattern: '/new', routes: formRoutes, render: () => formPage() },
]
