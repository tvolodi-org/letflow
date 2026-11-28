/** Harness fixtures of T-3299 (the `start_form` marker of the first user task). Invented data.
 *  pd-start-form-marked — the diagram editor's panel of the step right after Start, ticked;
 *  pd-start-form-later — the panel of a later step: the tick is disabled and says why;
 *  pd-start-form-refused — a wrong mark on a later step: the server's refusal in plain words, the tick removable;
 *  canvas-start-form — the old canvas property panel (the form editor) with the tick under the form schema. */
import { useIntl } from 'react-intl'
import type { ReactElement } from 'react'
import PropertyPanel from '@/components/canvas/PropertyPanel'
import { DiagramEditPane } from '@/components/diagram/DiagramEditPane'
import { ProcessDiagramIntlProvider } from '@/components/diagram/ProcessDiagramIntlProvider'
import { PageHeader } from '@/components/ui/PageHeader'
import type { ProcessDefinition } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const FORM = { type: 'object', properties: { company: { type: 'string', title: 'Company' } }, required: ['company'] }

function definition(marked: 'data' | 'check'): ProcessDefinition {
  const attrs = (id: string, base: Record<string, unknown>) => (id === marked ? { ...base, start_form: true } : base)
  return {
    id: `def-start-form-${marked}`, name: 'register_visitor', version: '1.0.0', status: 'DRAFT',
    graph: {
      nodes: [
        { id: 'start', node_type: 'START', label: null, attributes: null },
        { id: 'data', node_type: 'HUMAN_TASK', label: 'Visitor data', attributes: attrs('data', { role: 'HEAD_OF_UNIT', assignee_type: 'STARTER', form_schema: FORM }) },
        { id: 'check', node_type: 'HUMAN_TASK', label: 'Check', attributes: attrs('check', { role: 'HEAD_OF_UNIT' }) },
        { id: 'end', node_type: 'END', label: null, attributes: null },
      ],
      edges: [{ id: 'e1', source: 'start', target: 'data' }, { id: 'e2', source: 'data', target: 'check' }, { id: 'e3', source: 'check', target: 'end' }],
    },
    created_by: 'harness', created_at: '2026-11-28T09:00:00Z', updated_at: '2026-11-28T09:00:00Z',
  }
}

const ROUTES: FixtureRoute[] = [
  { match: (p, m) => m === 'POST' && p.endsWith('/validate'), reply: () => ({ status: 200, body: { status: 'valid', findings: [] } }) },
  { match: (p, m) => m === 'GET' && p.includes('/definitions/def-start-form'), reply: () => ({ status: 200, body: definition('data') }) },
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

const editor = (name: string, def: ProcessDefinition, node: string, refused = false): HarnessScreen => ({
  name,
  routes: ROUTES,
  render: () => (
    <ProcessDiagramIntlProvider>
      <Frame>
        <DiagramEditPane def={def} editorDirty={false} onDirtyChange={() => {}} onSaved={() => {}} onReload={() => {}}
          demo={{
            selected: { kind: 'node', id: node },
            violations: refused
              ? [{ code: 'start_form_not_after_start', message: "Node 'check' (HUMAN_TASK) has 'start_form', but it is not the step right after START (the only step START leads to)" }]
              : undefined,
          }} />
      </Frame>
    </ProcessDiagramIntlProvider>
  ),
})

export const startFormScreens: HarnessScreen[] = [
  editor('pd-start-form-marked', definition('data'), 'data'),
  editor('pd-start-form-later', definition('data'), 'check'),
  editor('pd-start-form-refused', definition('check'), 'check', true),
  {
    name: 'canvas-start-form',
    routes: [],
    render: () => (
      <ProcessDiagramIntlProvider>
        <Frame>
          <PropertyPanel selectedNodeId="data" selectedNodeData={{ nodeType: 'HUMAN_TASK', name: 'Visitor data', attributes: { role: 'HEAD_OF_UNIT', assignee_type: 'STARTER', form_schema: FORM, start_form: true } }} selectedEdgeId={null}
            onUpdateNode={() => {}} onDeleteEdge={() => {}} onClose={() => {}} isReadOnly={false} nodeNames={new Map()} />
        </Frame>
      </ProcessDiagramIntlProvider>
    ),
  },
]
