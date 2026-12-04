/** BP-DESIGNER-19 — integration mappings API client (`Letflow.Routers.IntegrationMappings`, IntegrationMappingsManage). */
import { client } from './client'

export type MappingDirection = 'outbound' | 'inbound'

/** One rule: `to` is the target path; exactly one of `from` (source path) or `const` is set. */
export interface MappingRule {
  to: string
  from?: string
  const?: string | number | boolean | null
  required?: boolean
}

export interface IntegrationMapping {
  id: string
  name: string
  direction: MappingDirection
  rules: MappingRule[]
  updated_at: string
}

export interface IntegrationMappingBody {
  name: string
  direction: MappingDirection
  rules: MappingRule[]
}

const BASE = '/api/v1/integration-mappings'

export const integrationMappingsApi = {
  list: () => client.get<{ items: IntegrationMapping[] }>(BASE),
  create: (body: IntegrationMappingBody) => client.post<IntegrationMapping>(BASE, body),
  update: (id: string, body: IntegrationMappingBody) =>
    client.put<IntegrationMapping>(`${BASE}/${encodeURIComponent(id)}`, body),
  remove: (id: string) => client.delete<void>(`${BASE}/${encodeURIComponent(id)}`),
}
