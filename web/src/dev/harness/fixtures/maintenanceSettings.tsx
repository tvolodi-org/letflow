/** Harness fixtures of the maintenance settings screen (BP-MAINTENANCE-25, M-6): the combine-mode setting with the
 *  save, and the same screen for a reader without the plan permission (the mode read-only, no save).
 *  Invented data only. Own file (one registry line). */
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import MaintenanceSettingsPage from '@/modules/maintenance/MaintenanceSettingsPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const SETTINGS_PATH = '/api/v1/modules/maintenance/settings'

const routes: FixtureRoute[] = [
  {
    match: (path, method) => path === SETTINGS_PATH && method === 'GET',
    // The empty state: the module is not installed, so the read of the setting fails.
    reply: (state) =>
      state === 'empty'
        ? { status: 404, body: { status: 404, title: 'Not found', reason: 'not_found' } }
        : { status: 200, body: { combine_mode: 'absorb' } },
  },
  {
    match: (path, method) => path === SETTINGS_PATH && method === 'PUT',
    reply: (_state, _path, body) => ({
      status: 200,
      body: { combine_mode: (body as { combine_mode?: string } | undefined)?.combine_mode ?? 'absorb' },
    }),
  },
]

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const access = (permissions: string[]) => ({ status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions } })
const PLANNER = access(['MaintenanceRead', 'MaintenancePlanManage'])
const READER = access(['MaintenanceRead'])
const withAuth = (page: ReactElement, state = PLANNER): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={state}>
      <div className="lf-main">
        <main className="lf-content">{page}</main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

const base = { initialPath: '/settings', routePattern: '/settings', routes }

export const maintenanceSettingsScreens: HarnessScreen[] = [
  { name: 'maintenance-settings', ...base, render: () => withAuth(<MaintenanceSettingsPage />) },
  { name: 'maintenance-settings-readonly', ...base, render: () => withAuth(<MaintenanceSettingsPage />, READER) },
]
