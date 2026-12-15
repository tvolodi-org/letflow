/** T-4555 (owner D-276 point 1, 14 Dec 2026) — the per-tenant, per-ROLE permission overlay:
 *  `GET` / `PUT /api/v1/tenant/role-grants` (`lib/letflow/routers/tenant_role_grants.ex`).
 *  The PUT replaces the whole list of ONE role; send the full list wanted. The role is the closed
 *  set of grantable roles of `Authorization.grantable/0`; a permission outside the closed set is 422. */
import { client } from './client'

export interface RoleGrants {
  roles: Record<string, string[]>
  grantable: Record<string, string[]>
}

export const roleGrantsApi = {
  get: () => client.get<RoleGrants>('/api/v1/tenant/role-grants'),
  putRole: (role: string, permissions: string[]) =>
    client.put<RoleGrants>('/api/v1/tenant/role-grants', { role, permissions }),
}
