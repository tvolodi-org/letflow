/** timesheets.api — the calls of the month timesheet screen (HR slice H6, build row H6-4; design
 *  docs/bp/hr/h6-timesheet.md section 4.1; BP-PLATFORM-60). Server: `Letflow.Modules.Hr.Router`, every
 *  route guarded by `:HrAccess` (the Chief HR Officer permission; the tenant administrator may grant
 *  it, D-276). No call sends a tenant identifier: the server reads the tenant from the session, so the
 *  sheet of one tenant can never reach another (INV-10).
 *
 *  The hours of the sheet are Decimals: the server sends them as text ("8", "7.5"), so a number never
 *  loses its last decimal. Nothing here is masked (D-277: masking and encryption are postponed). */
import { client } from '@/api/client'

const BASE = '/api/v1/modules/hr/timesheets'

/** One cell of the grid: one employee, one day. `kind` is the kind of time, `code` how the tenant
 *  writes it ("Б", "О", "hours"); a conflict shows both kinds of the day. */
export interface TimesheetCell {
  date: string
  kind: string | null
  kinds: string[]
  hours: string | null
  code: string | null
  source: 'correction' | 'order' | 'calendar'
  conflict: boolean
  extra: { kind: string; hours: string }[]
  /** The id of the correction of this cell (the "Back to computed" action needs it). */
  correction_id?: string | null
}

/** One employee of the month: the card, the org employee behind it and the totals of the row. */
export interface TimesheetRow {
  card_id: string
  full_name: string
  personnel_number: string | null
  position_id: string | null
  cells: TimesheetCell[]
  totals: { days: number; hours: string; counts: Record<string, number> }
}

/** The sheet of one month: the norm, the rows, the legend of the codes used and the warnings. */
export interface TimesheetSheet {
  year: number
  month: number
  state: 'open' | 'closed'
  country: string
  norm: { working_days: number; hours: string }
  rows: TimesheetRow[]
  legend: { kind: string; code: string; legend: string | null }[]
  /** The kinds of time a correction may carry hours for; the server refuses hours for any other. */
  hour_kinds: string[]
  warnings: {
    conflicts: { card_id: string; date: string }[]
    kinds_without_code: string[]
    calendar_missing: boolean
  }
  month_id: string
}

/** One line of the history of the month: a close, a reopen or a correction. */
export interface TimesheetHistoryLine {
  event: 'close' | 'reopen' | 'correction' | 'correction_removed'
  actor_id: string
  /** The person's name; null for a system write or a user that no longer exists. */
  actor_display_name?: string | null
  at: string
  reason?: string
  card_id?: string
  date?: string
  old?: { kind?: string; hours?: string; reason?: string } | null
  new?: { kind?: string; hours?: string; reason?: string } | null
}

/** The body of a correction of one cell. The reason is required by the server. */
export interface TimesheetCorrection {
  card_id: string
  date: string
  kind: string
  hours?: string | number | null
  reason: string
}

export const timesheetsApi = {
  sheet: (year: number, month: number) => client.get<TimesheetSheet>(`${BASE}/${year}/${month}`),
  history: (year: number, month: number) =>
    client.get<{ items: TimesheetHistoryLine[] }>(`${BASE}/${year}/${month}/history`),
  /** The sheet of the month as a printed form (server: BP-PLATFORM-60, build row H6-5). */
  print: (year: number, month: number, format: 'pdf' | 'docx', lang: 'ru' | 'kk') =>
    client.getBlob(`${BASE}/${year}/${month}/print`, { format, lang }),
  /** The same form with the employees of the month and empty cells, to be filled by hand. */
  printEmpty: (year: number, month: number, format: 'pdf' | 'docx', lang: 'ru' | 'kk') =>
    client.getBlob(`${BASE}/print-empty`, { year, month, format, lang }),
  /** Saves the correction of one cell; a second correction of the same cell replaces the first. */
  correct: (year: number, month: number, body: TimesheetCorrection) =>
    client.post<{ id: string }>(`${BASE}/${year}/${month}/corrections`, body),
  /** Removes the correction of one cell: the cell is computed again. */
  uncorrect: (year: number, month: number, id: string) =>
    client.delete<void>(`${BASE}/${year}/${month}/corrections/${encodeURIComponent(id)}`),
  /** Closes the month: the sheet is frozen with the codes snapshot. */
  close: (year: number, month: number) => client.post<TimesheetSheet>(`${BASE}/${year}/${month}/close`, {}),
  /** Reopens a closed month; the reason stays in its history. */
  reopen: (year: number, month: number, reason: string) =>
    client.post<TimesheetSheet>(`${BASE}/${year}/${month}/reopen`, { reason }),
}
