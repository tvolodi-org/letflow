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
  /** The hash of the current version; null while the draft was never issued. */
  content_hash?: string | null
  state: string
  approved: boolean
  decisions: PurchaseRequestDecision[]
  fulfilment_status: string | null
}

/** One line of the form (BP-PROCUREMENT-15). The server calculates the line total and the total itself. */
export interface PurchaseRequestLine {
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
export type PurchaseRequestBody = { department_id: string; justification: string; required_date: string; priority: string; lines: PurchaseRequestLine[] }

/** The answer of the raise (a draft) and of the submit (the issued version, its hash and its number). */
export type PurchaseRequestAnswer = { document_id: string; version_no: number; status?: string; content?: Record<string, unknown>; content_hash?: string | null; number?: string | null; state?: string; replayed?: boolean }

export const procurementApi = {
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
  list: (tenantId: string, status: string) => ['procurement', tenantId, 'requests', status] as const,
  request: (tenantId: string, id: string) => ['procurement', tenantId, 'request', id] as const,
  options: (tenantId: string, type: string) => ['procurement', tenantId, 'options', type] as const,
}
