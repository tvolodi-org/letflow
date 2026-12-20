/** T-4821 (tenant-defined roles 3/3, owner decision 15 Dec 2026) — the tenant's custom roles:
 *  `/api/v1/tenant/custom-roles` (`lib/letflow/routers/tenant_custom_roles.ex`). A custom role is a name plus a
 *  whole list of permissions taken from the closed `grantable` list; a PUT replaces the list. A refusal carries the
 *  code in the problem body `detail` (`name_in_use`, `custom_role_in_use`, `permission_not_grantable`, ...). */
import { client } from './client'

export interface CustomRole {
  name: string
  permissions: string[]
  bound_groups: number
}

export interface GrantablePermission {
  id: string
  module: string
}

const base = '/api/v1/tenant/custom-roles'

export const customRolesApi = {
  list: () => client.get<{ roles: CustomRole[] }>(base),
  grantable: () => client.get<{ grantable: GrantablePermission[] }>(`${base}/grantable`),
  create: (name: string, permissions: string[]) => client.post<CustomRole>(base, { name, permissions }),
  update: (name: string, permissions: string[]) =>
    client.put<CustomRole>(`${base}/${encodeURIComponent(name)}`, { permissions }),
  remove: (name: string, unbind: boolean) =>
    client.delete<CustomRole>(`${base}/${encodeURIComponent(name)}${unbind ? '?unbind=true' : ''}`),
}
