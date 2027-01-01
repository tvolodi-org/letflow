/** Harness fixtures of the maintenance plan screen (BP-MAINTENANCE-29, M-9) and of its class section
 *  (BP-MAINTENANCE-24, M-6): the next due dates of one card, the empty plan, the move dialog, the read-only
 *  view, the link of a class and the exceptions of the work types. Invented data only. Own file (one registry
 *  line). */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import MaintenancePlanPage from '@/modules/maintenance/MaintenancePlanPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'
import { OpenPicker } from '../fixtureFocus'

/** The class of the card (M-6): the code, the name and the work types it repeats. */
const CLASS_ROW = {
  id: 'k-1',
  code: 'VAN',
  name: 'Delivery vans',
  active: true,
  plan_status: 'active',
  plan_resumed_on: null,
  work_types: [
    { key: 'oil', name: 'Oil and filter change', period_value: 30, period_unit: 'day', checklist: '' },
    {
      key: 'inspection',
      name: 'Annual technical inspection with a long name for the wrapping check',
      period_value: 12,
      period_unit: 'month',
      checklist: '',
    },
  ],
  created_at: '2026-11-21T09:00:00Z',
}

/** The two reads of the class section: the classes to pick and the class of the card. Every screen of the
 *  plan page answers them: the section reads them in the linked case and in the empty one. */
const classReads: FixtureRoute[] = [
  {
    match: (path, method) => path === '/api/v1/modules/maintenance/classes' && method === 'GET',
    reply: (state) => ({ status: 200, body: { rows: state === 'empty' ? [] : [CLASS_ROW], next_cursor: null } }),
  },
  {
    match: (path, method) => path === '/api/v1/modules/maintenance/classes/k-1' && method === 'GET',
    reply: () => ({ status: 200, body: CLASS_ROW }),
  },
]

const PLAN = {
  card_id: 'c-1',
  class: { id: 'k-1', code: 'VAN', name: 'Delivery vans' },
  combine_mode: 'absorb',
  works: [
    { key: 'oil', name: 'Oil and filter change', period_value: 30, period_unit: 'day' },
    {
      key: 'inspection',
      name: 'Annual technical inspection with a long name for the wrapping check',
      period_value: 12,
      period_unit: 'month',
    },
  ],
  due: [
    { date: '2026-12-15', work_key: 'oil', includes: [] },
    { date: '2027-03-15', work_key: 'inspection', includes: ['oil'] },
    { date: '2027-06-15', work_key: 'oil', includes: [] },
  ],
}

/** The STORED link of a card (M-6): the class it is linked to and the exceptions of the card. The section of
 *  the plan page reads it; the plan of the card carries the works AFTER the exceptions are applied. */
const LINKED_CLASS = {
  card_id: 'c-1',
  class_id: 'k-1',
  exceptions: {},
  linked_on: '2026-12-01',
  work_anchors: {},
}

/** The card is not linked: the route answers the empty link. */
const NO_CLASS = {
  card_id: 'c-1',
  class_id: null,
  exceptions: {},
  linked_on: null,
  work_anchors: {},
}

/** The stored exceptions of the card: the oil change does not apply to this item, the inspection has its own
 *  period of 18 months. */
const LINKED_CLASS_WITH_EXCEPTIONS = {
  ...LINKED_CLASS,
  exceptions: { oil: { excluded: true }, inspection: { period_value: 18, period_unit: 'month' } },
}

/** The read of the stored link of the card (`GET /cards/:id/class`). */
const classLinkRoute = (body: unknown): FixtureRoute => ({
  match: (path, method) => /\/modules\/maintenance\/cards\/[^/]+\/class$/.test(path) && method === 'GET',
  reply: () => ({ status: 200, body }),
})

/** The read of the stored link fails: the section shows its error with a retry and no save. */
const classLinkErrorRoute: FixtureRoute = {
  match: (path, method) => /\/modules\/maintenance\/cards\/[^/]+\/class$/.test(path) && method === 'GET',
  reply: () => ({ status: 500, body: { title: 'Fixture error', status: 500 } }),
}

/** The read of the stored link never answers: the section shows its loading state and no save. */
const classLinkPendingRoute: FixtureRoute = {
  match: (path, method) => /\/modules\/maintenance\/cards\/[^/]+\/class$/.test(path) && method === 'GET',
  pending: true,
  reply: () => ({ status: 200, body: LINKED_CLASS }),
}

const routes: FixtureRoute[] = [
  {
    match: (path, method) => /\/modules\/maintenance\/cards\/[^/]+\/plan$/.test(path) && method === 'GET',
    reply: (state) => ({ status: 200, body: state === 'empty' ? { ...PLAN, works: [], due: [] } : PLAN }),
  },
  classLinkRoute(LINKED_CLASS),
  ...classReads,
  {
    match: (path, method) => path.startsWith('/api/v1/modules/maintenance/') && method !== 'GET',
    reply: () => ({ status: 200, body: {} }),
  },
]

/** The plan of the card: the due dates of the card (the plan route). */
const planRoute: FixtureRoute = {
  match: (path, method) => /\/modules\/maintenance\/cards\/[^/]+\/plan$/.test(path) && method === 'GET',
  reply: (state) => ({ status: 200, body: state === 'empty' ? { ...PLAN, works: [], due: [] } : PLAN }),
}

