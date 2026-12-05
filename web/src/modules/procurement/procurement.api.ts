/** procurement.api — BP-PROCUREMENT-14. Reads of the purchase request routes (list and detail). No call sends a
 *  tenant identifier; the server filters the list by requester unless the caller holds ProcurementRequestDecide. */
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

export const procurementApi = {
  decide: (id: string, body: DecisionInput) => client.post(`${BASE}/${encodeURIComponent(id)}/decisions`, body),
  list: (status: string, cursor?: string) => {
    const q = new URLSearchParams()
    if (status !== '') q.set('status', status)
    if (cursor) q.set('cursor', cursor)
    const query = q.toString()
    return client.get<PurchaseRequestPage>(`${BASE}${query === '' ? '' : `?${query}`}`)
  },
  get: (id: string) => client.get<PurchaseRequestDetail>(`${BASE}/${encodeURIComponent(id)}`),
}

export const procurementQueryKeys = {
  all: (tenantId: string) => ['procurement', tenantId] as const,
  list: (tenantId: string, status: string) => ['procurement', tenantId, 'requests', status] as const,
  request: (tenantId: string, id: string) => ['procurement', tenantId, 'request', id] as const,
}
