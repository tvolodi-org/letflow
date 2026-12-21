/** Harness fixture of the home-page panel "My open HR processes" (gap analysis P-15, BP-HR-73): two open
 *  hirings of an invented caller, the empty list, the load error and the loading skeleton follow the
 *  harness state. Own file (one registry line). */
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import HrOpenProcessesPanel from '@/modules/hr/hrOpenProcessesPanel'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const STEPS = ['application', 'contract', 'hiring_order', 'deductions', 'personal_sheet']
const hiring = (id: string, open: number) => ({
  id,
  state: 'open',
  steps: STEPS.map((step, i) => ({ step, state: i < open ? 'done' : i === open ? 'open' : 'pending', reason: null })),
  next_step: STEPS[open],
  employee_id: null,
  started_by: 'u-1',
  started_at: '2026-12-15T08:00:00Z',
})

const AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS = { status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] } }

const mineRoute: FixtureRoute = {
  match: (path, method) => path === '/api/v1/modules/hr/hirings' && method === 'GET',
  reply: (state) =>
    state === 'error'
      ? { status: 500, body: { title: 'Fixture refusal', status: 500, detail: 'failed' } }
      : { status: 200, body: { items: state === 'empty' ? [] : [hiring('h-1', 0), hiring('h-2', 1)], truncated: false } },
}

export const hrOpenProcessesScreens: HarnessScreen[] = [
  {
    name: 'hr-open-processes',
    routes: [mineRoute],
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={ACCESS}>
          <div className="lf-main">
            <main className="lf-content">
              <HrOpenProcessesPanel />
            </main>
          </div>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  },
]
