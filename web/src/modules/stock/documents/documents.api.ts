/** documents.api — GH 3769 / REQ-722. Calls of the stock document routes (REQ-712, REQ-713). No call sends a tenant
 *  identifier; a body never carries a server-set value (line_id, line_no, header_id, number, state). */
import { client } from '@/api/client'
import type { UiLocale } from '@/i18n/uiLocaleStore'
import type { DocumentFormId } from '../forms/officialForms'

const BASE = '/api/v1/modules/stock/documents'

export interface DocumentRow {
  id: string
  kind: string
  state: string
  number: string | null
  issued_at?: string | null
  org_unit_id: string | null
  event_time: string | null
}
export interface DocumentsPageBody {
  next_cursor: string | null
  rows: DocumentRow[]
}
export interface DocumentLine {
  line_id?: string
  line_no: number
  catalog_item_id: string
  catalog_uom_id: string
  catalog_lot_id?: string | null
  quantity: string
  /** Quick count (REQ-854): the book quantity, the counted quantity and their difference. */
  book_quantity?: string | null
  counted_quantity?: string | null
  difference?: string | null
  /** Inspection (T-3454): the quantity the receipt was issued with and the damaged one. */
  received_quantity?: string | null
  damaged_quantity?: string | null
  unit_price?: string | null
  line_value?: string | null
  /** Opening balance (REQ-725). */
  location_id?: string | null
  responsible_id?: string | null
  received_on?: string | null
  /** Opening balance: the pair an xlsx import set (carried back on an edit). */
  external_ref_system?: string | null
  external_ref_id?: string | null
}
export interface StockDocument {
  id: string
  kind: string
  state: string
  /** T-3626: on `GET /documents/:id` only: the caller may post, and the kind's post step needs a second person. */
  can_post?: boolean
  four_eyes_on?: boolean
  number: string | null
  issued_at?: string | null
  org_unit_id: string | null
  location_id: string | null
  responsible_id: string | null
  counterparty_id?: string | null
  /** REQ-721: the sides of a transfer, hand over or return (a return keeps its to department in `org_unit_id`). */
  from_org_unit_id?: string | null
  from_location_id?: string | null
  from_responsible_id?: string | null
  to_org_unit_id?: string | null
  to_location_id?: string | null
  to_responsible_id?: string | null
  event_time: string | null
  note?: string | null
  supplier_document_ref?: string | null
  received_on?: string | null
  reason_code?: string | null
  reason_text?: string | null
  /** Inspection (T-3454): the receipt the inspection names and the issued version of it. */
  receipt_document_id?: string | null
  receipt_version_no?: number | null
  /** Opening balance: the external reference an xlsx import names the draft by. */
  external_ref_system?: string | null
  external_ref_id?: string | null
  lines: DocumentLine[]
  posted_at?: string | null
  posted_by?: string | null
  posted_by_label?: string | null
  reversed_at?: string | null
  reversed_by?: string | null
  reversed_by_label?: string | null
  posting_check?: string | null
}
export interface CheckResult {
  ok: boolean
  lines: { line_no: number; reasons: string[] }[]
}
/** The body of a create (POST) and of an edit (PUT, the whole document). */
export type DocumentBody = Record<string, unknown>

/** The query keys of the document list. A key that is empty is not sent.
 *  `number` (T-5113) is a part of the number a reader sees: the server takes 1..40 characters
 *  after trimming and matches it case-insensitively as a substring. */
export type DocumentListParams = {
  kind?: string
  state?: string
  org_unit_id?: string
  number?: string
  limit?: string
  cursor?: string
}

export interface PostDirectResult { outcome: 'posted' | 'issued_not_posted' | 'cancelled' | 'refused'; reason?: string | null }

export const documentsApi = {
  list: (params: DocumentListParams) => client.get<DocumentsPageBody>(BASE, params),
  get: (id: string) => client.get<StockDocument>(`${BASE}/${encodeURIComponent(id)}`),
  /** REQ-848: idempotency-key header sent on create; same body after a network error reuses the key. */
  create: (body: DocumentBody, key: string) =>
    client.postWithHeaders<StockDocument>(BASE, body, { 'idempotency-key': key }),
  replace: (id: string, body: DocumentBody) => client.put<StockDocument>(`${BASE}/${encodeURIComponent(id)}`, body),
  discard: (id: string) => client.delete<void>(`${BASE}/${encodeURIComponent(id)}`),
  /** REQ-848: idempotency-key header sent on issue; same document and action after a failure reuse the key. */
  issue: (id: string, key: string) =>
    client.postWithHeaders<StockDocument>(`${BASE}/${encodeURIComponent(id)}/issue`, undefined, { 'idempotency-key': key }),
  /** REQ-848: idempotency-key header sent on post; same document and action after a failure reuse the key. */
  post: (id: string, key: string) =>
    client.postWithHeaders<StockDocument>(`${BASE}/${encodeURIComponent(id)}/post`, undefined, { 'idempotency-key': key }),
  /** T-3626: one tap, issue and the caller's own post task (the server action of the voice command, no audio). */
  postDirect: (id: string, key: string) =>
    client.postWithHeaders<PostDirectResult>(`/api/v1/modules/stock/voice/documents/${encodeURIComponent(id)}/post-direct`, undefined, { 'idempotency-key': key }),
  reverse: (id: string, body: { reason_code: string; reason_text?: string }) =>
    client.post<StockDocument>(`${BASE}/${encodeURIComponent(id)}/reverse`, body),
  /** REQ-726: dry check of a draft opening balance, nothing is written. */
  check: (id: string) => client.post<CheckResult>(`${BASE}/${encodeURIComponent(id)}/check`),
  /** REQ-738: the PDF of a transfer, hand over or return; the language is the UI language. */
  /** The plain act, a PDF; `format: 'docx'` is its Word file (the company's own template refuses the PDF). */
  print: (id: string, lang: UiLocale, format?: 'docx') => client.getBlob(`${BASE}/${encodeURIComponent(id)}/print`, { lang, format }),
  /** T-1434: the official Z-2 issue note; T-1417: Z-5 (internal movement invoice of a transfer); T-1912: Z-1 (receipt order); .docx or .pdf, ru or kk. */
  printForm: (id: string, form: DocumentFormId, format: 'docx' | 'pdf', lang: 'ru' | 'kk') =>
    client.getBlob(`${BASE}/${encodeURIComponent(id)}/print`, { form, format, lang }),
  /** The server reads the key `reason` (Posting.cancel/5). */
  cancel: (id: string, body: { reason: string }) => client.post<StockDocument>(`${BASE}/${encodeURIComponent(id)}/cancel`, body),
}
