import { ReactFlowProvider } from '@xyflow/react'
import type { Node, Edge } from '@xyflow/react'
import type { MutableRefObject } from 'react'

import type { ProcessDefinition, DefinitionGraph } from '@/types/api'
import type { CanvasNodeData, CanvasEdgeData } from '@/utils/canvas/graphToFlow'
import { ProcessDiagramLazy } from '@/components/diagram/ProcessDiagramLazy'
import { ProcessDiagramIntlProvider } from '@/components/diagram/ProcessDiagramIntlProvider'
import { DefinitionVersionsPane } from '@/components/diagram/DefinitionVersionsPane'
import { DiagramEditPane } from '@/components/diagram/DiagramEditPane'
import type { DefinitionView } from '@/components/diagram/DefinitionViewSwitch'
import ProcessCanvas from '@/components/canvas/ProcessCanvas'
import NodePalette from '@/components/canvas/NodePalette'
import PropertyPanel from '@/components/canvas/PropertyPanel'
import ValidationSummaryBar from '@/components/canvas/ValidationSummaryBar'
import ReleaseCheckPanel from '@/components/canvas/ReleaseCheckPanel'
import type { ValidationError } from '@/components/canvas/ValidationSummaryBar'
import type { ReleaseCheckState } from '@/components/canvas/ReleaseCheckPanel'
import { JsonEditor } from '@/components/ui/JsonEditor'

type CanvasStateRef = MutableRefObject<{ nodesJSON: string; edgesJSON: string } | null>

interface DefinitionEditorCanvasTabProps {
  definitionId: string
  editorKey: number
  view: DefinitionView
  isReadOnly: boolean
  editorMounted: boolean
  initialNodes: Node<CanvasNodeData>[]
  initialEdges: Edge<CanvasEdgeData>[]
  canvasStateRef: CanvasStateRef
  onDirtyChange: (dirty: boolean) => void
  onSelectedNodeChange: (id: string | null, nodeData?: CanvasNodeData) => void
  onSelectedEdgeChange: (id: string | null) => void
  paletteAddTrigger: { counter: number; nodeType: string } | undefined
  nodeUpdateTrigger: { nodeId: string; data: Partial<CanvasNodeData>; counter: number } | null
  nodeValidationTrigger: { updates: Record<string, string | null>; counter: number } | null
  autoLayoutTrigger: { counter: number }
  undoTrigger: { counter: number }
  redoTrigger: { counter: number }
  conditionErrors: Map<string, string>
  onAddNode: (nodeType: import('@/types/api').NodeType) => void
  selectedNodeId: string | null
  selectedNodeData: CanvasNodeData | undefined
  selectedEdgeId: string | null
  nodeNames: Map<string, string>
  onUpdateNode: (nodeId: string, data: Partial<CanvasNodeData>) => void
  onDeleteEdge: (edgeId: string) => void
  onClosePropertyPanel: () => void
  showRawJson: boolean
  currentGraphJson: string
  releaseCheck: ReleaseCheckState
  validationErrors: ValidationError[]
  serverValidationErrors: ValidationError[]
}

