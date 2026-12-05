/** T-3813 — number sequence definitions API client (`Letflow.Routers.NumberSequences`, permission
 *  NumberSequencesManage). GET /api/v1/number-sequences lists; POST creates (insert-only: no edit, no delete). */
import { client } from './client'

export type NumberSequencePeriod = 'year' | 'none'

export interface NumberSequenceDefinition {
  id: string
  key: string
  entity_type: string
  prefix: string
  padding: number
  period: NumberSequencePeriod
  inserted_at: string
}

export interface NumberSequenceBody {
  key: string
  entity_type: string
  prefix: string
  padding: number
  period: NumberSequencePeriod
}

export const numberSequencesApi = {
  list: () => client.get<{ items: NumberSequenceDefinition[] }>('/api/v1/number-sequences'),
  create: (body: NumberSequenceBody) => client.post<NumberSequenceDefinition>('/api/v1/number-sequences', body),
}
