/** Harness fixtures of T-5203: the platform operator's Edit tenant, Health, Platform dashboard, Event retention,
 *  Platform migrations and Metrics screens. Dev only, invented data. Same shape as platformOperatorScreens.tsx. */
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import EditTenantPage from '@/pages/admin/tenants/EditTenantPage'
import HealthDashboardPage from '@/pages/admin/HealthDashboardPage'
import PlatformDashboardPage from '@/pages/dashboard/PlatformDashboardPage'
import EventRetentionPage from '@/pages/admin/event-retention/EventRetentionPage'
import PlatformMigrationConsolePage from '@/pages/admin/platform-migrations/PlatformMigrationConsolePage'
import MetricsPage from '@/pages/admin/MetricsPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const AUTH = {
  session: { token: 'harness', display_name: 'Operator' } as unknown as UserSession,
} as unknown as AuthContextValue

const wrap = (el: React.ReactElement) => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={accessState('platformAdmin')}>{el}</AccessStateProvider>
  </AuthContext.Provider>
)

const json = (match: FixtureRoute['match'], body: unknown): FixtureRoute => ({ match, reply: () => ({ status: 200, body }) })

const TENANT = {
  slug: 'steppe-foods', display_name: 'Steppe Foods', idp_realm_id: 'steppe-foods', tenant_type: 'production', status: 'active',
  hostname: 'steppe.example.test', redirect_uris: ['https://steppe.example.test/callback'],
}
const RETENTION = {
  retirement: { id: 'ret-1', status: 'completed', year: 2026, month: 3, started_at: '2026-12-01T10:00:00Z', completed_at: '2026-12-01T10:05:00Z' },
  outcomes: [{ tenant_id: 'steppe-foods', status: 'failed', retired_partition: null, protected_rows_relocated: null, reason: 'partition busy' }],
}
const ROLLOUT = {
  rollout: { id: 'roll-1', entity_type: 'invoice', attribute: 'tax_id', status: 'running', started_at: '2026-12-01T09:00:00Z', completed_at: null },
  outcomes: [{ tenant_id: 'steppe-foods', status: 'failed', completed_at: '2026-12-01T10:00:00Z', reason: 'timeout', already_current: false }],
}

export const platformOperatorScreens2: HarnessScreen[] = [
  {
    name: 'platform-edit-tenant',
    initialPath: '/admin/tenants/steppe-foods/edit',
    routePattern: '/admin/tenants/:slug/edit',
    routes: [json((p, m) => m === 'GET' && p === '/api/v1/tenants/steppe-foods', TENANT)],
    render: () => wrap(<EditTenantPage />),
  },
  {
    name: 'platform-health',
    routes: [
      json((p) => p === '/health', { status: 'ok' }),
      json((p) => p === '/ready', { ready: true, parts: [{ part: 'database', ok: true }, { part: 'migrations', ok: true }] }),
      json((p) => p === '/api/v1/platform-status/backup', { configured: false, jobs: [] }),
    ],
    render: () => wrap(<HealthDashboardPage />),
  },
  {
    name: 'platform-dashboard',
    routes: [json((p) => p === '/api/v1/tenants', { items: [], next_cursor: null, count: 12 })],
    render: () => wrap(<PlatformDashboardPage />),
  },
  {
    name: 'platform-event-retention',
    initialPath: '/admin/event-retention?retirement=ret-1',
    routePattern: '/admin/event-retention',
    routes: [
      json((p) => p === '/api/v1/event-retention/summary', { oldest_eligible_month: { year: 2026, month: 4 }, protected_record_count: 17, tenant_schema_count: 4, computed_at: '2026-12-01T10:00:00Z' }),
      json((p) => p === '/api/v1/event-retention/retirements/ret-1', RETENTION),
    ],
    render: () => wrap(<EventRetentionPage />),
  },
  {
    name: 'platform-migrations',
    initialPath: '/admin/platform-migrations?rollout=roll-1',
    routePattern: '/admin/platform-migrations',
    routes: [
      json((p) => p === '/api/v1/platform-migrations/rollouts/roll-1', ROLLOUT),
      json((p) => p === '/api/v1/tenants', { items: [{ id: 'steppe-foods', slug: 'steppe-foods', display_name: 'Steppe Foods' }], next_cursor: null, count: 1 }),
    ],
    render: () => wrap(<PlatformMigrationConsolePage />),
  },
  {
    name: 'platform-metrics',
    routes: [{ match: (p) => p === '/metrics', reply: () => ({ status: 200, body: '# HELP up Up.\n# TYPE up gauge\nup{job="api"} 1\n' }) }],
    render: () => wrap(<MetricsPage />),
  },
]
