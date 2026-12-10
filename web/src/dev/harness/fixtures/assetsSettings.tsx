/** Harness fixtures of T-4249 (BP-ASSETS-19): the assets module settings screen. One screen name per state. */
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import AssetsSettingsPage from '@/modules/assets/settings/AssetsSettingsPage'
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
  info: { roles: [], platform_tenant: false, permissions: ['ModulesManage', 'CurrenciesManage', 'UsersGroupsRolesManage', 'MyAccessRead'] },
}

const STORED = {
  currency: 'KZT',
  expiry_reminder_lead_days: 30,
  count_enabled: true,
  count_signer_role: 'accountant',
  count_freeze_limit_minutes: 120,
  storekeeper_grants: ['AssetsRead', 'AssetsPost'],
}

interface Spec {
  settings?: Record<string, unknown>
  get?: { status: number } | 'pending'
}

function routesOf(spec: Spec): FixtureRoute[] {
  return [
    {
      match: (path, method) => path === '/api/v1/tenant/modules/assets/settings' && method === 'GET',
      pending: spec.get === 'pending',
      reply: () =>
        spec.get && spec.get !== 'pending'
          ? { status: spec.get.status, body: { status: spec.get.status, message: 'error' } }
          : { status: 200, body: { module_id: 'assets', settings: spec.settings ?? STORED } },
    },
    {
      match: (path) => path === '/api/v1/currencies',
      reply: () => ({
        status: 200,
        body: { tenant_currency: 'KZT', currencies: [{ code: 'KZT', names: { en: 'Tenge', ru: 'Тенге', kk: 'Теңге' } }] },
      }),
    },
  ]
}

function mkScreen(name: string, spec: Spec = {}): HarnessScreen {
  return {
    name,
    routes: routesOf(spec),
    render: (): ReactElement => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={ACCESS}>
          <div className="lf-main">
            <main className="lf-content">
              <AssetsSettingsPage />
            </main>
          </div>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  }
}

export const assetsSettingsScreens: HarnessScreen[] = [
  mkScreen('assets-settings'),
  mkScreen('assets-settings-empty', { settings: {} }),
  mkScreen('assets-settings-loading', { get: 'pending' }),
  mkScreen('assets-settings-error', { get: { status: 500 } }),
  mkScreen('assets-settings-notinstalled', { get: { status: 404 } }),
]
