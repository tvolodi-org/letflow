/** format — REQ-285
 *
 *  Locale-aware date/time formatting helpers, built on react-intl's imperative
 *  API (decision 0021: `docs/migration/decisions/0021-web-i18n-library.md`).
 *  Plain functions, not hooks -- callable uniformly from module-scope helper
 *  functions and from inside component bodies/JSX alike, which is why
 *  react-intl's `createIntl()` was chosen over a hook-only API (most of the
 *  call sites this module replaces are module-scope helpers, not JSX-inline
 *  expressions -- see the design doc §d).
 */

import { createIntl, createIntlCache, type IntlShape } from 'react-intl'
import { FALLBACK_LOCALE, getSessionLocale } from './sessionLocale'
import { getUiLocale } from './uiLocaleStore'

const intlCache = createIntlCache()

let memoizedIntl: IntlShape | null = null
let memoizedLocale: string | null = null

/** Returns a memoized `IntlShape` for the current session locale. The session
 *  locale does not change after SPA bootstrap in this requirement's scope (see
 *  sessionLocale.ts), so this is effectively a session-lifetime singleton, not
 *  re-created per call -- but it re-derives if the session locale ever does
 *  change (e.g. under test, across resets), rather than caching once forever. */
export function getIntl(): IntlShape {
  const locale = getSessionLocale()
  if (memoizedIntl && memoizedLocale === locale) {
    return memoizedIntl
  }
  memoizedIntl = createIntl(
    {
      locale,
      defaultLocale: FALLBACK_LOCALE,
      // No translation catalogue exists yet -- REQ-285's scope is date/time
      // formatting only (see docs/frontend/frontend-requirements.md's Locale
      // policy section); none of this module's usage calls formatMessage.
      messages: {},
    },
    intlCache,
  )
  memoizedLocale = locale
  return memoizedIntl
}

/** Test-only: forces the next getIntl() call to rebuild rather than reuse the
 *  memoized shape. Needed because getSessionLocale() is read once and cached;
 *  tests that flip the session locale between assertions call this to avoid
 *  observing a stale cached IntlShape. */
export function _resetIntlCacheForTests(): void {
  memoizedIntl = null
  memoizedLocale = null
}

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

function partsOf(value: Date | string | number, timeZone?: string): Parts | null {
  if (typeof value === 'string') {
    const m = DATE_ONLY.exec(value)
    if (m) return { year: m[1], month: m[2], day: m[3], hour: '00', minute: '00', second: '00' }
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

function dayFirst(
  value: Date | string | number,
  withDate: boolean,
  withTime: boolean,
  seconds: boolean,
  timeZone?: string,
): string {
  const p = partsOf(value, timeZone)
  if (!p) return String(value)
  const date = `${p.day}-${p.month}-${p.year}`
  const time = `${p.hour}:${p.minute}${seconds ? `:${p.second}` : ''}`
  return withDate && withTime ? `${date} ${time}` : withDate ? date : time
}

/** Date. In ru, kk, uz: `DD-MM-YYYY` (with ` HH:mm` when `options` ask for a time part); other languages: react-intl.
 *  null, undefined and '' give ''; a value that is not a date comes back as text. */
export function formatDate(
  value: Date | string | number | null | undefined,
  options?: Intl.DateTimeFormatOptions,
  locale?: string,
): string {
  if (isBlank(value)) return ''
  const v = value as Date | string | number
  if (usesDayFirstDashes(locale)) {
    return dayFirst(v, true, hasTimeOptions(options), options?.second !== undefined, options?.timeZone)
  }
  return safeIntl(() => getIntl().formatDate(v, options), v)
}

export function formatTime(
  value: Date | string | number | null | undefined,
  options?: Intl.DateTimeFormatOptions,
  locale?: string,
): string {
  if (isBlank(value)) return ''
  const v = value as Date | string | number
  if (usesDayFirstDashes(locale)) {
    return dayFirst(v, false, true, options?.second !== undefined, options?.timeZone)
  }
  return safeIntl(() => getIntl().formatTime(v, options), v)
}

/** Combines date and time, locale-aware. react-intl's `IntlShape` has no
 *  single combined method the way `Date.prototype.toLocaleString()` does;
 *  this composes a single `formatDate` call carrying both date and time
 *  component options (decision left open by the design doc §d.2 -- either
 *  composition satisfies the behavioural contract). In ru, kk, uz:
 *  `DD-MM-YYYY HH:mm` (seconds only when `options.second` is set). */
export function formatDateTime(
  value: Date | string | number | null | undefined,
  options?: Intl.DateTimeFormatOptions,
  locale?: string,
): string {
  if (isBlank(value)) return ''
  const v = value as Date | string | number
  if (usesDayFirstDashes(locale)) {
    return dayFirst(v, true, true, options?.second !== undefined, options?.timeZone)
  }
  return safeIntl(
    () =>
      getIntl().formatDate(v, {
        year: 'numeric',
        month: 'numeric',
        day: 'numeric',
        hour: 'numeric',
        minute: 'numeric',
        second: 'numeric',
        ...options,
      }),
    v,
  )
}

/** react-intl logs and returns the input for an invalid date, but can throw for odd values; never throw to a screen. */
function safeIntl(run: () => string, fallback: Date | string | number): string {
  if (!DATE_ONLY.test(String(fallback)) && Number.isNaN(new Date(fallback).getTime())) return String(fallback)
  try {
    return run()
  } catch {
    return String(fallback)
  }
}

export interface ZonedOptions {
  timeZone: string
  seconds?: boolean
  locale?: string
}

const EN_MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']

/** `Nov 5, 2026` from the zoned parts (the design-system date style of the other languages' `en`). */
function enDate(p: Parts): string {
  return `${EN_MONTHS[Number(p.month) - 1] ?? p.month} ${Number(p.day)}, ${p.year}`
}

/** A date-time in a fixed zone (the tenant zone of the stock screens), ONE format per language:
 *  ru, kk, uz `DD-MM-YYYY HH:mm[:ss]`; every other language `Nov 5, 2026 16:24[:ss]`. ISO stays in edit fields only. */
export function formatDateTimeInZone(value: Date | string | number | null | undefined, o: ZonedOptions): string {
  if (isBlank(value)) return ''
  const p = partsOf(value as Date | string | number, o.timeZone)
  if (!p) return String(value)
  const time = `${p.hour}:${p.minute}${o.seconds ? `:${p.second}` : ''}`
  if (usesDayFirstDashes(o.locale)) return `${p.day}-${p.month}-${p.year} ${time}`
  return `${enDate(p)} ${time}`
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

/** A date (no time) in a fixed zone: ru, kk, uz `DD-MM-YYYY`, otherwise `Nov 5, 2026`. */
export function formatDateInZone(value: Date | string | number | null | undefined, o: { timeZone: string; locale?: string }): string {
  if (isBlank(value)) return ''
  const p = partsOf(value as Date | string | number, o.timeZone)
  if (!p) return String(value)
  return usesDayFirstDashes(o.locale) ? `${p.day}-${p.month}-${p.year}` : enDate(p)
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
