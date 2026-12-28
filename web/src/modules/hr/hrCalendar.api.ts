/** hrCalendar.api — the working calendar of the HR module (HR slice H9, build row H9-3; design
 *  `docs/bp/hr/h9-working-calendar.md` sections 3 and 5, BP-HR-91): the days of one year with the state of
 *  that year, one day of it, and the take-over of the country default.
 *
 *  The query keys of the calendar live here with the calls: the guard of the design system reads a query key
 *  that a screen writes inline as a defect (`web/tests/guards/forbidlist.ts`, `inline-query-key`), and the
 *  keys of this slice stay with the slice that reads them.
 *
 *  No call sends a tenant identifier (INV-10): the tenant comes from the token. The calendar holds no
 *  personal data (D-277): the rows are dates, kinds and names. */
import { client } from '@/api/client'
import type { PrintFormat, PrintLang } from './hrPrint'

const BASE = '/api/v1/modules/hr/working-calendar'
const seg = (id: string) => encodeURIComponent(id)

/** The four kinds of a day of the platform (a tenant adds none of its own, D4). */
export const CALENDAR_KINDS = ['public_holiday', 'day_off_moved', 'worked_instead', 'short_day'] as const
export type CalendarKind = (typeof CALENDAR_KINDS)[number]

/** One day of the calendar of the year. The rows of the country default carry no id: they are read-only. */
export interface CalendarDay {
  id: string | null
  date: string
  kind: CalendarKind
  name: string
  state: string
  source: string
  pair_id: string | null
  changed_by: string | null
  /** The readable name of the person who changed the day (the server resolves it; the id is never shown). */
  changed_by_name: string | null
  updated_at: string | null
}

/** The days of a year with the state of that year. */
export interface CalendarYear {
  items: CalendarDay[]
  year: number
  source: 'company' | 'country'
  schedule: { hours_per_day: number }
  /** The day of the tenant — the server's date in the tenant's own zone (the day the grid marks). */
  today: string
}

/** The body of a write of a day. `second_date` (with `second_kind`) makes the create a swap: the day that
 *  becomes a day off and the weekend day that is worked instead are written as two linked rows. */
export interface CalendarDayBody {
  date?: string
  kind?: CalendarKind
  name?: string
  second_date?: string
  second_kind?: CalendarKind
}

/** The three fields of a day the change log carries (the date, the kind and the state). The chain
 *  holds no name of the day, so a correction of the name writes a line whose old and new values are
 *  the same (the open point 1 of REQ-956). */
export interface CalendarDayState {
  date?: string
  kind?: string
  state?: string
}

/** One line of the change log of a day: the tenant's own audit chain, read newest first. */
export interface CalendarHistoryLine {
  /** The write the line carries: `hr_calendar_day.created`, `.changed` or `.cancelled`. */
  action: string
  /** The moment of the write (the server's own clock). */
  timestamp: string
  /** The readable name of the person who wrote the line; a write of the system carries none. */
  actor_name: string | null
  /** The old values of the day; the line of a create carries none. */
  before_state: CalendarDayState | null
  /** The new values of the day. */
  after_state: CalendarDayState | null
}

/** The change log of a day. */
export interface CalendarHistoryPage {
  items: CalendarHistoryLine[]
  /** The log holds more lines than this page shows. */
  truncated: boolean
}

export const hrCalendarApi = {
  /** The effective days of the year: the company's own rows after the take-over, the country rows before it. */
  year: (year: number) => client.get<CalendarYear>(BASE, { year: String(year) }),
  /** One day of the calendar of this tenant (404 for an id that is not a day of it, INV-5). */
  day: (id: string) => client.get<CalendarDay>(`${BASE}/${seg(id)}`),
  /** The change log of a day: the lines of the tenant's own audit chain, newest first (REQ-956).
   *  A day of a taken-over year carries no line, so the answer is an empty list; a day that was
   *  deleted is not a day any more, so the answer is the 404 of the day itself. */
  history: (id: string) => client.get<CalendarHistoryPage>(`${BASE}/${seg(id)}/history`),
  /** Writes a day (one row), or the two linked rows of a swap when the body carries `second_date`. */
  create: (body: CalendarDayBody) => client.post<CalendarDay>(BASE, body),
  /** Corrects a day; `second_date` moves the other half of a swap with it. */
  update: (id: string, body: CalendarDayBody) => client.patch<CalendarDay>(`${BASE}/${seg(id)}`, body),
  /** Cancels a day: the row stays, its state becomes cancelled. */
  cancel: (id: string) => client.post<CalendarDay>(`${BASE}/${seg(id)}/cancel`, {}),
  /** Deletes a row of the company's own calendar (both rows of a swap). */
  remove: (id: string) => client.delete<void>(`${BASE}/${seg(id)}`),
  /** The FILLED print of the year (the template hr_working_calendar). */
  print: (year: number, format: PrintFormat, lang: PrintLang) =>
    client.getBlob(`${BASE}/print`, { year: String(year), format, lang }),
  /** The EMPTY print of the year: the layout with no day. */
  printEmpty: (year: number, format: PrintFormat, lang: PrintLang) =>
    client.getBlob(`${BASE}/print-empty`, { year: String(year), format, lang }),
  /** Takes the country default of the year over: the country's rows become the company's own days. */
  takeOver: (year: number) => client.post<{ id: string; year: number; source: string }>(`${BASE}/${year}/take-over`, {}),
}

/** The query keys of the calendar, bound to the tenant like every other tenant-scoped key. */
export const hrCalendarQueryKeys = {
  year: (tenantId: string, year: number) => ['tenant', tenantId, 'hr', 'calendar', year] as const,
  days: (tenantId: string) => ['tenant', tenantId, 'hr', 'calendar-day'] as const,
  day: (tenantId: string, id: string) => ['tenant', tenantId, 'hr', 'calendar-day', id] as const,
  dayHistory: (tenantId: string, id: string) => ['tenant', tenantId, 'hr', 'calendar-day-history', id] as const,
}

/** The refusals of the calendar routes the server names in the problem detail. */
const REFUSALS = [
  'calendar_year_taken',
  'calendar_year_not_taken',
  'calendar_day_cancelled',
  'calendar_day_exists',
  'calendar_day_in_use',
  'calendar_year_empty',
  'calendar_kind_unknown',
  'calendar_name_required',
  'calendar_name_too_long',
  'calendar_transfer_dates_required',
  'calendar_transfer_same_date',
  'field_invalid',
]

/** The message id of a refusal of a calendar route; the code is the problem detail of the server.
 *
 *  The server answers a refusal with `RouterKit.unprocessable/3`: the body carries the constant
 *  `detail: "request refused"` and the CODE in its extension `reason` (`lib/letflow/api/error.ex`
 *  merges the extensions into the top level of the body). The client keeps the whole problem body in
 *  `details` (`web/src/api/client.ts`), so the code is `details.reason` — the shape of the employee
 *  screen, `web/src/modules/hr/hrEmployees.api.ts::hrRefusalId/1`.
 *
 *  A caller without the HR permission gets the 403 of the request edge; the codes of the server name the
 *  rest, and an unnamed refusal falls back to the generic sentence. */
export function calendarRefusalId(err: unknown): string {
  const e = err as { status?: number; details?: { reason?: unknown } } | null | undefined
  if (e?.status === 403) return 'hr.calendar.refusal.forbidden'
  const reason = e?.details?.reason
  return typeof reason === 'string' && REFUSALS.includes(reason)
    ? `hr.calendar.refusal.${reason}`
    : 'hr.calendar.refusal.failed'
}
