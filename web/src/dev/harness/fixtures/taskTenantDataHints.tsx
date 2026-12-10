/** Harness fixture of T-4263: the My tasks form of the tenant_data task with a hint under every field. Invented data. */
import { useEffect, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import TaskInboxPage from '@/pages/tasks/TaskInboxPage'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const ME = '11111111-2222-4333-8444-555555555555'
const T1 = 'cccccccc-0000-4000-8000-0000000000c1'
const I1 = 'aaaaaaaa-bbbb-4ccc-8ddd-0000000000c1'

const TASK = {
  id: T1, instance_id: I1, token_id: 't1', node_id: 'tenant_data', node_name: 'Tenant data', status: 'PENDING',
  assignee_type: 'STARTER', assignee_ref: 'HEAD_OF_UNIT', is_starter: true, definition_name: 'platform.register_tenant',
  form_schema: {
    type: 'object',
    required: ['slug', 'name', 'hostname'],
    properties: {
      slug: { type: 'string', title: 'Slug' },
      name: { type: 'string', title: 'Name' },
      hostname: { type: 'string', title: 'Hostname' },
      realm_id: { type: 'string', title: 'Realm id' },
      admin_email: { type: 'string', title: 'Admin e-mail' },
      tenant_type: { type: 'string', title: 'Tenant type', enum: ['production', 'test'] },
      language: { type: 'string', title: 'Language', enum: ['ru', 'kk', 'en'] },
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

const REFUSAL_ROUTE: FixtureRoute = {
  match: (p, m) => /^\/api\/v1\/tasks\/[^/]+\/complete$/.test(p) && m === 'POST',
  reply: () => ({ status: 422, body: { type: 'about:blank', title: 'Unprocessable', status: 422, error: 'tenant_data_refused', field: 'slug', code: 'slug_taken' } }),
}

/** T-4268: presses Complete once the form is shown, so the refusal (slug taken) appears under its field. */
function AutoComplete({ children }: { children: ReactElement }): ReactElement {
  useEffect(() => {
    const t = setInterval(() => {
      const b = document.querySelector<HTMLButtonElement>('[data-testid="task-complete-button"]')
      if (b) { clearInterval(t); b.click() }
    }, 100)
    return () => clearInterval(t)
  }, [])
  return children
}

export const taskTenantDataHintsScreens: HarnessScreen[] = [
  {
    name: 'tasks-tenant-data-hints',
    routes: ROUTES,
    initialPath: `/?task=${T1}`,
    render: () => (
      <Frame>
        <TaskInboxPage />
      </Frame>
    ),
  },
  {
    name: 'tasks-tenant-data-refused',
    routes: [REFUSAL_ROUTE, ...ROUTES],
    initialPath: `/?task=${T1}`,
    render: () => (
      <Frame>
        <AutoComplete>
          <TaskInboxPage />
        </AutoComplete>
      </Frame>
    ),
  },
]
