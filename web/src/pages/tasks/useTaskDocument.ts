/** useTaskDocuments — T-1380 / GATE B R3. For each task's instance: the stock document (or count order) it is about and the
 *  person who started the flow, so a row and the detail panel can show the document, not a bare node name. One cached
 *  read per instance (capped like useTaskSubjects). The core inbox cannot import a module (lint rule), so the document
 *  reads go through the client by route. A read that fails gives `null` (the screen shows "Document not available"). */
import { useQueries } from '@tanstack/react-query'
import { instancesApi } from '@/api/instances'
import { definitionsApi } from '@/api/definitions'
import { client } from '@/api/client'
import { useAuth } from '@/auth/AuthContext'
import { referenceQueryKeys } from '@/lib/references/referenceQueryKeys'

const STOCK_DOCUMENTS = '/api/v1/modules/stock/documents'
const STOCK_COUNTS = '/api/v1/modules/stock/counts'
const ASSET_DOCUMENTS = '/api/v1/modules/assets/documents'
const CAP = 50

export interface TaskDocLine {
  line_no: number
  catalog_item_id: string
  catalog_uom_id: string
  catalog_lot_id?: string | null
  quantity: string
  /** Asset documents (assets_*): the line names a card (resolved to "inventory number - name" by the reference labels), not a catalog item. */
  assetId?: string
  locationId?: string | null
}

/** The part of a stock document / count order the inbox shows. */
export interface TaskDoc {
  /** The record id and the screen route that shows it inside its list (`list | document`), T-2018. */
  id: string
  path: string
  type: 'document' | 'count'
  /** `document_type` process variable (`stock_*`, `assets_*`); selects the kind word. */
  typeKey?: string
  kind: string
  state: string
  number: string
  orgUnitId: string | null
  locationIds: string[]
  locationId: string | null
  fromLocationId: string | null
  toOrgUnitId: string | null
  /** Asset documents: the material responsible person (employee id); transfer/handover carry a from and a to. */
  responsibleId: string | null
  fromResponsibleId: string | null
  toResponsibleId: string | null
  toLocationId: string | null
  eventTime: string | null
  plannedStart: string | null
  plannedEnd: string | null
  note: string | null
  lines: TaskDocLine[]
}

export interface TaskContext {
  doc: TaskDoc | null
  issuerId: string | null
  /** Display name (else login name) of the issuer, from the instance history; `null` when the server could not resolve it. */
  issuerLabel: string | null
  /** SR-11: true when the instance names a document or count order (a platform process has none). */
  hasDocument: boolean
  /** The instance's process variables as the API serves them (redacted); the submitted values of a COMPLETED task are read here. */
  variables: Record<string, unknown>
  definitionName: string
  definitionVersion: string
}

type Raw = Record<string, unknown>
const s = (v: unknown): string => (typeof v === 'string' ? v : '')
const sn = (v: unknown): string | null => (typeof v === 'string' && v !== '' ? v : null)

function toDoc(type: 'document' | 'count', r: Raw): TaskDoc {
  const lines = Array.isArray(r['lines']) ? (r['lines'] as TaskDocLine[]) : []
  const isCount = type === 'count'
  return {
    id: s(r['id']),
    path: '',
    type,
    kind: isCount ? 'count' : s(r['kind']),
    state: s(isCount ? r['status'] : r['state']),
    number: s(r['number']),
    orgUnitId: sn(r['org_unit_id']),
    locationIds: isCount && Array.isArray(r['location_ids']) ? (r['location_ids'] as string[]) : [],
    locationId: sn(r['location_id']),
    fromLocationId: sn(r['from_location_id']),
    toOrgUnitId: sn(r['to_org_unit_id']),
    responsibleId: sn(r['material_responsible_id']),
    fromResponsibleId: sn(r['from_material_responsible_id']),
    toResponsibleId: sn(r['to_material_responsible_id']),
    toLocationId: sn(r['to_location_id']),
    eventTime: sn(r['event_time']),
    plannedStart: sn(r['planned_start']),
    plannedEnd: sn(r['planned_end']),
    note: sn(r['note']),
    lines,
  }
}

