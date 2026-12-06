/** procurement.api — BP-PROCUREMENT-14 and BP-PROCUREMENT-15. Calls of the purchase request routes: the reads (list
 *  and detail) and the writes of the form (the raise and the submit). No call sends a tenant identifier; the server
 *  filters the list by requester unless the caller holds ProcurementRequestDecide. */
import { client } from '@/api/client'

const BASE = '/api/v1/modules/procurement/purchase-requests'

export const REQUEST_STATUSES = ['draft', 'submitted', 'approved', 'rejected', 'returned', 'cancelled'] as const

/** One row of `GET /purchase-requests` (`Letflow.Modules.Procurement.RequestList`). */
export interface PurchaseRequestRow {
  document_id: string
  number: string | null
  status: string
  requester: string | null
  version_no: number
  line_count: number
  updated_at: string
}

export interface PurchaseRequestPage {
  items: PurchaseRequestRow[]
  next_cursor: string | null
}

export interface PurchaseRequestDecision {
  decision: string
  version_no: number
  performer: string
  decided_at: string
}

/** `GET /purchase-requests/:id`: the state, the version and the decisions; `fulfilment_status` is null until a line is fulfilled. */
export interface PurchaseRequestDetail {
  document_id: string
  current_version_no: number
  /** The hash of the issued version; null on a draft. A decision is bound to it. */
  content_hash: string | null
  state: string
  approved: boolean
  decisions: PurchaseRequestDecision[]
  fulfilment_status: string | null
}

export type DecisionKind = 'approve' | 'reject' | 'return'

/** `POST /purchase-requests/:id/decisions`: one decision on one exact issued version (REQ-544 part 2). */
export interface DecisionInput {
  version_no: number
  content_hash: string
  decision: DecisionKind
  idempotency_key: string
}

/** One line of the form (BP-PROCUREMENT-15). The server calculates the line total and the total itself. */
export interface PurchaseRequestFormLine {
  kind: string
  description: string
  quantity: string
  unit_id: string
  estimated_unit_cost: string
  /** The three fields of a work or a service line; a material line does not carry them. */
  scope?: string
  deliverables?: string
  completion_date?: string
}

/** The body of the form. The requester is the authenticated user; the server refuses a foreign one. */
export type PurchaseRequestBody = { department_id: string; justification: string; required_date: string; priority: string; lines: PurchaseRequestFormLine[] }

/** The answer of the raise (a draft) and of the submit (the issued version, its hash and its number). */
export type PurchaseRequestAnswer = { document_id: string; version_no: number; status?: string; content?: Record<string, unknown>; content_hash?: string | null; number?: string | null; state?: string; replayed?: boolean }

/** One recorded line event as the line view shows it (`LineEvents.item/1`); `performer` and `recorded_at` are always set. */
export interface LineEventItem {
  performer: string
  recorded_at: string
  version_no: number
  user_id?: string
  source_system?: string
  identifier?: string
  display_name?: string
  kind?: string
  reason?: string
}

/** `GET /purchase-requests/:id/lines/:line_no` (`LineEvents.line_view/3`). A line is `document_id` + `line_no`. */
export interface PurchaseRequestLine {
  line_no: number
  quantity: string
  fulfilled_quantity: string
  status: string | null
  officer: LineEventItem | null
  supplier: LineEventItem | null
  procurement_document: LineEventItem | null
  cancelled: LineEventItem | null
  /** Every event of each kind in the order it was recorded (`LineEvents.line_view/3`, `history`). */
  history: { officer: LineEventItem[]; supplier: LineEventItem[]; procurement_document: LineEventItem[] }
}

export type LineAction = 'officer' | 'supplier' | 'reference' | 'cancel'

export const procurementApi = {
  decide: (id: string, body: DecisionInput) => client.post(`${BASE}/${encodeURIComponent(id)}/decisions`, body),
  line: (id: string, lineNo: number) => client.get<PurchaseRequestLine>(`${BASE}/${encodeURIComponent(id)}/lines/${lineNo}`),
  lineAction: (id: string, lineNo: number, action: LineAction, body: Record<string, string>) =>
    client.post<unknown>(`${BASE}/${encodeURIComponent(id)}/lines/${lineNo}/${action}`, body),
  list: (status: string, cursor?: string) => {
    const q = new URLSearchParams()
    if (status !== '') q.set('status', status)
    if (cursor) q.set('cursor', cursor)
    const query = q.toString()
    return client.get<PurchaseRequestPage>(`${BASE}${query === '' ? '' : `?${query}`}`)
  },
  get: (id: string) => client.get<PurchaseRequestDetail>(`${BASE}/${encodeURIComponent(id)}`),
  /** BP-PROCUREMENT-15: the raise. The server validates the lines and calculates the totals. */
  create: (body: PurchaseRequestBody) => client.post<PurchaseRequestAnswer>(BASE, body),
  /** The submit of the draft: the version, the hash it was read with and the key of this attempt. */
  submit: (id: string, body: { version_no: number; content_hash: string | null; idempotency_key: string }) =>
    client.post<PurchaseRequestAnswer>(`${BASE}/${encodeURIComponent(id)}/submit`, body),
}

export const procurementQueryKeys = {
  all: (tenantId: string) => ['procurement', tenantId] as const,
  list: (tenantId: string, status: string) => ['procurement', tenantId, 'requests', status] as const,
  request: (tenantId: string, id: string) => ['procurement', tenantId, 'request', id] as const,
  options: (tenantId: string, type: string) => ['procurement', tenantId, 'options', type] as const,
  line: (tenantId: string, id: string, lineNo: number) => ['procurement', tenantId, 'line', id, lineNo] as const,
}
