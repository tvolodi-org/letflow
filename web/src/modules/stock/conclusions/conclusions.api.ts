/** conclusions.api — BP-STOCK-57 slice S4. Reads of the import and export conclusion register
 *  (`lib/letflow/modules/stock/conclusion_reads.ex`). No call sends a tenant identifier. */
import { client } from '@/api/client'

const BASE = '/api/v1/modules/stock/conclusions'
export const PAGE_SIZE = 50

export interface ConclusionHeader {
  id: string
  number: string
  conclusion_date: string
  name: string
  kind: string
  tnved_code: string
  valid_from: string
  valid_to: string
  issued_by?: string | null
  note?: string | null
  state: string
  cancelled_at?: string | null
  cancel_reason?: string | null
  validity: string | null
}
export type ConclusionRow = ConclusionHeader & { item_count: number }
export interface ConclusionItem {
  id: string
  code: string | null
  name: string | null
  unit: string | null
  active: boolean
}
export type ConclusionView = ConclusionHeader & { items: ConclusionItem[] }

/** An empty value means the server's default, so it is not sent. */
export type ConclusionQuery = Record<'kind' | 'state' | 'validity' | 'item' | 'search' | 'sort' | 'dir', string>

export const conclusionsApi = {
  list: (query: ConclusionQuery, page: number) => {
    const set = Object.entries(query).filter(([, value]) => value !== '')
    return client.get<{ rows: ConclusionRow[]; total: number }>(BASE, {
      ...Object.fromEntries(set),
      page: String(page),
      limit: String(PAGE_SIZE),
    })
  },
  get: (id: string) => client.get<ConclusionView>(`${BASE}/${encodeURIComponent(id)}`),
}