/** An asset document (opening, commission, ...): the lines name asset cards. Same TaskDoc shape as a stock document. */
function toAssetDoc(typeKey: string, r: Raw): TaskDoc {
  const raw = Array.isArray(r['lines']) ? (r['lines'] as Raw[]) : []
  const lines: TaskDocLine[] = raw.map((l, i) => {
    return {
      line_no: typeof l['line_no'] === 'number' ? (l['line_no'] as number) : i + 1,
      catalog_item_id: '',
      catalog_uom_id: '',
      quantity: s(l['quantity']),
      assetId: s(l['asset_id']),
      locationId: sn(l['location_id']),
    }
  })
  const base = toDoc('document', r)
  // the document date: the event time when the document carries one, else the issue time
  return { ...base, typeKey, lines, path: `/admin/assets/documents/${encodeURIComponent(base.id)}`, eventTime: base.eventTime ?? sn(r['issued_at']) }
}

async function issuerOf(instanceId: string): Promise<{ id: string | null; label: string | null }> {
  try {
    // Read by route: the instance history route, first event (the one that started the flow).
    const res = (await client.get<unknown>(`/api/v1/instances/${encodeURIComponent(instanceId)}/history`, { limit: 1 })) as unknown
    const list = Array.isArray(res) ? res : ((res as { items?: unknown[] } | null)?.items ?? [])
    const first = list[0] as { actor_id?: unknown; actor_label?: unknown; actor_display_name?: unknown } | undefined
    return { id: sn(first?.actor_id), label: sn(first?.actor_label) ?? sn(first?.actor_display_name) }
  } catch {
    return { id: null, label: null }
  }
}

async function contextOf(instanceId: string): Promise<TaskContext> {
  const inst = await instancesApi.get(instanceId)
  const vars = (inst?.variables ?? {}) as Record<string, unknown>
  const type = s(vars['document_type'])
  const docId = s(vars['document_id'])
  const orderId = s(vars['count_order_id'])
  let doc: TaskDoc | null = null
  try {
    if (orderId !== '') {
      const d = toDoc('count', (await client.get<Raw>(`${STOCK_COUNTS}/${encodeURIComponent(orderId)}`)) ?? {})
      doc = { ...d, id: d.id || orderId, path: `/admin/stock/counts/${encodeURIComponent(d.id || orderId)}` }
    }
    else if (type.startsWith('assets_') && docId !== '') {
      const d = toAssetDoc(type, (await client.get<Raw>(`${ASSET_DOCUMENTS}/${encodeURIComponent(docId)}`)) ?? {})
      doc = { ...d, id: d.id || docId, path: `/admin/assets/documents/${encodeURIComponent(d.id || docId)}` }
    } else if (type.startsWith('stock_') && docId !== '') {
      const d = toDoc('document', (await client.get<Raw>(`${STOCK_DOCUMENTS}/${encodeURIComponent(docId)}`)) ?? {})
      doc = { ...d, id: d.id || docId, path: `/admin/stock/documents/${encodeURIComponent(d.id || docId)}` }
    }
  } catch {
    doc = null
  }
  const issuer = await issuerOf(instanceId)
  let def = { name: '', version: '' }
  try {
    const d = await definitionsApi.get(s(inst?.definition_id))
    def = { name: s(d?.name), version: s(d?.version) }
  } catch {
    /* the process name stays empty: the row shows a dash */
  }
  const hasDocument = orderId !== '' || (docId !== '' && (type.startsWith('assets_') || type.startsWith('stock_')))
  return { doc, issuerId: issuer.id, issuerLabel: issuer.label, hasDocument, variables: vars, definitionName: def.name, definitionVersion: def.version }
}

/** instance id -> context; `undefined` while loading, `null` when the instance cannot be read. */
export function useTaskContexts(instanceIds: string[]): (instanceId: string) => TaskContext | null | undefined {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const ids = [...new Set(instanceIds)].slice(0, CAP)
  const results = useQueries({
    queries: ids.map((id) => ({
      queryKey: referenceQueryKeys.taskDocument(tenantId, id),
      queryFn: () => contextOf(id),
      retry: false,
    })),
  })
  const byId = new Map(ids.map((id, i) => [id, results[i]]))
  return (instanceId) => {
    const r = byId.get(instanceId)
    if (!r || r.isPending) return undefined
    return r.data ?? null
  }
}
