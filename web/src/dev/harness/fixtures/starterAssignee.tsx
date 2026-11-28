/** Harness fixtures of T-3296 (assignee_type STARTER). Invented data.
 *  pd-starter-assignee — the diagram editor's step panel of a first step assigned to the starter (with its hint);
 *  canvas-starter-assignee — the old canvas property panel with the same choice;
 *  tasks-starter-mine — My Tasks for the person who started the process (Complete);
 *  tasks-starter-role — My Tasks for a holder of the step's role (Claim). */
import { useIntl } from 'react-intl'
import type { ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import PropertyPanel from '@/components/canvas/PropertyPanel'
import { DiagramEditPane } from '@/components/diagram/DiagramEditPane'
import { ProcessDiagramIntlProvider } from '@/components/diagram/ProcessDiagramIntlProvider'
import { PageHeader } from '@/components/ui/PageHeader'
import TaskInboxPage from '@/pages/tasks/TaskInboxPage'
import type { ProcessDefinition, UserSession } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const ATTRS = { role: 'HEAD_OF_UNIT', assignee_type: 'STARTER' }
const DEF: ProcessDefinition = {
  id: 'def-starter', name: 'register_visitor', version: '1.0.0', status: 'DRAFT',
  graph: {
    nodes: [
      { id: 'start', node_type: 'START', label: null, attributes: null },
      { id: 'data', node_type: 'HUMAN_TASK', label: 'Visitor data', attributes: ATTRS },
      { id: 'end', node_type: 'END', label: null, attributes: null },
    ],
    edges: [{ id: 'e1', source: 'start', target: 'data' }, { id: 'e2', source: 'data', target: 'end' }],
  },
  created_by: 'harness', created_at: '2026-11-27T09:00:00Z', updated_at: '2026-11-27T09:00:00Z',
}

const EDIT_ROUTES: FixtureRoute[] = [
  { match: (p, m) => m === 'POST' && p.endsWith('/validate'), reply: () => ({ status: 200, body: { status: 'valid', findings: [], definition_id: DEF.id } }) },
  { match: (p, m) => m === 'GET' && p.endsWith(`/definitions/${DEF.id}`), reply: () => ({ status: 200, body: DEF }) },
]

function Frame({ children }: { children: ReactElement }): ReactElement {
  const intl = useIntl()
  return (
    <div className="lf-main">
      <main className="lf-content">
        <PageHeader eyebrow={intl.formatMessage({ id: 'processDiagram.edit.pageEyebrow' })} title="Register visitor" lede={intl.formatMessage({ id: 'processDiagram.edit.pageLede' })} />
        {children}
      </main>
    </div>
  )
}

const ME = '11111111-2222-4333-8444-555555555555'
const T1 = 'cccccccc-0000-4000-8000-0000000000f1'
const I1 = 'aaaaaaaa-bbbb-4ccc-8ddd-0000000000f1'

function taskRoutes(isStarter: boolean): FixtureRoute[] {
  const task = {
    id: T1, instance_id: I1, token_id: 't1', node_id: 'data', node_name: 'Visitor data', status: 'PENDING',
    assignee_type: 'STARTER', assignee_ref: 'HEAD_OF_UNIT', is_starter: isStarter, definition_name: 'Register visitor',
    form_schema: { type: 'object', properties: { visitor_name: { type: 'string', title: 'Visitor name' } }, required: ['visitor_name'] },
    created_at: new Date(Date.now() - 2 * 60_000).toISOString(),
  }
  return [
    { match: (p, m) => p === '/api/v1/tasks/inbox' && m === 'GET', reply: () => ({ status: 200, body: { items: [task], next_cursor: null, count: 1 } }) },
    { match: (p, m) => p.startsWith('/api/v1/tasks/') && m === 'GET', reply: () => ({ status: 200, body: task }) },
    { match: (p, m) => /^\/api\/v1\/instances\/[^/]+\/history$/.test(p) && m === 'GET', reply: () => ({ status: 200, body: [] }) },
    { match: (p, m) => /^\/api\/v1\/instances\/[^/]+$/.test(p) && m === 'GET', reply: () => ({ status: 200, body: { id: I1, variables: {} } }) },
  ]
}

const AUTH = {
  session: { token: 'h.' + btoa(JSON.stringify({ sub: ME })) + '.s', tenant_id: 'harness-tenant' } as unknown as UserSession,
  isAuthenticated: true,
} as unknown as AuthContextValue
const ACCESS = { status: 'ready' as const, info: { roles: [], platform_tenant: false, user_id: ME, permissions: ['TasksRead', 'TasksComplete'] } }

const taskScreen = (name: string, isStarter: boolean): HarnessScreen => ({
  name,
  routes: taskRoutes(isStarter),
  initialPath: `/?task=${T1}`,
  render: () => (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={ACCESS}>
        <div className="lf-main">
          <main className="lf-content"><TaskInboxPage /></main>
        </div>
      </AccessStateProvider>
    </AuthContext.Provider>
  ),
})

export const starterAssigneeScreens: HarnessScreen[] = [
  {
    name: 'pd-starter-assignee',
    routes: EDIT_ROUTES,
    render: () => (
      <ProcessDiagramIntlProvider>
        <Frame>
          <DiagramEditPane def={DEF} editorDirty={false} onDirtyChange={() => {}} onSaved={() => {}} onReload={() => {}} demo={{ selected: { kind: 'node', id: 'data' } }} />
        </Frame>
      </ProcessDiagramIntlProvider>
    ),
  },
  {
    name: 'canvas-starter-assignee',
    routes: [],
    render: () => (
      <ProcessDiagramIntlProvider>
        <Frame>
          <PropertyPanel selectedNodeId="data" selectedNodeData={{ nodeType: 'HUMAN_TASK', name: 'Visitor data', attributes: ATTRS }} selectedEdgeId={null}
            onUpdateNode={() => {}} onDeleteEdge={() => {}} onClose={() => {}} isReadOnly={false} nodeNames={new Map()} />
        </Frame>
      </ProcessDiagramIntlProvider>
    ),
  },
  taskScreen('tasks-starter-mine', true),
  taskScreen('tasks-starter-role', false),
]
