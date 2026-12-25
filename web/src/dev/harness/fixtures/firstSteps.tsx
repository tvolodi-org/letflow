/** Harness fixture of the first-steps checklist of the home screen (REQ-958). State `default`: the company and the
 *  site exist, the rest does not (the unit is the next step); `empty`: nothing exists yet (the legal company is the
 *  next step); `error` and `loading` are the harness's generic states (fixtureFetch): in `error` the modules read fails too, so the list is not drawn at all; the screen `first-steps-checklist-unknown` shows every step unknown.
 *  The second screen is the storekeeper: no master atom, so the steps carry no link and the goal line does.
 *  Invented data only. */
import { AuthContext } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { FirstStepsChecklist } from '@/pages/dashboard/FirstStepsChecklist'
import type { AuthContextValue } from '@/auth/AuthContext'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant', tenant_slug: 'known-co', display_name: 'Harness' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue

const MODULES = ['org', 'locations', 'catalog_items', 'stock'].map((module_id) => ({ module_id, version: '1' }))
const EXISTING = ['org_legal_entity', 'org_site']

const modulesRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/me/modules' && method === 'GET',
  reply: () => ({ status: 200, body: { installed_modules: MODULES } }),
}

/** Every read of a record type fails, the installed modules are known: every step is unknown. */
const failingRoutes: FixtureRoute[] = [
  modulesRoute,
  {
    match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
    reply: () => ({ status: 500, body: { type: 'about:blank', title: 'Fixture error', status: 500 } }),
  },
]

const routes: FixtureRoute[] = [
  modulesRoute,
  {
    match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
    reply: (state, _p, body) => {
      const type = ((body ?? {}) as { entity_type?: string }).entity_type ?? ''
      const has = state !== 'empty' && EXISTING.includes(type)
      const items = has ? [{ record_id: `${type}-1`, entity_type: type, field_values: {} }] : []
      return { status: 200, body: { items, next_cursor: null } }
    },
  },
]

const access = (permissions: string[]) => ({
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions },
})
const FULL_ACCESS = access(['OrgStructureWrite', 'OrgEmployeesWrite', 'LocationsWrite', 'EntitiesRecordsImport', 'CatalogLotsWrite', 'StockRead', 'StockPost'])
const STOCK_ONLY = access(['StockRead', 'StockPost'])

const screen = (name: string, state: ReturnType<typeof access>, fixtureRoutes = routes): HarnessScreen => ({
  name,
  routes: fixtureRoutes,
  render: () => (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={state}>
        <div className="lf-main">
          <main className="lf-content">
            <FirstStepsChecklist />
          </main>
        </div>
      </AccessStateProvider>
    </AuthContext.Provider>
  ),
})

export const firstStepsScreens: HarnessScreen[] = [
  screen('first-steps-checklist', FULL_ACCESS),
  screen('first-steps-checklist-stock-only', STOCK_ONLY),
  screen('first-steps-checklist-unknown', FULL_ACCESS, failingRoutes),
]
