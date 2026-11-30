/** Harness fixture of T-3448: the details panel of the designer's diagram for a step that carries a description, and
 *  for the START node that declares its start inputs. The texts are a COPY of a part of
 *  `Letflow.PlatformProcesses.DefinitionV5` (lib/letflow/platform_processes/definition_v5.ex). */
import ProcessDiagram from '@/components/diagram/ProcessDiagram'
import { ProcessDiagramIntlProvider } from '@/components/diagram/ProcessDiagramIntlProvider'
import { PageHeader } from '@/components/ui/PageHeader'
import type { DefinitionGraph } from '@/types/api'
import type { HarnessScreen } from '../types'

const input = (name: string, type: string, required: boolean, source: string) => ({ name, type, required, source })
const API_OR_FORM = 'API door (start request) or the start form'

const GRAPH: DefinitionGraph = {
  nodes: [
    {
      id: 'start',
      node_type: 'START',
      label: null,
      attributes: {
        description:
          'The process starts here with the start inputs listed below. The API doors send them in the start request; a menu click sends none, and an absent variable reads as null.',
        start_inputs: [
          input('slug', 'string', true, API_OR_FORM),
          input('name', 'string', true, API_OR_FORM),
          input('tenant_type', 'string', false, 'API door (operator route) or the start form'),
          input('requested_tenant_id', 'string', false, 'API door only (provisioner or sign-up)'),
          input('notify_admin', 'boolean', false, 'derived by the server: set by the API door, or from the start form'),
        ],
      },
    },
    {
      id: 'form_gate',
      node_type: 'EXCLUSIVE_GATEWAY',
      label: null,
      attributes: {
        description:
          'Tests variables.slug != null: a start that brought a slug goes straight to validation. A start without a slug goes to the tenant data form first.',
      },
    },
    { id: 'end', node_type: 'END', label: null, attributes: { description: 'The registration is complete and the instance ends.' } },
  ],
  edges: [
    { id: 'e16', source: 'start', target: 'form_gate' },
    { id: 'e17', source: 'form_gate', target: 'end', condition: 'variables.slug != null' },
  ],
}

const screen = (selected: string) => (
  <ProcessDiagramIntlProvider>
    <PageHeader title="platform.register_tenant" />
    <ProcessDiagram graph={GRAPH} initialSelected={selected} />
  </ProcessDiagramIntlProvider>
)

export const nodeDescriptionScreens: HarnessScreen[] = [
  { name: 'pd-start-inputs', routes: [], render: () => screen('start') },
  { name: 'pd-gateway-description', routes: [], render: () => screen('form_gate') },
]
