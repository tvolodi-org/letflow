/** useTimeCodes — the query hooks of the Time codes settings screen (HR slice 5, build row B3; design
 *  docs/bp/hr/codes-table.md section 5). Server: GET /api/v1/time-codes, PUT and DELETE /api/v1/time-codes/:kind
 *  (`Letflow.Routers.TimeCodes`, permission TimeCodesManage).
 *
 *  Placed under `web/src/hooks/` (not beside the page in `web/src/pages/admin/time-codes/`, where the design's
 *  file sketch puts it) so it falls under `tests/guards/forbidlist.ts`'s `missing-query-state-boundary`
 *  exemption for custom hooks ("Custom hooks return query results for callers to wrap" — the guard's own
 *  rationale comment): a hook file that calls `useQuery(` outside `web/src/hooks/` fails the source scan. Every
 *  other custom hook of the SPA lives here, and the page still holds the screen itself under
 *  `web/src/pages/admin/time-codes/`.
 */
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { timeCodesApi, type TimeCodeBody } from '@/api/timeCodes'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'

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
