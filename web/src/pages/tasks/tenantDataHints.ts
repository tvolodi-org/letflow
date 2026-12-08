/** One-line hints under the fields of the tenant-creation form (process platform.register_tenant,
 *  user task `tenant_data`), the texts live in the task message catalog (taskMessages.ts). The form is generic (rendered from the task's
 *  form_schema), so the hints live here, keyed by field name: no definition change. Facts are from
 *  Letflow.Identity.Tenant (tenant_types/0 = test, production; @reserved_slugs). */
import type { TaskMessages } from './taskMessages'

export const TENANT_DATA_NODE_ID = 'tenant_data'

export const TENANT_DATA_FIELDS = ['slug', 'name', 'hostname', 'realm_id', 'admin_email', 'tenant_type', 'language'] as const

export function tenantDataHint(nodeId: string | undefined, field: string, m: TaskMessages): string | undefined {
  if (nodeId !== TENANT_DATA_NODE_ID) return undefined
  return (m.tenantDataHints as Record<string, string>)[field]
}
