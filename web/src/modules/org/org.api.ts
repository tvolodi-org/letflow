/** org.api — GH 3609 / REQ-669. Calls of the org module routes (REQ-665). Each write carries the idempotency key
 *  in the body and exactly the keys the route accepts; no call sends a tenant identifier. */
import { client } from '@/api/client'
import type { EntityQueryFilterClause, EntityRecord } from '@/types/api'

const BASE = '/api/v1/modules/org'

export const DELETED_FALSE: EntityQueryFilterClause = { field: 'deleted', op: 'eq', value: false }
export const ACTIVE_TRUE: EntityQueryFilterClause = { field: 'active', op: 'eq', value: true }

/** The requisites of the company that a labour contract prints (T-5357). An empty value clears the field. */
export interface LegalRequisites {
  name_kk?: string
  name_ru?: string
  country?: string
  post_code?: string
  legal_address?: string
  legal_address_kk?: string
  legal_address_ru?: string
  contract_place_kk?: string
  contract_place_ru?: string
  bank_name?: string
  bank_bik?: string
  bank_account?: string
  contact_email?: string
}
export interface LegalEntityCreate extends LegalRequisites { code: string; name: string; bin: string }
export interface LegalEntityUpdate extends LegalRequisites { name: string; bin: string }
export interface SiteCreate { code: string; name: string; legal_entity_id: string }
export interface SiteUpdate { name: string; legal_entity_id: string }
/** `parent` is the parent unit's id; absent for a root. */
export interface UnitCreate { code: string; name: string; legal_entity_id: string; site_id: string; parent?: string }
export interface UnitUpdate { name: string; legal_entity_id: string; site_id: string }
/** Optional keys are left out, never sent empty. */
/** The names a printed document uses and the material liability mark (T-5367). An empty name clears it. */
export interface PositionExtras { name_kk?: string; name_ru?: string; materially_liable?: boolean }
export interface PositionCreate extends PositionExtras { code: string; name: string; org_unit_id: string }
export interface PositionUpdate extends PositionExtras { name: string }
export interface EmployeeCreate { code: string; full_name: string; org_unit_id: string; position_id?: string; user_id?: string }
/** `user_id: null` removes the link. */
export interface EmployeeUpdate { full_name: string; user_id: string | null }
/** Both keys are required by the route; `position_id: null` means no position. */
export interface EmployeeTransfer { org_unit_id: string; position_id: string | null }

const seg = (id: string) => encodeURIComponent(id)

export const orgApi = {
  createLegalEntity: (b: LegalEntityCreate, key: string) =>
    client.post<EntityRecord>(`${BASE}/legal-entities`, { ...b, idempotency_key: key }),
  updateLegalEntity: (id: string, b: LegalEntityUpdate, key: string) =>
    client.patch<EntityRecord>(`${BASE}/legal-entities/${seg(id)}`, { ...b, idempotency_key: key }),
  retireLegalEntity: (id: string, key: string) =>
    client.post<EntityRecord>(`${BASE}/legal-entities/${seg(id)}/retire`, { idempotency_key: key }),
  createSite: (b: SiteCreate, key: string) => client.post<EntityRecord>(`${BASE}/sites`, { ...b, idempotency_key: key }),
  updateSite: (id: string, b: SiteUpdate, key: string) =>
    client.patch<EntityRecord>(`${BASE}/sites/${seg(id)}`, { ...b, idempotency_key: key }),
  retireSite: (id: string, key: string) =>
    client.post<EntityRecord>(`${BASE}/sites/${seg(id)}/retire`, { idempotency_key: key }),
  createUnit: (b: UnitCreate, key: string) => client.post<EntityRecord>(`${BASE}/units`, { ...b, idempotency_key: key }),
  updateUnit: (id: string, b: UnitUpdate, key: string) =>
    client.patch<EntityRecord>(`${BASE}/units/${seg(id)}`, { ...b, idempotency_key: key }),
  moveUnit: (id: string, parentId: string | null, key: string) =>
    client.post<EntityRecord>(`${BASE}/units/${seg(id)}/move`, { parent_id: parentId, idempotency_key: key }),
  retireUnit: (id: string, key: string) =>
    client.post<EntityRecord>(`${BASE}/units/${seg(id)}/retire`, { idempotency_key: key }),
  createPosition: (b: PositionCreate, key: string) =>
    client.post<EntityRecord>(`${BASE}/positions`, { ...b, idempotency_key: key }),
  updatePosition: (id: string, b: PositionUpdate, key: string) =>
    client.patch<EntityRecord>(`${BASE}/positions/${seg(id)}`, { ...b, idempotency_key: key }),
  retirePosition: (id: string, key: string) =>
    client.post<EntityRecord>(`${BASE}/positions/${seg(id)}/retire`, { idempotency_key: key }),
  createEmployee: (b: EmployeeCreate, key: string) =>
    client.post<EntityRecord>(`${BASE}/employees`, { ...b, idempotency_key: key }),
  updateEmployee: (id: string, b: EmployeeUpdate, key: string) =>
    client.patch<EntityRecord>(`${BASE}/employees/${seg(id)}`, { ...b, idempotency_key: key }),
  transferEmployee: (id: string, b: EmployeeTransfer, key: string) =>
    client.post<EntityRecord>(`${BASE}/employees/${seg(id)}/transfer`, { ...b, idempotency_key: key }),
  retireEmployee: (id: string, key: string) =>
    client.post<EntityRecord>(`${BASE}/employees/${seg(id)}/retire`, { idempotency_key: key }),
}

export { fetchAllRecords } from '@/lib/entities/fetchAllRecords'
