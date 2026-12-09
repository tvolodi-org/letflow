/** lowStock.api — BP-STOCK-56 part 2 (NEW-STK-01b, D-269). Calls of the minimum routes (part 1, `minimums.ex`).
 *  No call sends a tenant identifier. */
import { client } from '@/api/client'

const BASE = '/api/v1/modules/stock/minimums'

export interface MinimumRow {
  id: string
  sku: string
  item_code: string | null
  item_name: string | null
  location: string
  location_code: string | null
  location_name: string | null
  minimum: string
  on_hand: string
  shortfall: string
  below: boolean
  updated_at: string | null
}
export interface MinimumsBody {
  rows: MinimumRow[]
  cutoff_seq?: number | null
  count?: number
}
export interface MinimumPutBody {
  sku: string
  location: string
  minimum: string
}

export const lowStockApi = {
  list: (belowOnly: boolean) => client.get<MinimumsBody>(BASE, belowOnly ? { below: 'true' } : undefined),
  /** The answer is the stored pair; it carries no on_hand, shortfall or below (the server drops them on a write). */
  put: (body: MinimumPutBody) => client.put<Pick<MinimumRow, 'id'> & Partial<MinimumRow>>(BASE, body),
  remove: (id: string) => client.delete<unknown>(`${BASE}/${id}`),
}
