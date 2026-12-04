/** BP-DESIGNER-20 — scheduled jobs API client (`Letflow.Routers.ScheduledJobs`, permission ScheduledJobsManage).
 *  While the platform flag is off every route answers 404 (the screen shows "off"). */
import { client } from './client'

export interface ScheduledJob {
  id: string
  key: string
  title: string
  definition_name: string
  variables: Record<string, unknown>
  scope_node_id: string | null
  interval_minutes: number
  anchor_at: string
  enabled: boolean
  next_run_at: string | null
  last_run_at: string | null
  last_outcome: string | null
  consecutive_failures: number
  updated_at?: string
}

export interface ScheduledJobCreate {
  key: string
  title: string
  definition_name: string
  interval_minutes: number
  /** UTC instant, ISO 8601. */
  anchor_at: string
  variables?: Record<string, unknown>
}

export type ScheduledJobEdit = Partial<Pick<ScheduledJobCreate, 'title' | 'interval_minutes' | 'anchor_at' | 'variables'>>

const BASE = '/api/v1/scheduled-jobs'

export const scheduledJobsApi = {
  list: () => client.get<{ items: ScheduledJob[] }>(BASE),
  create: (body: ScheduledJobCreate) => client.post<ScheduledJob>(BASE, body),
  update: (id: string, body: ScheduledJobEdit) => client.patch<ScheduledJob>(`${BASE}/${encodeURIComponent(id)}`, body),
  setEnabled: (id: string, enabled: boolean) =>
    client.post<ScheduledJob>(`${BASE}/${encodeURIComponent(id)}/${enabled ? 'enable' : 'disable'}`),
}
