/** format — the ONE place a shown date or time is written (REQ-285; platform design rule 27).
 *
 *  One format per UI language, in lists, cards, forms, messages and history: `DD-MM-YYYY` in ru, kk and uz,
 *  `YYYY-MM-DD` in en; with a time `HH:mm` (24 hours; seconds only when asked, for a technical log). A date without
 *  a time is never moved through a time zone; an instant is shown in the zone of the company. A screen calls these
 *  functions and writes no format of its own (`src/__tests__/noRawDateShown.test.ts` checks the raw values).
 */

import { getUiLocale } from './uiLocaleStore'

/** The zone a time is shown in when the caller names none: the zone of the company. */
export const COMPANY_TIME_ZONE = 'Asia/Almaty'

/** Languages whose dates are shown `DD-MM-YYYY` (date-time `DD-MM-YYYY HH:mm`), owner rule of 2026-11-05.
 *  `uz` is honoured when passed as `locale`; it is not a switcher language (`UI_LOCALES` is unchanged). */
export const DDMMYYYY_LANGS: readonly string[] = ['ru', 'kk', 'uz']

/** True when `locale` (default: the UI language, read now) uses the `DD-MM-YYYY` family. */
export function usesDayFirstDashes(locale?: string): boolean {
  const base = (locale ?? getUiLocale()).split('-')[0].toLowerCase()
  return DDMMYYYY_LANGS.includes(base)
}

type Parts = { year: string; month: string; day: string; hour: string; minute: string; second: string }

const DATE_ONLY = /^(\d{4})-(\d{2})-(\d{2})$/
/** The date as the print data of the server writes it (`DD.MM.YYYY`): `new Date` would read it month first. */
const PRINT_DATE = /^(\d{2})\.(\d{2})\.(\d{4})$/

function partsOf(value: Date | string | number, timeZone?: string): Parts | null {
  if (typeof value === 'string') {
    const m = DATE_ONLY.exec(value)
    if (m) return { year: m[1], month: m[2], day: m[3], hour: '00', minute: '00', second: '00' }
    const printed = PRINT_DATE.exec(value)
    if (printed) return { year: printed[3], month: printed[2], day: printed[1], hour: '00', minute: '00', second: '00' }
  }
  const d = value instanceof Date ? value : new Date(value)
  if (Number.isNaN(d.getTime())) return null
  const out: Record<string, string> = {}
  for (const p of new Intl.DateTimeFormat('en-GB', {
    timeZone,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(d))
    out[p.type] = p.value
  return out as Parts
}

const isBlank = (v: unknown): boolean => v === null || v === undefined || v === ''

function hasTimeOptions(o?: Intl.DateTimeFormatOptions): boolean {
  return !!o && (o.timeStyle !== undefined || o.hour !== undefined || o.minute !== undefined || o.second !== undefined)
}

/** The text of a value in the format of the language. A value that is not a date comes back as text. */
function shown(
  value: Date | string | number,
  withDate: boolean,
  withTime: boolean,
  seconds: boolean,
  timeZone: string,
  locale?: string,
): string {
  let p: Parts | null
  try {
    p = partsOf(value, timeZone)
  } catch {
    return String(value)
  }
  if (!p) return String(value)
  const date = usesDayFirstDashes(locale) ? `${p.day}-${p.month}-${p.year}` : `${p.year}-${p.month}-${p.day}`
  const time = `${p.hour}:${p.minute}${seconds ? `:${p.second}` : ''}`
  return withDate && withTime ? `${date} ${time}` : withDate ? date : time
}

/** Date (with ` HH:mm` when `options` ask for a time part). Of `options` only the time zone and the presence of a
 *  time part or of seconds count: the format is the one of the language. null, undefined and '' give ''. */
export function formatDate(
  value: Date | string | number | null | undefined,
  options?: Intl.DateTimeFormatOptions,
  locale?: string,
): string {
  if (isBlank(value)) return ''
  const zone = options?.timeZone ?? COMPANY_TIME_ZONE
  return shown(value as Date | string | number, true, hasTimeOptions(options), options?.second !== undefined, zone, locale)
}

export function formatTime(
  value: Date | string | number | null | undefined,
  options?: Intl.DateTimeFormatOptions,
  locale?: string,
): string {
  if (isBlank(value)) return ''
  const zone = options?.timeZone ?? COMPANY_TIME_ZONE
  return shown(value as Date | string | number, false, true, options?.second !== undefined, zone, locale)
}

/** Date and time: `DD-MM-YYYY HH:mm` / `YYYY-MM-DD HH:mm` (seconds only when `options.second` is set). */
export function formatDateTime(
  value: Date | string | number | null | undefined,
  options?: Intl.DateTimeFormatOptions,
  locale?: string,
): string {
  if (isBlank(value)) return ''
  const zone = options?.timeZone ?? COMPANY_TIME_ZONE
  return shown(value as Date | string | number, true, true, options?.second !== undefined, zone, locale)
}

const OPEN_PERIOD: Record<string, (from: string) => string> = {
  en: (from) => `from ${from}`,
  ru: (from) => `с ${from}`,
  kk: (from) => `${from} бастап`,
}

/** A period of two dates: `01-12-2026 – 31-12-2026`; with no end "from 01-12-2026"; with neither ''. */
export function formatPeriod(
  from: string | null | undefined,
  to: string | null | undefined,
  locale?: string,
): string {
  const start = formatDate(from, undefined, locale)
  const end = formatDate(to, undefined, locale)
  if (start && end) return `${start} – ${end}`
  if (end) return end
  if (!start) return ''
  const lang = (locale ?? getUiLocale()).split('-')[0].toLowerCase()
  return (OPEN_PERIOD[lang] ?? OPEN_PERIOD.en)(start)
}

export interface ZonedOptions {
  timeZone: string
  seconds?: boolean
  locale?: string
}

/** A date-time in a fixed zone, in the format of the language: `DD-MM-YYYY HH:mm[:ss]` or `YYYY-MM-DD HH:mm[:ss]`. */
export function formatDateTimeInZone(value: Date | string | number | null | undefined, o: ZonedOptions): string {
  if (isBlank(value)) return ''
  return shown(value as Date | string | number, true, true, !!o.seconds, o.timeZone, o.locale)
}

/** The time (no date) of a value in a fixed zone: `HH:mm[:ss]` in every language — the time half of
 *  `formatDateTimeInZone/2`, for a cell that shows the date and the time on two lines (SR-13, T-4481). */
export function formatTimeInZone(
  value: Date | string | number | null | undefined,
  o: { timeZone: string; locale?: string; seconds?: boolean },
): string {
  if (isBlank(value)) return ''
  const p = partsOf(value as Date | string | number, o.timeZone)
  if (!p) return String(value)
  return `${p.hour}:${p.minute}${o.seconds ? `:${p.second}` : ''}`
}

/** A date (no time) in a fixed zone, in the format of the language. */
export function formatDateInZone(value: Date | string | number | null | undefined, o: { timeZone: string; locale?: string }): string {
  if (isBlank(value)) return ''
  return shown(value as Date | string | number, true, false, false, o.timeZone, o.locale)
}

/** The offset of a zone at an instant, in minutes (the difference between the wall clock of the zone and UTC). */
function offsetMinutes(ms: number, timeZone: string): number {
  const parts = new Intl.DateTimeFormat('en', {
    timeZone,
    hourCycle: 'h23',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
  }).formatToParts(new Date(ms))
  const g = (t: string) => Number(parts.find((p) => p.type === t)?.value)
  const asUtc = Date.UTC(g('year'), g('month') - 1, g('day'), g('hour'), g('minute'), g('second'))
  return Math.round((asUtc - Math.floor(ms / 1000) * 1000) / 60000)
}

const pad2 = (n: number): string => String(Math.abs(n)).padStart(2, '0')

/** `2026-11-04T10:00` in the tenant zone -> the instant as ISO 8601 with the offset of that zone
 *  (`2026-11-04T10:00:00+05:00`): a date-time field holds a WALL CLOCK, the server takes the INSTANT, and
 *  the wall clock belongs to the tenant, not to the browser. Null for a value that is not a wall clock or a
 *  zone the browser does not know. */
export function localToIsoInZone(local: string, timeZone: string): string | null {
  const m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})$/.exec(local)
  if (!m) return null
  try {
    const asUtc = Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5])
    let off = offsetMinutes(asUtc, timeZone)
    off = offsetMinutes(asUtc - off * 60000, timeZone)
    const sign = off < 0 ? '-' : '+'
    return `${m[1]}-${m[2]}-${m[3]}T${m[4]}:${m[5]}:00${sign}${pad2(Math.trunc(off / 60))}:${pad2(off % 60)}`
  } catch {
    // a zone the browser does not know is not a reason to refuse the screen
    return null
  }
}

