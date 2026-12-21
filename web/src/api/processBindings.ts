/** Process binding B8 (T-4881) — client of `Letflow.Routers.ProcessBindings` (permission ProcessBindingsManage).
 *  GET lists the bound keys; PUT binds a tenant copy to a standard key; DELETE goes back to the standard. */
import { client } from './client'

export interface ProcessBinding {
  standard_key: string
  definition_id: string
  based_on_key: string
  based_on_version: number
  changed_by: string
  changed_at: string
  reason: string
}

export interface ProcessBindingsReply {
  items: ProcessBinding[]
}

export interface ProcessBindingBody {
  definition_id: string
  reason: string
  based_on_version: number
}

export const processBindingsApi = {
  list: () => client.get<ProcessBindingsReply>('/api/v1/process-bindings'),
  bind: (standardKey: string, body: ProcessBindingBody) =>
    client.put<ProcessBinding>(`/api/v1/process-bindings/${encodeURIComponent(standardKey)}`, body),
  unbind: (standardKey: string) =>
    client.delete<ProcessBinding>(`/api/v1/process-bindings/${encodeURIComponent(standardKey)}`),
}