/** The plan of a card with exceptions: the oil change is excluded, the inspection has its own period. */
const PLAN_WITH_EXCEPTIONS = {
  ...PLAN,
  works: [
    {
      key: 'inspection',
      name: 'Annual technical inspection with a long name for the wrapping check',
      period_value: 18,
      period_unit: 'month',
    },
  ],
  due: [{ date: '2027-03-15', work_key: 'inspection', includes: [] }],
}

/** The answer of the link of a card to a class. */
const linkRoute: FixtureRoute = {
  match: (path, method) => path.startsWith('/api/v1/modules/maintenance/') && method !== 'GET',
  reply: () => ({
    status: 200,
    body: { card_id: 'c-1', class_id: 'k-1', exceptions: {}, linked_on: '2026-12-01', work_anchors: {} },
  }),
}

/** The plan of the card without a class: the section offers the classes to pick. */
const unlinkedPlanRoute: FixtureRoute = {
  match: (path, method) => /\/modules\/maintenance\/cards\/[^/]+\/plan$/.test(path) && method === 'GET',
  reply: () => ({ status: 200, body: { ...PLAN, class: null, works: [], due: [] } }),
}

/** The plan of the card with the exceptions of its work types. */
const exceptionsPlanRoute: FixtureRoute = {
  match: (path, method) => /\/modules\/maintenance\/cards\/[^/]+\/plan$/.test(path) && method === 'GET',
  reply: () => ({ status: 200, body: PLAN_WITH_EXCEPTIONS }),
}

const AUTH = { session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession, isAuthenticated: true } as unknown as AuthContextValue
const access = (permissions: string[]) => ({ status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions } })
const PLANNER = access(['MaintenanceRead', 'MaintenancePlanManage', 'MaintenanceOrderManage'])
const READER = access(['MaintenanceRead'])
const withAuth = (page: ReactElement, state = PLANNER): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={state}>
      <>
        {page}
      </>
    </AccessStateProvider>
  </AuthContext.Provider>
)

/** Harness only: clicks the element with this test id once it exists (a shot cannot click). */
function ClickTestId({ id, children }: { id: string; children: ReactElement }): ReactElement {
  useEffect(() => {
    const t = window.setInterval(() => {
      const el = document.querySelector<HTMLElement>(`[data-testid="${id}"]`)
      if (el) {
        el.click()
        window.clearInterval(t)
      }
    }, 150)
    return () => window.clearInterval(t)
  }, [id])
  return children
}

const emptyRoutes: FixtureRoute[] = [
  {
    match: (path, method) => /\/plan$/.test(path) && method === 'GET',
    reply: () => ({ status: 200, body: { ...PLAN, class: null, works: [], due: [] } }),
  },
  classLinkRoute(NO_CLASS),
  ...classReads,
  {
    match: (path, method) => path.startsWith('/api/v1/modules/maintenance/') && method !== 'GET',
    reply: () => ({ status: 200, body: {} }),
  },
]

const base = { initialPath: '/plan/c-1', routePattern: '/plan/:cardId', routes }

export const maintenancePlanScreens: HarnessScreen[] = [
  {
    // REQ-970: the class of the card, the list of the picker open (a shot cannot click).
    name: 'maintenance-plan-class',
    ...base,
    routes: [unlinkedPlanRoute, classLinkRoute(NO_CLASS), ...classReads, linkRoute],
    render: () => withAuth(<OpenPicker picker="card-class-select"><MaintenancePlanPage /></OpenPicker>),
  },
  { name: 'maintenance-plan', ...base, render: () => withAuth(<MaintenancePlanPage />) },
  {
    name: 'maintenance-plan-readonly',
    ...base,
    routes: [exceptionsPlanRoute, classLinkRoute(LINKED_CLASS_WITH_EXCEPTIONS), ...classReads],
    render: () => withAuth(<MaintenancePlanPage />, READER),
  },
  { name: 'maintenance-plan-empty', ...base, routes: emptyRoutes, render: () => withAuth(<MaintenancePlanPage />) },
  {
    name: 'maintenance-plan-move',
    ...base,
    render: () => withAuth(<ClickTestId id="plan-move"><MaintenancePlanPage /></ClickTestId>),
  },
  // BP-MAINTENANCE-24: the class of the card.
  {
    name: 'maintenance-plan-class-link',
    ...base,
    routes: [unlinkedPlanRoute, classLinkRoute(NO_CLASS), ...classReads, linkRoute],
    render: () => withAuth(<MaintenancePlanPage />),
  },
  {
    name: 'maintenance-plan-class-exceptions',
    ...base,
    routes: [exceptionsPlanRoute, classLinkRoute(LINKED_CLASS_WITH_EXCEPTIONS), ...classReads, linkRoute],
    render: () => withAuth(<MaintenancePlanPage />),
  },
  {
    // The read of the stored link fails: the section shows its error with a retry, no save and no works.
    name: 'maintenance-plan-class-error',
    ...base,
    routes: [planRoute, classLinkErrorRoute, ...classReads],
    render: () => withAuth(<MaintenancePlanPage />),
  },
  {
    // The read of the stored link has not answered yet: the section shows its loading state, no save.
    name: 'maintenance-plan-class-loading',
    ...base,
    routes: [planRoute, classLinkPendingRoute, ...classReads],
    render: () => withAuth(<MaintenancePlanPage />),
  },
]
