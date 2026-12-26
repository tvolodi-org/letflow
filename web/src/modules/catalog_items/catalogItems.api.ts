/** catalogItems.api — GH 3605 / REQ-673. Calls of the catalog_items module routes (REQ-668).
 *  Each write carries the idempotency key in the body and exactly the keys the route accepts;
 *  no call sends a tenant identifier. */
import { client } from '@/api/client'
import type { EntityQueryFilterClause } from '@/types/api'

const BASE = '/api/v1/modules/catalog_items'

export const DELETED_FALSE: EntityQueryFilterClause = { field: 'deleted', op: 'eq', value: false }

export interface CreateLotBody {
  item_id: string
  code: string
  producer?: string
  mark?: string
  expiry_date?: string
}

/** The keys `POST /items` accepts (REQ-962). The three decimals travel as TEXT: the definition refuses a float. */
export interface CreateItemBody {
  code: string
  name: string
  base_uom_id: string
  kind: string
  tracking_policy?: string
  default_location_id?: string
  density_kg_per_l?: string
  net_mass_kg?: string
  net_volume_l?: string
}

export interface EditLotBody {
  producer: string | null
  mark: string | null
  expiry_date: string | null
}

const seg = (id: string) => encodeURIComponent(id)

export const catalogItemsApi = {
  createItem: (body: CreateItemBody, key: string) =>
    client.post<unknown>(`${BASE}/items`, { ...body, idempotency_key: key }),
  createLot: (body: CreateLotBody, key: string) =>
    client.post<unknown>(`${BASE}/lots`, { ...body, idempotency_key: key }),
  updateLot: (id: string, body: EditLotBody, key: string) =>
    client.patch<unknown>(`${BASE}/lots/${seg(id)}`, { ...body, idempotency_key: key }),
  retireLot: (id: string, key: string) =>
    client.post<unknown>(`${BASE}/lots/${seg(id)}/retire`, { idempotency_key: key }),
}

export { fetchAllRecords } from '@/lib/entities/fetchAllRecords'
