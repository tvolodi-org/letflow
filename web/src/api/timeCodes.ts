/** Time codes API client — HR slice 5, build row B3 (design docs/bp/hr/codes-table.md section 5).
 *  GET /api/v1/time-codes lists every system kind of time; PUT and DELETE /api/v1/time-codes/:kind write one row
 *  (`Letflow.Routers.TimeCodes`, permission TimeCodesManage). No call sends a tenant identifier: the server reads
 *  the tenant from the session, so the table of one tenant can never reach another (INV-10). The table is
 *  configuration, not personal data: nothing is masked (D-277). */
import { client } from './client'

/** One row of the tenant's table: every system kind of time with the code of this tenant. */
export interface TimeCodeItem {
  kind: string
  /** `null` = no code; the word "hours" writes the number of hours instead of a code. */
  code: string | null
  legend: string | null
  counts_as_worked: boolean
  in_totals: boolean
  /** `default` = the country default, `tenant` = the row the company set. */
  source: 'default' | 'tenant'
}

/** The body of a save. A key left out keeps the effective value (the server merges them). */
export interface TimeCodeBody {
  code?: string | null
  legend?: string | null
  counts_as_worked?: boolean
  in_totals?: boolean
}

export const timeCodesApi = {
  list: () => client.get<{ items: TimeCodeItem[] }>('/api/v1/time-codes'),
  put: (kind: string, body: TimeCodeBody) =>
    client.put<TimeCodeItem>(`/api/v1/time-codes/${encodeURIComponent(kind)}`, body),
  reset: (kind: string) => client.delete<TimeCodeItem>(`/api/v1/time-codes/${encodeURIComponent(kind)}`),
}
