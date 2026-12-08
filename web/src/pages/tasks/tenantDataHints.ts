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

/** T-4268: the refusal of the form the server answers (422 `tenant_data_refused`: a field name and a closed code), as the
 *  sentence in the UI language and the field it belongs to; `undefined` for any other error. */
export function tenantDataRefusal(err: unknown, m: TaskMessages): { field: string; text: string } | undefined {
  const d = (err as { details?: Record<string, unknown> } | null)?.details
  if (!d || d['error'] !== 'tenant_data_refused') return undefined
  const field = d['field']
  const raw = (m.tenantDataRefusals as Record<string, string>)[String(d['code'])]
  const list = Array.isArray(d['suffixes']) ? (d['suffixes'] as unknown[]).filter((x): x is string => typeof x === 'string') : []
  const text = raw?.replace('{suffixes}', list.map((x) => '.' + x.replace(/^\./, '')).join(m.tenantDataOr))
  return typeof field === 'string' && text ? { field, text } : undefined
}
