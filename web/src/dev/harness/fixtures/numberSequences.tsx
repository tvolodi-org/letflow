/** Harness fixtures for the Number sequences admin screen (T-3813).
 *  One screen name per state, because the screenshot tool names files without the state. The open dialog is the
 *  HARNESS-ONLY prop `initialOpen` of the page (the tool cannot click). */
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import NumberSequencesPage, { type NumberSequencesPageProps } from '@/pages/admin/number-sequences/NumberSequencesPage'
import type { NumberSequenceDefinition } from '@/api/numberSequences'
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
  info: { roles: [], platform_tenant: false, permissions: ['NumberSequencesManage', 'MyAccessRead'] },
}

const ORD: NumberSequenceDefinition = {
  id: 'd1',
  key: 'sales_order',
  entity_type: 'order',
  prefix: 'ORD',
  padding: 6,
  period: 'year',
  inserted_at: '2026-11-10T09:30:00Z',
}
const INV: NumberSequenceDefinition = { ...ORD, id: 'd2', key: 'purchase_invoice', entity_type: 'invoice', prefix: 'INV', padding: 5, period: 'none' }

interface Spec {
  items?: NumberSequenceDefinition[]
  get?: { status: number; body?: unknown } | 'pending'
  post?: { status: number; body: unknown }
  props?: NumberSequencesPageProps
}

function routesOf(spec: Spec): FixtureRoute[] {
  return [
    {
      match: (path, method) => path === '/api/v1/number-sequences' && method === 'GET',
      pending: spec.get === 'pending',
      reply: () =>
        spec.get && spec.get !== 'pending'
          ? { status: spec.get.status, body: spec.get.body ?? { status: spec.get.status, message: 'error' } }
          : { status: 200, body: { items: spec.items ?? [ORD, INV] } },
    },
    {
      match: (path, method) => path === '/api/v1/number-sequences' && method === 'POST',
      reply: () => spec.post ?? { status: 201, body: INV },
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
              <NumberSequencesPage locale={lang} {...spec.props} />
            </main>
          </div>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  }
}

export const numberSequencesScreens: HarnessScreen[] = [
  mkScreen('number-sequences-list'),
  mkScreen('number-sequences-dialog', { props: { initialOpen: true } }),
  mkScreen('number-sequences-loading', { get: 'pending' }),
  mkScreen('number-sequences-load-error', { get: { status: 500 } }),
  mkScreen('number-sequences-empty', { items: [] }),
]
