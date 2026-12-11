/** useTimeCodes — the calls of the Time codes settings screen (HR slice 5, build row B3; design
 *  docs/bp/hr/codes-table.md section 5) and the query hooks of the screen. Server: GET /api/v1/time-codes,
 *  PUT and DELETE /api/v1/time-codes/:kind (`Letflow.Routers.TimeCodes`, permission TimeCodesManage). No call
 *  sends a tenant identifier: the server reads the tenant from the session, so the table of one tenant can
 *  never reach another (INV-10). The table is configuration, not personal data: nothing is masked (D-277). */
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { client } from '@/api/client'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'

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

export function useTimeCodesList() {
  const keys = useTenantScopedQueryKeys()
  return useQuery({ queryKey: keys.timeCodes.list(), queryFn: () => timeCodesApi.list() })
}

/** Saves one row; the table is read again so the row shows the effective value of the server. */
export function useSaveTimeCode() {
  const keys = useTenantScopedQueryKeys()
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (input: { kind: string; body: TimeCodeBody }) => timeCodesApi.put(input.kind, input.body),
    onSettled: () => qc.invalidateQueries({ queryKey: keys.timeCodes.all() }),
  })
}

/** Puts one row back to the country default (the server removes the stored row). */
export function useResetTimeCode() {
  const keys = useTenantScopedQueryKeys()
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (kind: string) => timeCodesApi.reset(kind),
    onSettled: () => qc.invalidateQueries({ queryKey: keys.timeCodes.all() }),
  })
}
