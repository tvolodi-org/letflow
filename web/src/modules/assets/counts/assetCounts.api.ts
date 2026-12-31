/** assetCounts.api — T-1933 / REQ-822 (K7a). Calls of the asset count order routes (REQ-816). No call sends a tenant
 *  identifier. issue and cancel take an empty body (a body is 422 field_not_allowed). */
import { client } from '@/api/client'

const BASE = '/api/v1/modules/assets/counts'

export interface AssetCountOrder {
  id: string
  org_unit_id: string
  kinds: string[]
  status: string
  planned_start: string | null
  planned_end: string | null
  chair_employee_id: string | null
  member_employee_ids: string[]
  location_ids: string[]
  note: string | null
  freeze_locations?: boolean
  freeze_state?: 'none' | 'active' | 'ended' | 'expired' | null
  freeze_started_at?: string | null
  freeze_until?: string | null
  number?: string | null
  document_id?: string | null
  issued_at?: string | null
  cancelled_at?: string | null
  cut_off_at?: string | null
  sheet_document_id?: string | null
  sheet_number?: string | null
  closed_at?: string | null
  sheet_signed_at?: string | null
}

/** The line view of REQ-817 (also the content of the issued sheet). */
export interface CountLine {
  line_no: number
  kind: 'book' | 'surplus'
  asset_id: string | null
  asset_kind: string | null
  inventory_number: string | null
  name: string | null
  description: string | null
  book_location_id: string | null
  book_material_responsible_id: string | null
  book_actual_user_id: string | null
  book_quantity: string | null
  counted_quantity: string | null
  observed_location_id: string | null
  observed_material_responsible_id: string | null
  observed_actual_user_id: string | null
  condition: string | null
}

/** The whole input of a line (PUT replaces it): `found` for fixed and intangible, `counted_quantity` for the rest. */
export interface CountLineInput {
  found?: boolean
  counted_quantity?: string
  observed_location_id?: string
  observed_material_responsible_id?: string
  observed_actual_user_id?: string
  condition?: string
}

export type CountSurplusInput = Omit<CountLineInput, 'found'> & { asset_id?: string; description?: string }

export interface CountScanAnswer {
  outcome: 'location_set' | 'counted' | 'already_counted' | 'surplus_added'
  scanned_text: string
  location_id: string | null
  location_name: string | null
  line: CountLine | null
}

export interface CountEntry {
  entry_no: number
  line_no: number | null
  action: string
  method: string | null
  scanned_text: string | null
  scan_outcome: string | null
  location_id: string | null
  entered_by: string | null
  entered_by_employee_id: string | null
  entered_at: string
}

/** The nine keys of REQ-816 criterion 1; PUT replaces the whole draft. */
export interface AssetCountOrderBody {
  org_unit_id: string
  kinds: string[]
  planned_start: string
  planned_end: string
  chair_employee_id: string
  member_employee_ids: string[]
  location_ids: string[]
  note: string | null
  freeze_locations: boolean
}

export interface CountPage<T> {
  rows: T[]
  next_cursor: string | null
}

/** Who may decide and sign: the first stage of the assets approval route, else the tenant setting. */
export interface CountResultSigner {
  /** The role that signs; empty when the route names one person. */
  name: string
  /** The tenant has no routing role of that name. */
  configured: boolean
  /** The caller holds the role (or is the named person). */
  held: boolean
}

/** One side of a difference: the book key or the observed key. */
export interface CountResultSide {
  org_unit_id: string | null
  location_id: string | null
  material_responsible_id: string | null
  actual_user_id: string | null
}

/** One result line: a difference of the issued sheet with its proposed and its chosen decision. */
export interface CountResultLine {
  line_no: number
  difference: string
  proposed_decision: string
  decision: string
  reason_text: string | null
  decided_by: string | null
  decided_at: string | null
  asset_id: string | null
  asset_kind: string | null
  inventory_number: string | null
  name: string | null
  description: string | null
  book_quantity: string | null
  counted_quantity: string | null
  condition: string | null
  quantity: string | null
  from: CountResultSide | null
  to: CountResultSide | null
  document_kind: string | null
  document_id: string | null
  document_state: string | null
}

/** The result of a count (REQ-819, K4). */
export interface CountResult {
  count_id: string
  status: string
  sheet_document_id: string | null
  sheet_number: string | null
  signer_role: CountResultSigner
  result_document_id: string | null
  result_number: string | null
  signed_at: string | null
  signed_by: string | null
  line_count: number
  too_large: boolean
  lines: CountResultLine[]
}

/** The whole input of a decision: the decision, and the reason when the decision is "no change in the register". */
export interface CountDecisionInput {
  decision: string
  reason_text?: string
}

export const assetCountsApi = {
  list: (params: Record<string, string> = {}) => client.get<CountPage<AssetCountOrder>>(BASE, params),
  get: (id: string) => client.get<AssetCountOrder>(`${BASE}/${id}`),
  create: (body: AssetCountOrderBody) => client.post<AssetCountOrder>(BASE, body),
  update: (id: string, body: AssetCountOrderBody) => client.put<AssetCountOrder>(`${BASE}/${id}`, body),
  issue: (id: string) => client.post<AssetCountOrder>(`${BASE}/${id}/issue`),
  cancel: (id: string) => client.post<AssetCountOrder>(`${BASE}/${id}/cancel`),
  // K7b: the count sheet (REQ-817, REQ-818, REQ-821).
  open: (id: string) => client.post<AssetCountOrder>(`${BASE}/${id}/open`),
  close: (id: string) => client.post<AssetCountOrder>(`${BASE}/${id}/close`),
  markSheetSigned: (id: string, signerEmployeeIds: string[]) =>
    client.post<AssetCountOrder>(`${BASE}/${id}/sheet-signatures`, { signer_employee_ids: signerEmployeeIds }),
  lines: (id: string, params: Record<string, string> = {}) => client.get<CountPage<CountLine>>(`${BASE}/${id}/lines`, params),
  entries: (id: string, params: Record<string, string> = {}) => client.get<CountPage<CountEntry>>(`${BASE}/${id}/entries`, params),
  recordLine: (id: string, lineNo: number, body: CountLineInput) => client.put<CountLine>(`${BASE}/${id}/lines/${lineNo}`, body),
  addSurplus: (id: string, body: CountSurplusInput) => client.post<CountLine>(`${BASE}/${id}/surplus-lines`, body),
  scan: (id: string, text: string) => client.post<CountScanAnswer>(`${BASE}/${id}/scan`, { text }),
  printSheet: (id: string, query: Record<string, string>) => client.getBlob(`${BASE}/${id}/print/sheet`, query),
  // K7c: the count result (REQ-819, K4): the differences, the decision of a line and the signature.
  result: (id: string) => client.get<CountResult>(`${BASE}/${id}/result`),
  decide: (id: string, lineNo: number, body: CountDecisionInput) =>
    client.put<CountResultLine>(`${BASE}/${id}/result/lines/${lineNo}`, body),
  sign: (id: string) => client.post<CountResult>(`${BASE}/${id}/result/sign`),
}
