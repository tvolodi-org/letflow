import { client } from './client'

export interface Tenant {
  slug: string
  tenant_id?: string
  display_name: string
  idp_realm_id: string | null
  hostname?: string
  redirect_uris?: string[]
  // GET /api/v1/tenants sends lowercase status and `inserted_at` (tenant_map/1).
  status: 'active' | 'inactive' | 'ACTIVE' | 'INACTIVE'
  inserted_at?: string
  updated_at?: string
  created_at?: string
  tenant_type: 'production' | 'test'
}

// The columns GET /api/v1/tenants can sort by (SR-12, T-4477): the name the query parameter carries.
export const TENANT_SORT_COLUMNS = ['display_name', 'slug', 'idp_realm', 'status', 'created'] as const
export type TenantSortColumn = (typeof TENANT_SORT_COLUMNS)[number]

/** The status the list can be filtered by; `undefined` means every status. */
export type TenantStatusFilter = 'active' | 'inactive'

export interface TenantListFilters {
  search?: string
  cursor?: string
  page_size?: number
  status?: TenantStatusFilter
  sort?: TenantSortColumn
  direction?: 'asc' | 'desc'
}

// Real backend envelope: lib/letflow/api/pagination.ex's Page struct
// (`@derive {Jason.Encoder, only: [:items, :next_cursor, :count]}`) via
// lib/letflow/routers/tenants.ex's handle_list/1. There has never been a
// `total`/`limit`/`offset` field on this endpoint's response body — see
// lib/letflow/design/iss0711-tenant-count-field-mismatch.md.
export interface TenantListResponse {
  items: Tenant[]
  next_cursor: string | null
  count: number // length(items) for the CURRENT PAGE ONLY — never a cross-page total.
  /**
   * What the server actually applied (SR-12): the status filter, the sort column and the direction.
   * Every field is null when the request named none of them. The listing answers the ORDER of the
   * server, so the screen never sorts the rows itself.
   */
  applied?: {
    status: TenantStatusFilter | null
    sort: TenantSortColumn | null
    direction: 'asc' | 'desc' | null
  }
}

export const tenantsApi = {
  list: (params?: TenantListFilters) =>
    client.get<TenantListResponse>('/api/v1/tenants', params as Record<string, unknown>),

  getBySlug: (slug: string) =>
    client.get<Tenant>(`/api/v1/tenants/${slug}`),

  patch: (slug: string, body: Partial<{ display_name: string; hostname: string; redirect_uris: string[] }>) =>
    client.patch<Tenant>(`/api/v1/tenants/${slug}`, body),

  deactivate: (slug: string) =>
    client.post<Tenant>(`/api/v1/tenants/${slug}/deactivate`, {}),

  reactivate: (slug: string) =>
    client.post<Tenant>(`/api/v1/tenants/${slug}/reactivate`, {}),
}
