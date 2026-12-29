/** Harness screens of the home page (T-5430): a storekeeper, a process manager and a new company, inside the real
 *  shell. The `error`, `loading` and `empty` states are the harness's generic ones. Invented data only. */
import { lazy, Suspense } from 'react'
import { Route, Routes } from 'react-router-dom'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import TenantDashboardPage from '@/pages/dashboard/TenantDashboardPage'
import type { FixtureRoute, HarnessScreen } from '../types'

// Lazy: AppShell's import chain reads `window` at load, and the build test imports this registry under node.
const AppShell = lazy(() => import('@/components/layout/AppShell').then((m) => ({ default: m.AppShell })))

const auth = {
  session: { tenant_id: 'harness-tenant', token: 't', display_name: 'Dauren Omarov', loginSource: null, tenant_slug: 'demo', tenant_display_name: 'Demo warehouse', tenant_type: 'production' },
  isAuthenticated: true,
  isLoading: false,
  loginSource: null,
  login: async () => undefined,
  logout: () => undefined,
  setSession: () => undefined,
  switchTenant: async () => 'ok',
  switchingToTenantSlug: null,
} as unknown as AuthContextValue

const task = (n: number, node_name: string, node_id: string, extra: Record<string, unknown> = {}) => ({
  id: `task-${n}`, instance_id: `inst-${n}`, token_id: `tok-${n}`, node_id, node_name, status: 'PENDING',
  created_at: '2026-12-28T09:00:00Z', process_code: 'Purchase request approval', ...extra,
})

const TASKS = [
  task(1, 'Post the receipt', 'post', { escalation_time: '2026-03-05T06:00:00Z' }),
  task(2, 'Approve the issue', 'approve', { escalation_time: '2099-04-12T06:00:00Z' }),
  task(3, 'Check the supplier papers', 'check'),
  task(4, 'Reverse the transfer', 'reverse'),
  task(5, 'Post the write-off', 'post', { status: 'COMPLETED' }),
  task(6, 'Approve the receipt', 'approve'),
]

const ok = (body: unknown) => ({ status: 200, body })
const items = (list: unknown[]) => ok({ items: list, next_cursor: null, count: list.length })

function routes(modules: string[], tasks: unknown[], records: boolean): FixtureRoute[] {
  return [
    { match: (p) => p === '/health', reply: () => ok({ status: 'ok' }) },
    { match: (p) => p === '/api/v1/me/menu', reply: () => ok({ modules: [], groups: [], items: [] }) },
    { match: (p) => p === '/api/v1/me/preferences', reply: () => ok({ preferences: {}, effective: {}, tenant_defaults: {} }) },
    { match: (p) => p === '/api/v1/definitions/startable', reply: () => ok({ items: [] }) },
    { match: (p) => p === '/api/v1/me/notifications', reply: () => ok({ items: [], unread_count: 0 }) },
    { match: (p) => p === '/api/v1/me/modules', reply: () => ok({ installed_modules: modules.map((module_id) => ({ module_id, version: '1' })) }) },
    { match: (p) => p === '/api/v1/tasks/inbox', reply: (state) => items(state === 'empty' ? [] : tasks) },
    {
      match: (p) => p.startsWith('/api/v1/instances/'),
      reply: (_s, url) => {
        const id = String(url).split('/').pop() ?? ''
        const n = id.replace(/\D/g, '')
        return ok({ id, variables: Number(n) === 3 ? {} : { document_type: 'stock_receipt', document_id: `doc-${n}` } })
      },
    },
    {
      match: (p) => p.startsWith('/api/v1/modules/stock/documents/'),
      reply: (_s, url) => ok({ number: `PR-2612-000${String(url).replace(/\D/g, '').slice(-1)}` }),
    },
    { match: (p, method) => p === '/api/v1/entities/query' && method === 'POST', reply: () => items(records ? [{ record_id: 'r1' }] : []) },
    { match: (p) => p === '/api/v1/definitions', reply: () => items([{ id: 'd1', name: 'assets_writeoff' }, { id: 'd2', name: 'assets_handover' }]) },
  ]
}

function screen(name: string, permissions: string[], fixtureRoutes: FixtureRoute[]): HarnessScreen {
  return {
    name,
    routes: fixtureRoutes,
    render: () => (
      <AuthContext.Provider value={auth}>
        <AccessStateProvider state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions } }}>
          <Routes>
            <Route element={<Suspense fallback={null}><AppShell /></Suspense>}>
              <Route path="*" element={<TenantDashboardPage />} />
            </Route>
          </Routes>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  }
}

export const homePageScreens: HarnessScreen[] = [
  screen('home-storekeeper', ['TasksRead', 'StockRead'], routes(['stock'], TASKS, true)),
  screen('home-manager', ['TasksRead', 'InstancesRead', 'DefinitionsRead'], routes([], TASKS, true)),
  screen('home-newco', ['TasksRead', 'OrgStructureWrite', 'OrgEmployeesWrite', 'LocationsWrite', 'EntitiesRecordsImport', 'CatalogLotsWrite', 'StockRead', 'StockPost'], routes(['org', 'locations', 'catalog_items', 'stock'], [], false)),
]
