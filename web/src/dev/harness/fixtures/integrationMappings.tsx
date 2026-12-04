/** Harness fixtures for the Integration mappings admin screen (BP-DESIGNER-19). One screen name per state. */
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import IntegrationMappingsPage, { type IntegrationMappingsPageProps } from '@/pages/mappings/IntegrationMappingsPage'
import type { IntegrationMapping } from '@/api/integrationMappings'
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
  info: { roles: [], platform_tenant: false, permissions: ['IntegrationMappingsManage', 'MyAccessRead'] },
}

const ITEMS: IntegrationMapping[] = [
  {
    id: 'm-1',
    name: 'ERP orders',
    direction: 'inbound',
    rules: [
      { to: 'order.number', from: 'OrderNo', required: true },
      { to: 'order.customer', from: 'Client.Name' },
      { to: 'order.source', const: 'erp' },
    ],
    updated_at: '2026-12-01T10:00:00Z',
  },
  { id: 'm-2', name: 'Shipping notices', direction: 'outbound', rules: [{ to: 'shipment.ref', from: 'ref' }], updated_at: '2026-11-20T08:00:00Z' },
]

interface Spec {
  items?: IntegrationMapping[]
  get?: { status: number; body?: unknown } | 'pending'
  props?: Omit<IntegrationMappingsPageProps, 'locale'>
}

function mkScreen(name: string, spec: Spec = {}): HarnessScreen {
  const routes: FixtureRoute[] = [
    {
      match: (path, method) => path === '/api/v1/integration-mappings' && method === 'GET',
      pending: spec.get === 'pending',
      reply: () =>
        spec.get && spec.get !== 'pending'
          ? { status: spec.get.status, body: spec.get.body ?? { status: spec.get.status, message: 'error' } }
          : { status: 200, body: { items: spec.items ?? ITEMS } },
    },
  ]
  return {
    name,
    routes,
    render: ({ lang }): ReactElement => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={ACCESS}>
          <div className="lf-main">
            <main className="lf-content lf-content--fluid">
              <IntegrationMappingsPage locale={lang} {...spec.props} />
            </main>
          </div>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  }
}

export const integrationMappingsScreens: HarnessScreen[] = [
  mkScreen('mappings-list'),
  mkScreen('mappings-edit', { props: { initialSelectedId: 'm-1' } }),
  mkScreen('mappings-new', { props: { initialNew: true } }),
  mkScreen('mappings-write-error', { props: { initialSelectedId: 'm-1', initialErrorKey: 'mappings.error.invalid' } }),
  mkScreen('mappings-delete-confirm', { props: { initialSelectedId: 'm-1', initialConfirmDelete: true } }),
  mkScreen('mappings-empty', { items: [] }),
  mkScreen('mappings-loading', { get: 'pending' }),
  mkScreen('mappings-error', { get: { status: 500 } }),
  mkScreen('mappings-denied', { get: { status: 403, body: { status: 403, detail: 'insufficient permissions' } } }),
]
