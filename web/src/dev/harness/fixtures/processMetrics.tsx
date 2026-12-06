/** Harness fixture for the Process metrics admin screen (P-02). default / empty / loading / error. */
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import ProcessMetricsPage from '@/pages/admin/ProcessMetricsPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const AUTH = {
  session: { token: 'harness.' + btoa(JSON.stringify({ sub: 'harness-id' })) + '.sig', tenant_id: 'harness-tenant',
    display_name: 'Harness Admin', loginSource: 'oidc', tenant_slug: 'harness', tenant_display_name: 'Harness Co', tenant_type: 'production' } as UserSession,
  isAuthenticated: true, isLoading: false, login: () => undefined, logout: () => undefined, setSession: () => undefined,
} as unknown as AuthContextValue

const ACCESS: AccessState = { status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['AuditRead', 'MyAccessRead'] } }

const row = (process: string, d: string, count: number, median_seconds: number, p90_seconds: number) =>
  ({ process, bucket_start: `2026-12-${d}T00:00:00Z`, count, median_seconds, p90_seconds })

const routes: FixtureRoute[] = [
  {
    match: (path, method) => path === '/api/v1/process-metrics/cycle-time' && method === 'GET',
    reply: (state) =>
      state === 'error'
        ? { status: 500, body: { title: 'Fixture error', status: 500 } }
        : { status: 200, body: { days: 30, bucket: 'day', items: state === 'empty' ? [] : [
            row('purchase_order', '03', 12, 5400, 90000), row('purchase_order', '04', 9, 4800, 70000),
            row('stock_receipt', '03', 31, 600, 1500), row('leave_request', '04', 3, 172800, 259200),
          ] } },
  },
]

export const processMetricsScreens: HarnessScreen[] = [
  {
    name: 'process-metrics',
    routes,
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={ACCESS}>
          <ProcessMetricsPage />
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  },
]
