/** Harness fixtures for the Scheduled jobs admin screen (T-3786, BP-DESIGNER-20). One screen name per state,
 *  because the screenshot tool names files without the state. The pre-selection is a HARNESS-ONLY prop. */
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import ScheduledJobsPage, { NEW_JOB_ID } from '@/pages/scheduledJobs/ScheduledJobsPage'
import type { ScheduledJob } from '@/api/scheduledJobs'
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
  info: { roles: [], platform_tenant: false, permissions: ['ScheduledJobsManage', 'MyAccessRead'] },
}

const MONTHLY: ScheduledJob = {
  id: 'job-monthly',
  key: 'monthly_maintenance',
  title: 'Monthly maintenance generation',
  definition_name: 'maintenance_generate',
  variables: { site: 'A' },
  scope_node_id: null,
  interval_minutes: 10080,
  anchor_at: '2026-12-01T06:00:00Z',
  enabled: true,
  next_run_at: '2027-01-01T06:00:00Z',
  last_run_at: '2026-12-01T06:00:05Z',
  last_outcome: 'started',
  consecutive_failures: 0,
}
const NIGHTLY: ScheduledJob = {
  ...MONTHLY,
  id: 'job-nightly',
  key: 'nightly_count_reminder',
  title: 'Nightly count reminder',
  definition_name: 'count_reminder',
  variables: {},
  interval_minutes: 1440,
  enabled: false,
  next_run_at: null,
  last_run_at: null,
  last_outcome: null,
}
const ITEMS = [MONTHLY, NIGHTLY]

interface Spec {
  items?: ScheduledJob[]
  get?: { status: number } | 'pending'
  selected?: string
}

function routesOf(spec: Spec): FixtureRoute[] {
  return [
    {
      match: (path, method) => path === '/api/v1/scheduled-jobs' && method === 'GET',
      pending: spec.get === 'pending',
      reply: () =>
        spec.get && spec.get !== 'pending'
          ? { status: spec.get.status, body: { status: spec.get.status, message: 'error' } }
          : { status: 200, body: { items: spec.items ?? ITEMS } },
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
              <ScheduledJobsPage initialSelected={spec.selected} />
            </main>
          </div>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  }
}

export const scheduledJobsScreens: HarnessScreen[] = [
  mkScreen('scheduled-jobs-list'),
  mkScreen('scheduled-jobs-edit', { selected: MONTHLY.id }),
  mkScreen('scheduled-jobs-edit-off', { selected: NIGHTLY.id }),
  mkScreen('scheduled-jobs-create', { selected: NEW_JOB_ID }),
  mkScreen('scheduled-jobs-empty', { items: [] }),
  mkScreen('scheduled-jobs-loading', { get: 'pending' }),
  mkScreen('scheduled-jobs-error', { get: { status: 500 } }),
  mkScreen('scheduled-jobs-flag-off', { get: { status: 404 } }),
  mkScreen('scheduled-jobs-denied', { get: { status: 403 } }),
]
