/** Harness fixtures of the purchase request screen (BP-PROCUREMENT-14): the list with the record, the record by
 *  URL, the empty list, and the form of a request (BP-PROCUREMENT-15). Invented data only. Own file (one registry line). */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { RequirePermission } from '@/auth/access'
import PurchaseRequestsPage from '@/modules/procurement/PurchaseRequestsPage'
import type { UserSession } from '@/types/api'
import { holdHarnessReady } from '../fixtureFetch'
import { OpenPicker } from '../fixtureFocus'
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
/** The pickers of the form: the active org units and the active units of measure. */
const UNIT = { record_id: 'u-1', entity_type: 'org_unit', deleted: false, field_values: { code: 'WH', name: 'Warehouse' } }
/** The units of measure of the picker of a line: a short list (the design of 1 Jan 2027: a unit is chosen
 *  from a short list, so its field says "Choose" and not the long hint of a search). */
const UOMS = [
  { record_id: 'm-1', entity_type: 'catalog_uom', deleted: false, field_values: { code: 'pcs', name: 'pieces' } },
  { record_id: 'm-2', entity_type: 'catalog_uom', deleted: false, field_values: { code: 'kg', name: 'kilogram' } },
  { record_id: 'm-3', entity_type: 'catalog_uom', deleted: false, field_values: { code: 'm', name: 'metre' } },
  { record_id: 'm-4', entity_type: 'catalog_uom', deleted: false, field_values: { code: 'l', name: 'litre' } },
]
const formRoutes: FixtureRoute[] = [...routes,
  {
    match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
    reply: (_state, _path, body) => {
      const type = (body as { entity_type?: string } | undefined)?.entity_type
      return { status: 200, body: { items: type === 'catalog_uom' ? UOMS : [UNIT], next_cursor: null } }
    },
  },
]
/** The answer of the raise: the draft the server saved, with the totals it calculated (exact decimals, normalized). */
const DRAFT = { document_id: 'd-9', version_no: 1, status: 'draft', content: { total: '35', lines: [{ line_total: '35' }] } }
/** The answer of the submit: the issued version, its number and its hash. */
const ISSUED = { document_id: 'd-9', version_no: 1, content_hash: null, number: 'PR-2026-00009', state: 'submitted' }
/** The refusal of the raise: the server names every wrong field (the lines are numbered from 1). */
const REFUSED = {
  title: 'Unprocessable Entity',
  status: 422,
  errors: [
    { field: 'lines[1].quantity', code: 'invalid' },
    { field: 'department_id', code: 'required' },
    { field: 'lines', code: 'required' },
  ],
}
const raisedRoutes: FixtureRoute[] = [...formRoutes,
  {
    match: (path, method) => path === '/api/v1/modules/procurement/purchase-requests' && method === 'POST',
    reply: () => ({ status: 201, body: DRAFT }),
  },
]
const submittedRoutes: FixtureRoute[] = [...raisedRoutes,
  {
    match: (path, method) => path === '/api/v1/modules/procurement/purchase-requests/d-9/submit' && method === 'POST',
    reply: () => ({ status: 200, body: ISSUED }),
  },
]
const refusedRoutes: FixtureRoute[] = [...formRoutes,
  {
    match: (path, method) => path === '/api/v1/modules/procurement/purchase-requests' && method === 'POST',
    reply: () => ({ status: 422, body: REFUSED }),
  },
]
/** Harness only: drives the form (a shot cannot click). Clicks the buttons of `clicks` one after the other, each once
 *  it exists and is not disabled (the submit of the draft is disabled until the draft is saved), and holds the ready
 *  signal until the state named by `until` is on the screen. */
