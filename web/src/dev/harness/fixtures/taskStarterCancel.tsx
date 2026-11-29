/** Harness fixtures of T-3303 (START-6, P6): the Cancel action on the first task of an instance the
 *  caller started. Invented data.
 *  tasks-starter-cancel — the task of the person who started the process, with the Cancel action;
 *  tasks-starter-cancel-dialog — the same screen with the confirmation open. */
import { useEffect, useRef, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import TaskInboxPage from '@/pages/tasks/TaskInboxPage'
import type { UserSession } from '@/types/api'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'

const ME = '11111111-2222-4333-8444-555555555555'
const T1 = 'cccccccc-0000-4000-8000-0000000000c1'
const I1 = 'aaaaaaaa-bbbb-4ccc-8ddd-0000000000c1'

const TASK = {
  id: T1, instance_id: I1, token_id: 't1', node_id: 'tenant_data', node_name: 'Tenant data', status: 'PENDING',
  assignee_type: 'STARTER', assignee_ref: 'HEAD_OF_UNIT', is_starter: true, definition_name: 'Register tenant',
  form_schema: {
    type: 'object',
    required: ['slug'],
    properties: {
      slug: { type: 'string', title: 'Company code' },
      display_name: { type: 'string', title: 'Company name' },
    },
  },
  created_at: new Date(Date.now() - 9 * 60_000).toISOString(),
}

const ROUTES: FixtureRoute[] = [
  { match: (p, m) => p === '/api/v1/tasks/inbox' && m === 'GET', reply: () => ({ status: 200, body: { items: [TASK], next_cursor: null, count: 1 } }) },
  { match: (p, m) => p.startsWith('/api/v1/tasks/') && m === 'GET', reply: () => ({ status: 200, body: TASK }) },
  { match: (p, m) => /^\/api\/v1\/instances\/[^/]+\/history$/.test(p) && m === 'GET', reply: () => ({ status: 200, body: [] }) },
  { match: (p, m) => /^\/api\/v1\/instances\/[^/]+\/cancel$/.test(p) && m === 'POST', reply: () => ({ status: 200, body: {} }) },
  { match: (p, m) => /^\/api\/v1\/instances\/[^/]+$/.test(p) && m === 'GET', reply: () => ({ status: 200, body: { id: I1, variables: {} } }) },
]

const AUTH = {
  session: { token: 'h.' + btoa(JSON.stringify({ sub: ME })) + '.s', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, user_id: ME, permissions: ['TasksRead', 'TasksComplete', 'InstancesRead', 'InstancesCancel'] },
}

function Frame({ children }: { children: ReactElement }): ReactElement {
  return (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={ACCESS}>
        <div className="lf-main">
          <main className="lf-content">{children}</main>
        </div>
      </AccessStateProvider>
    </AuthContext.Provider>
  )
}

/** Clicks the Cancel action of the task and waits for the confirmation to open. */
function Driver(): ReactElement {
  const ref = useRef<HTMLDivElement>(null)
  useEffect(() => {
    const release = holdHarnessReady()
    const t = window.setInterval(() => {
      const root = ref.current
      if (!root) return
      const button = root.querySelector<HTMLButtonElement>('[data-testid="task-cancel-button"]')
      if (!button) return
      button.click()
      window.clearInterval(t)
      window.setTimeout(release, 600)
    }, 150)
    return () => {
      window.clearInterval(t)
      release()
    }
  }, [])
  return (
    <div ref={ref}>
      <Frame>
        <TaskInboxPage />
      </Frame>
    </div>
  )
}

export const taskStarterCancelScreens: HarnessScreen[] = [
  {
    name: 'tasks-starter-cancel',
    routes: ROUTES,
    initialPath: `/?task=${T1}`,
    render: () => (
      <Frame>
        <TaskInboxPage />
      </Frame>
    ),
  },
  {
    name: 'tasks-starter-cancel-dialog',
    routes: ROUTES,
    initialPath: `/?task=${T1}`,
    render: () => <Driver />,
  },
]
