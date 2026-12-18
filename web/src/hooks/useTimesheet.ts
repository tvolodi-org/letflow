/** useTimesheet — the query hooks of the month timesheet screen (HR slice H6, build row H6-4; design
 *  docs/bp/hr/h6-timesheet.md section 4.1). Server: `Letflow.Modules.Hr.Router`, every route guarded by
 *  `:HrAccess` (the Chief HR Officer permission).
 *
 *  Placed under `web/src/hooks/` (not beside the page in `web/src/modules/hr/`) so it falls under
 *  `tests/guards/forbidlist.ts`'s `missing-query-state-boundary` exemption for custom hooks: a hook
 *  file that calls `useQuery(` outside `web/src/hooks/` fails the source scan. Every other custom hook
 *  of the SPA lives here and the page still holds the screen itself.
 *
 *  Every write reads the month again: an open month is derived at every read, so the sheet the officer
 *  sees after a correction is the server's own answer, never a guess of the screen. */
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import {
  timesheetsApi,
  type TimesheetCorrection,
} from '@/api/timesheets'

/** The two keys of a month that the hooks read and invalidate. */
export interface TimesheetKeys {
  timesheet: (year: number, month: number) => readonly unknown[]
  timesheetHistory: (year: number, month: number) => readonly unknown[]
}

/** The sheet of one month. `keys` are the HR module's query keys (`useHrQueryKeys()`): the page passes them in. */
export function useTimesheetSheet(keys: TimesheetKeys, year: number, month: number) {
  return useQuery({
    queryKey: keys.timesheet(year, month),
    queryFn: () => timesheetsApi.sheet(year, month),
    retry: false,
  })
}

/** The history of one month (the close, the reopen and the corrections). Read only when the tab is open. */
export function useTimesheetHistory(keys: TimesheetKeys, year: number, month: number, enabled: boolean) {
  return useQuery({
    queryKey: keys.timesheetHistory(year, month),
    queryFn: () => timesheetsApi.history(year, month),
    enabled,
    retry: false,
  })
}

/** The writes of the screen: correct a cell, remove a correction, close the month, reopen it. */
export function useTimesheetActions(keys: TimesheetKeys, year: number, month: number) {
  const qc = useQueryClient()
  const again = () => {
    void qc.invalidateQueries({ queryKey: keys.timesheet(year, month) })
    void qc.invalidateQueries({ queryKey: keys.timesheetHistory(year, month) })
  }

  const correct = useMutation({
    mutationFn: (body: TimesheetCorrection) => timesheetsApi.correct(year, month, body),
    onSuccess: again,
  })
  const uncorrect = useMutation({
    mutationFn: (id: string) => timesheetsApi.uncorrect(year, month, id),
    onSuccess: again,
  })
  const close = useMutation({
    mutationFn: () => timesheetsApi.close(year, month),
    onSuccess: again,
  })
  const reopen = useMutation({
    mutationFn: (reason: string) => timesheetsApi.reopen(year, month, reason),
    onSuccess: again,
  })

  return { correct, uncorrect, close, reopen }
}