function Driver({ clicks, until }: { clicks: string[]; until: string }): ReactElement {
  useEffect(() => {
    let step = 0
    let tries = 0
    const release = holdHarnessReady()
    const stop = (timer: number) => {
      window.clearInterval(timer)
      release()
    }
    const timer = window.setInterval(() => {
      if (document.querySelector(until)) {
        stop(timer)
        return
      }
      const el = document.querySelector<HTMLButtonElement>(clicks[step] ?? '')
      if (el && !el.disabled) {
        el.click()
        step += 1
      } else if (++tries > 300) {
        stop(timer)
      }
    }, 50)
    return () => stop(timer)
  }, [clicks, until])
  return <PurchaseRequestsPage newRequest />
}
const closedRoutes: FixtureRoute[] = [routes[0], { ...routes[1], reply: () => ({ status: 200, body: { ...DETAIL, fulfilment_status: 'closed' } }) }, lineRoute]
const withLines: FixtureRoute[] = [...routes, lineRoute]
const AUTH = { session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession, isAuthenticated: true } as unknown as AuthContextValue
const ACCESS = { status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions: ['ProcurementRequestRead'] } }
const page = (permissions = ['ProcurementRequestRead']): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={{ ...ACCESS, info: { ...ACCESS.info, permissions } }}>
      <>
        
          <RequirePermission permission="ProcurementRequestRead">
            <PurchaseRequestsPage />
          </RequirePermission>
      </>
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

/** The form of a request (BP-PROCUREMENT-15): the pane of the list of the requests where a requester raises
 *  a request (the rule 2a: a record is written in the pane of the list, never on a page of its own). */
const formPage = (children: ReactElement): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={{ ...ACCESS, info: { ...ACCESS.info, permissions: ['ProcurementRequestRead', 'ProcurementRequestWrite'] } }}>
      <>
        <RequirePermission permission="ProcurementRequestWrite">{children}</RequirePermission></>
    </AccessStateProvider>
  </AuthContext.Provider>
)
/** The three driven states of the form: the refusal of the server, the saved draft and the issued request. */
const REFUSED_FORM = <Driver clicks={['[data-testid="pr-save"]']} until="[data-testid='pr-lines-error']" />
const RAISED_FORM = <Driver clicks={['[data-testid="pr-save"]']} until="[data-testid='pr-draft']" />
const SUBMITTED_FORM = <Driver clicks={['[data-testid="pr-save"]', '[data-testid="pr-submit"]']} until="[data-testid='pr-issued']" />
const formScreen = (name: string, routes: FixtureRoute[], children: ReactElement): HarnessScreen => ({
  name, initialPath: '/new', routePattern: '/new', routes, render: () => formPage(children),
})

export const procurementScreens: HarnessScreen[] = [
  listScreen('procurement-requests'),
  listScreen('procurement-requests-list'),
  // T-5636: the list of a requester, with the main button of the header (the taller header of a phone).
  { name: 'procurement-requests-phone', initialPath: '/requests', routePattern: '/requests', routes, render: () => page(['ProcurementRequestRead', 'ProcurementRequestWrite']) },
  listScreen('procurement-requests-empty'),
  listScreen('procurement-requests-error'),
  { name: 'procurement-requests-denied', routes, render: () => page([]) },
  { name: 'procurement-request-loading', initialPath: '/d-5', routePattern: '/:id', routes: loadingRoutes, render: () => page() },
  { name: 'procurement-request', initialPath: '/d-5', routePattern: '/:id', routes, render: () => page() },
  { name: 'procurement-request-form', initialPath: '/new', routePattern: '/new', routes: formRoutes, render: () => formPage(<PurchaseRequestsPage newRequest />) },
  {
    // REQ-970 slice E: the form of a request with the list of the departments open (a shot cannot click).
    name: 'procurement-request-form-picker',
    initialPath: '/new',
    routePattern: '/new',
    routes: formRoutes,
    render: () => formPage(<OpenPicker picker="pr-department_id"><PurchaseRequestsPage newRequest /></OpenPicker>),
  },
  {
    // REQ-970 slice E (the design of 1 Jan 2027): the form of a request with the list of the units of measure
    // of a line open (a shot cannot click). The list of a line stands low in the form, so the shot of this
    // screen takes a taller window (the field and its list are both in the picture).
    name: 'procurement-request-form-unit-picker',
    initialPath: '/new',
    routePattern: '/new',
    routes: formRoutes,
    render: () => formPage(<OpenPicker picker="pr-line-0-unit_id"><PurchaseRequestsPage newRequest /></OpenPicker>),
  },
  formScreen('procurement-request-form-refused', refusedRoutes, REFUSED_FORM),
  formScreen('procurement-request-form-raised', raisedRoutes, RAISED_FORM),
  formScreen('procurement-request-form-submitted', submittedRoutes, SUBMITTED_FORM),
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
