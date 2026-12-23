/** Harness fixtures for the Approval routes admin screen (BP-PLATFORM-39 part C).
 *  One screen name per state, because the screenshot tool names files without the state. */
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import ApprovalRoutesPage, { type ApprovalRoutesPageProps } from '@/pages/admin/approval-routes/ApprovalRoutesPage'
import type { ApprovalRoute } from '@/api/approvalRoutes'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const AUTH: AuthContextValue = {
  session: {
    token: 'harness.' + btoa(JSON.stringify({ sub: 'harness-id' })) + '.sig',
    tenant_id: 'harness-tenant',
    display_name: 'Harness Admin',
    loginSource: 'oidc',
    tenant_slug: 'harness',
    tenant_display_name: 'Harness Co',
    tenant_type: 'production',
  } as UserSession,
  isAuthenticated: true,
  isLoading: false,
  login: () => undefined,
  logout: () => undefined,
  setSession: () => undefined,
} as unknown as AuthContextValue

const ACCESS: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['ApprovalRoutesManage', 'MyAccessRead'] },
}

const BASE = { installed: true, changed_by: null, changed_by_name: null, changed_at: null, reason: null }
const stage = (who: { role: string } | { user_id: string }, how_many: number, one_action: boolean) => ({
  who,
  how_many,
  one_action,
  distinct_from_earlier: false,
})
const STOCK: ApprovalRoute = {
  ...BASE,
  module_id: 'stock',
  stages: [stage({ role: 'storekeeper' }, 2, false)],
  changed_by_name: 'Aigerim Sadykova',
  changed_at: '2026-12-01T09:30:00Z',
  reason: 'Two people confirm every stock document',
}
const ASSETS: ApprovalRoute = { ...BASE, module_id: 'assets', stages: [stage({ user_id: 'u-1' }, 1, true)], changed_by_name: 'Aigerim Sadykova', changed_at: '2026-12-02T10:00:00Z', reason: 'The director approves' }
const CATALOG: ApprovalRoute = { ...BASE, module_id: 'catalog_items', stages: [] }
const ORPHAN: ApprovalRoute = { ...BASE, module_id: 'procurement', installed: false, stages: [stage({ role: 'buyer' }, 1, false)] }
const MULTI: ApprovalRoute = {
  ...BASE,
  module_id: 'locations',
  stages: [stage({ role: 'storekeeper' }, 1, false), stage({ role: 'manager' }, 2, false), stage({ user_id: 'u-1' }, 1, false)],
}
const ITEMS = [STOCK, ASSETS, CATALOG, ORPHAN]

interface Spec {
  items?: ApprovalRoute[]
  get?: { status: number; body?: unknown } | 'pending'
  put?: { status: number; body: unknown }
  props?: ApprovalRoutesPageProps
}

function routesOf(spec: Spec): FixtureRoute[] {
  return [
    {
      match: (path, method) => path === '/api/v1/approval-routes' && method === 'GET',
      pending: spec.get === 'pending',
      reply: () =>
        spec.get && spec.get !== 'pending'
          ? { status: spec.get.status, body: spec.get.body ?? { status: spec.get.status, message: 'error' } }
          : { status: 200, body: { items: spec.items ?? ITEMS } },
    },
    {
      match: (path, method) => path.startsWith('/api/v1/approval-routes/') && method === 'PUT',
      reply: () => spec.put ?? { status: 200, body: STOCK },
    },
    {
      match: (path, method) => path === '/api/v1/identity/roles' && method === 'GET',
      reply: () => ({
        status: 200,
        body: { items: ['buyer', 'manager', 'storekeeper'].map((name) => ({ id: name, name, is_system: false, permissions: [] })) },
      }),
    },
    {
      match: (path, method) => path === '/api/v1/identity/users/u-1' && method === 'GET',
      reply: () => ({ status: 200, body: { id: 'u-1', username: 'director', display_name: 'Aigerim Sadykova', email: 'a@example.test', status: 'active' } }),
    },
  ]
}

function mkScreen(name: string, spec: Spec = {}): HarnessScreen {
  return {
    name,
    routes: routesOf(spec),
    render: ({ lang }): ReactElement => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={ACCESS}>
          <div className="lf-main">
            <main className="lf-content">
              <ApprovalRoutesPage locale={lang} {...spec.props} />
            </main>
          </div>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  }
}

const DRAFT = {
  enabled: true,
  stages: [{ kind: 'role' as const, role: 'storekeeper', howMany: '3', oneAction: true }],
  reason: 'Three people confirm',
}

export const approvalRoutesScreens: HarnessScreen[] = [
  mkScreen('approval-routes-list', { props: { initialSelectedKey: 'stock' } }),
  mkScreen('approval-routes-none', { props: { initialSelectedKey: 'catalog_items' } }),
  mkScreen('approval-routes-person', { props: { initialSelectedKey: 'assets' } }),
  mkScreen('approval-routes-edit', { props: { initialSelectedKey: 'stock', initialDraft: DRAFT } }),
  mkScreen('approval-routes-not-enough', {
    put: { status: 422, body: { status: 422, detail: 'not_enough_holders' } },
    props: { initialSelectedKey: 'stock', initialDraft: DRAFT, submitOnMount: true },
  }),
  mkScreen('approval-routes-unknown-role', {
    put: { status: 422, body: { status: 422, detail: 'unknown_role' } },
    props: { initialSelectedKey: 'stock', initialDraft: DRAFT, submitOnMount: true },
  }),
  mkScreen('approval-routes-forbidden', {
    put: { status: 403, body: { status: 403, detail: 'insufficient permissions' } },
    props: { initialSelectedKey: 'stock', initialDraft: DRAFT, submitOnMount: true },
  }),
  mkScreen('approval-routes-multi', { items: [MULTI, ...ITEMS], props: { initialSelectedKey: 'locations' } }),
  mkScreen('approval-routes-orphan', { props: { initialSelectedKey: 'procurement' } }),
  mkScreen('approval-routes-empty', { items: [] }),
  mkScreen('approval-routes-loading', { get: 'pending' }),
  mkScreen('approval-routes-error', { get: { status: 500 } }),
]
