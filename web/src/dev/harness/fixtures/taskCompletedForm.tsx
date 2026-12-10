/** Harness screens of SR-11: a COMPLETED task of a platform process (no document) shows its submitted values read-only;
 *  the same task still open keeps its inputs. */
import TaskInboxPage from '@/pages/tasks/TaskInboxPage'
import type { AccessState } from '@/auth/access/types'
import type { FixtureRoute, HarnessScreen } from '../types'
import { makeRoutes } from './layoutBase'
import { inShell, AutoSelectFirst } from './listDetailSlice5'

const ME = '11111111-2222-4333-8444-555555555555'
const T1 = 'cccccccc-0000-4000-8000-000000000011'
const I1 = 'aaaaaaaa-bbbb-4ccc-8ddd-000000000011'
const D1 = 'dddddddd-0000-4000-8000-000000000011'
const ago = (min: number) => new Date(Date.now() - min * 60_000).toISOString()

const access: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: true, user_id: ME, permissions: ['TasksRead', 'TasksComplete'] },
}

const formSchema = {
  type: 'object',
  properties: {
    slug: { type: 'string', title: 'Slug' },
    hostname: { type: 'string', title: 'Hostname' },
    admin_email: { type: 'string', title: 'Administrator e-mail' },
    language: { type: 'string', title: 'Invitation language' },
  },
}

function routes(status: string): FixtureRoute[] {
  const task = {
    id: T1, instance_id: I1, token_id: 't1', node_id: 'tenant_data', node_name: 'Tenant data', status,
    assignee_type: 'USER', assignee_ref: ME, created_at: ago(30), correlation_key: 'REG-2026-0007', form_schema: formSchema,
  }
  return [
    ...makeRoutes(null),
    { match: (p, m) => p === '/api/v1/tasks/inbox' && m === 'GET', reply: () => ({ status: 200, body: { items: [task], next_cursor: null, count: 1 } }) },
    { match: (p, m) => p.startsWith('/api/v1/tasks/') && m === 'GET', reply: () => ({ status: 200, body: task }) },
    { match: (p, m) => /^\/api\/v1\/instances\/[^/]+\/history$/.test(p) && m === 'GET', reply: () => ({ status: 200, body: [{ actor_id: ME }] }) },
    {
      match: (p, m) => /^\/api\/v1\/instances\/[^/]+$/.test(p) && m === 'GET',
      reply: () => ({
        status: 200,
        body: { id: I1, definition_id: D1, variables: { slug: 'north-co', hostname: 'north-co.example.test', admin_email: 'admin@example.test', language: 'en' } },
      }),
    },
    { match: (p, m) => /^\/api\/v1\/definitions\/[^/]+$/.test(p) && m === 'GET', reply: () => ({ status: 200, body: { id: D1, name: 'platform.register_tenant', version: '5' } }) },
    { match: (p, m) => p === '/api/v1/entities/query' && m === 'POST', reply: () => ({ status: 200, body: { items: [], next_cursor: null } }) },
  ]
}

function screen(name: string, status: string): HarnessScreen {
  return {
    name,
    routes: routes(status),
    initialPath: '/tasks',
    render: inShell(
      access,
      <>
        <TaskInboxPage />
        <AutoSelectFirst selector="[data-testid='task-row']" />
      </>,
    ),
  }
}

export const taskCompletedFormScreens: HarnessScreen[] = [
  screen('tasks-completed-readonly', 'COMPLETED'),
  screen('tasks-open-form', 'PENDING'),
]
