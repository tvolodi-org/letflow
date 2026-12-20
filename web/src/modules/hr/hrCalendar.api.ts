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
  updated_at: string | null
}

/** The days of a year with the state of that year. */
export interface CalendarYear {
  items: CalendarDay[]
  year: number
  source: 'company' | 'country'
  schedule: { hours_per_day: number }
}

export const hrCalendarApi = {
  /** The effective days of the year: the company's own rows after the take-over, the country rows before it. */
  year: (year: number) => client.get<CalendarYear>(BASE, { year: String(year) }),
  /** One day of the calendar of this tenant (404 for an id that is not a day of it, INV-5). */
  day: (id: string) => client.get<CalendarDay>(`${BASE}/${seg(id)}`),
  /** Takes the country default of the year over: the country's rows become the company's own days. */
  takeOver: (year: number) => client.post<{ id: string; year: number; source: string }>(`${BASE}/${year}/take-over`, {}),
}

/** The query keys of the calendar, bound to the tenant like every other tenant-scoped key. */
export const hrCalendarQueryKeys = {
  year: (tenantId: string, year: number) => ['tenant', tenantId, 'hr', 'calendar', year] as const,
  day: (tenantId: string, id: string) => ['tenant', tenantId, 'hr', 'calendar-day', id] as const,
}

/** The refusals of the calendar routes the server names in the problem detail. */
const REFUSALS = ['calendar_year_taken', 'calendar_year_not_taken', 'calendar_day_cancelled', 'calendar_day_exists']

/** The message id of a refusal of a calendar route; the code is the problem detail of the server.
 *
 *  A caller without the HR permission gets the 403 of the request edge; the codes of the server name the
 *  rest, and an unnamed refusal falls back to the generic sentence (the shape of the employee screen,
 *  `web/src/modules/hr/hrEmployees.api.ts::hrRefusalId/1`). */
export function calendarRefusalId(err: unknown): string {
  const e = err as { status?: number; details?: { detail?: unknown } } | null | undefined
  if (e?.status === 403) return 'hr.calendar.refusal.forbidden'
  const detail = e?.details?.detail
  return typeof detail === 'string' && REFUSALS.includes(detail)
    ? `hr.calendar.refusal.${detail}`
    : 'hr.calendar.refusal.failed'
}