/** The wall clock of the tenant zone (`YYYY-MM-DDTHH:mm`) — the VALUE of a date-time field and the default of
 *  one (the tenant's now, not the browser's). Empty for a blank value, an unparsable value or a zone the
 *  browser does not know. */
export function localIsoInZone(value: Date | string | number | null | undefined, timeZone: string): string {
  if (isBlank(value)) return ''
  try {
    const p = partsOf(value as Date | string | number, timeZone)
    if (!p) return ''
    return `${p.year}-${p.month}-${p.day}T${p.hour}:${p.minute}`
  } catch {
    return ''
  }
}

/** The day of the browser's own clock as `YYYY-MM-DD`: the stand-in until the day of the tenant is known. */
export function localDayIso(now: Date = new Date()): string {
  const pad = (n: number): string => String(n).padStart(2, '0')
  return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`
}

/** The day of `value` in a fixed zone as `YYYY-MM-DD` — the VALUE of a date input, not a display: the day of
 *  the tenant (the zone of the settings) and not the day of the browser, so that a document dated today is
 *  dated today on the server too. Empty for a blank value, an unparsable value or a zone the browser does not
 *  know (the caller decides what it does then). */
export function dayIsoInZone(value: Date | string | number | null | undefined, timeZone: string): string {
  if (isBlank(value)) return ''
  try {
    const p = partsOf(value as Date | string | number, timeZone)
    if (!p) return ''
    return `${p.year}-${p.month}-${p.day}`
  } catch {
    // an unknown zone is not a reason to refuse the screen
    return ''
  }
}

/** The raw value of a native date / datetime-local input (`YYYY-MM-DD`, `YYYY-MM-DDTHH:mm`, already local) shown
 *  in the UI language's format. Regex, no `Date`: the day never moves. Empty or malformed -> ''. For en the value is
 *  returned as `YYYY-MM-DD[ HH:mm]`. */
export function formatLocalInput(value: string | null | undefined, kind: 'date' | 'datetime', locale?: string): string {
  if (!value) return ''
  const m = /^(\d{4})-(\d{2})-(\d{2})(?:T(\d{2}):(\d{2}))?/.exec(value)
  if (!m) return ''
  if (kind === 'datetime' && m[4] === undefined) return ''
  const dayFirstFmt = usesDayFirstDashes(locale)
  const date = dayFirstFmt ? `${m[3]}-${m[2]}-${m[1]}` : `${m[1]}-${m[2]}-${m[3]}`
  return kind === 'datetime' ? `${date} ${m[4]}:${m[5]}` : date
}