export function DefinitionEditorCanvasTab(props: DefinitionEditorCanvasTabProps) {
  const {
    definitionId, editorKey, view, isReadOnly, editorMounted, initialNodes, initialEdges,
    canvasStateRef, onDirtyChange, onSelectedNodeChange, onSelectedEdgeChange,
    paletteAddTrigger, nodeUpdateTrigger, nodeValidationTrigger, autoLayoutTrigger,
    undoTrigger, redoTrigger, conditionErrors, onAddNode, selectedNodeId,
    selectedNodeData, selectedEdgeId, nodeNames, onUpdateNode, onDeleteEdge,
    onClosePropertyPanel, showRawJson, currentGraphJson, releaseCheck,
    validationErrors, serverValidationErrors,
  } = props

  if (!editorMounted && view !== 'editor') return null

  return (
    <div
      key={`${definitionId || 'new'}:${editorKey}`}
      data-testid="definition-editor-view"
      hidden={view !== 'editor'}
      style={{ display: view === 'editor' ? 'flex' : 'none', flex: 1, overflow: 'hidden' }}
    >
      <ReactFlowProvider>
        <NodePalette isReadOnly={isReadOnly} onAddNode={onAddNode} />
        <div style={{ flex: 1, position: 'relative', display: 'flex', flexDirection: 'column' }}>
          <ProcessCanvas
            definitionId={definitionId}
            initialNodes={initialNodes}
            initialEdges={initialEdges}
            isReadOnly={isReadOnly}
            onDirtyChange={onDirtyChange}
            canvasStateRef={canvasStateRef}
            onSelectedNodeChange={onSelectedNodeChange}
            onSelectedEdgeChange={onSelectedEdgeChange}
            paletteAddTrigger={paletteAddTrigger}
            nodeUpdateTrigger={nodeUpdateTrigger}
            nodeValidationTrigger={nodeValidationTrigger}
            autoLayoutTrigger={autoLayoutTrigger}
            undoTrigger={undoTrigger}
            redoTrigger={redoTrigger}
            conditionErrors={conditionErrors}
          />
          {showRawJson && (
            <div data-testid="raw-json-drawer" style={{ borderTop: '1px solid var(--border-default)', background: 'var(--surface-card)', padding: '6px 16px' }}>
              <JsonEditor value={currentGraphJson} onChange={() => {}} label="Raw Graph JSON (debug)" readOnly height={160} />
            </div>
          )}
          <ReleaseCheckPanel state={releaseCheck} />
          <ValidationSummaryBar errors={[...validationErrors, ...serverValidationErrors]} />
        </div>
        <PropertyPanel
          selectedNodeId={selectedNodeId}
          selectedNodeData={selectedNodeData}
          selectedEdgeId={selectedEdgeId}
          nodeNames={nodeNames}
          onUpdateNode={onUpdateNode}
          onDeleteEdge={onDeleteEdge}
          onClose={onClosePropertyPanel}
          isReadOnly={isReadOnly}
        />
      </ReactFlowProvider>
    </div>
  )
}

export function DefinitionDiagramTab({ graph }: { graph: DefinitionGraph }) {
  return (
    <div data-testid="definition-diagram-view" style={{ flex: 1, overflow: 'auto', padding: 'var(--space-4)' }}>
      <ProcessDiagramIntlProvider><ProcessDiagramLazy graph={graph} /></ProcessDiagramIntlProvider>
    </div>
  )
}

export function DefinitionVersionsTab({ def }: { def: ProcessDefinition }) {
  return (
    <div data-testid="definition-versions-view" style={{ flex: 1, overflow: 'auto', padding: 'var(--space-4)' }}>
      <ProcessDiagramIntlProvider><DefinitionVersionsPane def={def} /></ProcessDiagramIntlProvider>
    </div>
  )
}

interface DefinitionDiagramEditTabProps {
  def: ProcessDefinition
  justSaved: boolean
  editorDirty: boolean
  view: DefinitionView
  onDirtyChange: (dirty: boolean) => void
  onProblemsChange: (count: number) => void
  onSaved: (definition: ProcessDefinition, copied: boolean) => void
  onReload: () => void
  tenantId: string | null
}

export function DefinitionDiagramEditTab({ def, justSaved, editorDirty, view, ...callbacks }: DefinitionDiagramEditTabProps) {
  return (
    <div data-testid="definition-edit-view" hidden={view !== 'edit'} style={{ flex: 1, overflow: 'auto', padding: 'var(--space-4)', display: view === 'edit' ? undefined : 'none' }}>
      <ProcessDiagramIntlProvider>
        <DiagramEditPane key={def.id} def={def} justSaved={justSaved} editorDirty={editorDirty} {...callbacks} />
      </ProcessDiagramIntlProvider>
    </div>
  )
}

