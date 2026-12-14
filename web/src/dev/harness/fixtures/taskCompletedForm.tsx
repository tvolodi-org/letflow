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

/** T-4524: a COMPLETED task of the platform register-tenant process. Its submitted values are a definition
 *  list whose labels are sentences ("Realm ID (leave empty to have one made)"), and the record pane is
 *  narrow (the task list takes 70 % of the work area since SR-13, T-4481): the label column of the design
 *  list is max-content, so it took the whole pane and the value column collapsed to nothing (the value was
 *  drawn as a one-character strip at the edge of the pane). The screen shows the values of such a task.
 *
 *  The row and the instance carry what the API carries since SR-13 (T-4481): the process NAME in
 *  `process_code`, and the instance's `definition_id`. The document column then names the process
 *  (SR-11), not "Unknown record" — the text the register-tenant task of the QA must not show. */
const T2 = 'cccccccc-0000-4000-8000-000000000002'
const I2 = 'aaaaaaaa-bbbb-4ccc-8ddd-000000000002'
const D2 = 'dddddddd-0000-4000-8000-000000000002'
const completedVariables = {
  slug: 'uat-tmp-knownco',
  name: 'UAT registration uat-tmp-knownco',
  hostname: 'uat-tmp-knownco.letflow.qa.bizdala.com',
  realm_id: '',
  admin_email: 'uat-tmp-knownco@gmail.com',
  tenant_type: 'test',
  language: 'en',
}
const completedRow = {
  id: T2, instance_id: I2, token_id: 't2', node_id: 'tenant_data', node_name: 'tenant_data', status: 'COMPLETED',
  assignee_type: 'USER', assignee_ref: ME, process_code: 'platform.register_tenant', created_at: ago(3),
  form_schema: {
    // The fields of the tenant_data node of platform.register_tenant, in the order and with the
    // titles of the definition (lib/letflow/platform_processes/definition_v4.ex, the base of v6).
    properties: {
      slug: { type: 'string', title: 'Slug' },
      name: { type: 'string', title: 'Name' },
      hostname: { type: 'string', title: 'Hostname' },
      realm_id: { type: 'string', title: 'Realm ID (leave empty to have one made)' },
      admin_email: { type: 'string', title: 'Administrator e-mail' },
      tenant_type: { type: 'string', title: 'Tenant type' },
      language: { type: 'string', title: 'Invitation language' },
    },
  },
}
const completedTaskRoutes: FixtureRoute[] = [
  { match: (p, m) => p === '/api/v1/tasks/inbox' && m === 'GET', reply: () => ({ status: 200, body: { items: [completedRow], next_cursor: null, count: 1 } }) },
  { match: (p, m) => p.startsWith('/api/v1/tasks/') && m === 'GET', reply: () => ({ status: 200, body: completedRow }) },
  { match: (p, m) => /^\/api\/v1\/instances\/[^/]+\/history$/.test(p) && m === 'GET', reply: () => ({ status: 200, body: [{ actor_id: ME }] }) },
  { match: (p, m) => /^\/api\/v1\/instances\/[^/]+$/.test(p) && m === 'GET', reply: () => ({ status: 200, body: { id: I2, definition_id: D2, variables: completedVariables } }) },
  { match: (p, m) => p === `/api/v1/definitions/${D2}` && m === 'GET', reply: () => ({ status: 200, body: { id: D2, name: 'platform.register_tenant', version: '6' } }) },
  { match: (p, m) => p === '/api/v1/entities/query' && m === 'POST', reply: () => ({ status: 200, body: { items: [], next_cursor: null } }) },
]

/** The screen of the values: a business tenant (no platform group in the side nav), like the screen of
 *  the task inbox of the SR-11 fixture of the same file, but with the seven fields of the definition. */
const valuesAccess: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, user_id: ME, permissions: ['TasksRead', 'TasksComplete'] },
}

const valuesScreen: HarnessScreen = {
  name: 'tasks-inbox-completed',
  routes: [...makeRoutes(null), ...completedTaskRoutes],
  initialPath: '/tasks',
  render: inShell(
    valuesAccess,
    <>
      <TaskInboxPage />
      <AutoSelectFirst selector="[data-testid='task-row']" />
    </>,
  ),
}

export const taskCompletedFormScreens: HarnessScreen[] = [
  screen('tasks-completed-readonly', 'COMPLETED'),
  screen('tasks-open-form', 'PENDING'),
  valuesScreen,
]
