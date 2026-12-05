/** Harness fixtures of the purchase request screen (BP-PROCUREMENT-14): the list with the record, the record by
 *  URL, the empty list. Invented data only. Own file (one registry line). */
import { useEffect, type ReactElement } from 'react'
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
const SUBMITTED = { ...DETAIL, state: 'submitted', approved: false, fulfilment_status: null, decisions: [], content_hash: 'a'.repeat(64) }
const DECIDED = { approve: 'approved', reject: 'rejected', return: 'returned' } as const
// After a 2xx decision the record answers the new state and the recorded decision (the buttons are gone).
const decideRoutes = (post: { status: number; body: object }): FixtureRoute[] => {
  let after: string | null = null
  return [
    routes[0],
    {
      match: (path, method) => /\/purchase-requests\/[^/]+$/.test(path) && method === 'GET',
      reply: () => ({
        status: 200,
        body: after === null ? SUBMITTED : { ...SUBMITTED, state: after, decisions: [{ decision: after === 'approved' ? 'approve' : after === 'rejected' ? 'reject' : 'return', version_no: 2, performer: 'cy', decided_at: '2026-12-05T10:00:00Z' }] },
      }),
    },
    {
      match: (path, method) => /\/decisions$/.test(path) && method === 'POST',
      reply: (_s, _p, body) => {
        if (post.status < 300) after = DECIDED[(body as { decision?: keyof typeof DECIDED } | undefined)?.decision ?? 'approve']
        return post
      },
    },
  ]
}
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

/** Clicks one decision button once it renders, so the refusal that follows can be captured. */
function Click({ kind, children }: { kind: string; children: ReactElement }) {
  useEffect(() => {
    const id = window.setInterval(() => {
      const b = document.querySelector<HTMLButtonElement>(`[data-testid="pr-decide-${kind}"]`)
      if (b) { window.clearInterval(id); b.click() }
    }, 100)
    return () => window.clearInterval(id)
  }, [kind])
  return children
}
const DECIDE = ['ProcurementRequestRead', 'ProcurementRequestDecide']
const decideScreen = (name: string, post: { status: number; body: object } | null, kind?: string): HarnessScreen => ({
  name, initialPath: '/d-4', routePattern: '/:id', routes: decideRoutes(post ?? { status: 200, body: {} }),
  render: () => (kind ? <Click kind={kind}>{page(DECIDE)}</Click> : page(DECIDE)),
})
const refuse = (status: number, reason?: string) => ({ status, body: { title: 'Refused', status, ...(reason ? { reason } : {}) } })

const listScreen = (name: string): HarnessScreen => ({ name, initialPath: '/requests', routePattern: '/requests', routes, render: () => page() })

export const procurementScreens: HarnessScreen[] = [
  listScreen('procurement-requests'),
  listScreen('procurement-requests-list'),
  listScreen('procurement-requests-empty'),
  listScreen('procurement-requests-error'),
  { name: 'procurement-requests-denied', routes, render: () => page([]) },
  { name: 'procurement-request-loading', initialPath: '/d-5', routePattern: '/:id', routes: loadingRoutes, render: () => page() },
  { name: 'procurement-request', initialPath: '/d-5', routePattern: '/:id', routes, render: () => page() },
  decideScreen('procurement-decide', null),
  decideScreen('procurement-decide-self', refuse(403, 'self_decision'), 'approve'),
  decideScreen('procurement-decide-closed', refuse(409, 'version_closed'), 'reject'),
  decideScreen('procurement-decide-failed', refuse(500), 'return'),
  decideScreen('procurement-decide-done', { status: 201, body: {} }, 'approve'),
  { name: 'procurement-request-lines', initialPath: '/d-5', routePattern: '/:id', routes: withLines, render: () => page(['ProcurementRequestRead', 'ProcurementLineRecord']) },
  { name: 'procurement-request-lines-closed', initialPath: '/d-5', routePattern: '/:id', routes: closedRoutes, render: () => page(['ProcurementRequestRead', 'ProcurementLineRecord']) },
  { name: 'procurement-request-lines-loading', initialPath: '/d-5', routePattern: '/:id', routes: [...routes, { ...lineRoute, pending: true }], render: () => page(['ProcurementRequestRead', 'ProcurementLineRecord']) },
  { name: 'procurement-request-lines-error', initialPath: '/d-5', routePattern: '/:id', routes: [...routes, lineErrorRoute], render: () => page(['ProcurementRequestRead', 'ProcurementLineRecord']) },
  { name: 'procurement-request-lines-no-events', initialPath: '/d-5', routePattern: '/:id', routes: [...routes, noEventsRoute], render: () => page(['ProcurementRequestRead', 'ProcurementLineRecord']) },
]
