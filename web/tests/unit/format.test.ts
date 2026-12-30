/**
 * Unit tests — REQ-285 and design rule 27: the one date/time format per UI language
 * (`web/src/i18n/format.ts`).
 */

import { describe, it, expect } from 'vitest'
import { formatDate, formatTime, formatDateTime, formatDateTimeInZone, formatLocalInput, formatPeriod } from '@/i18n/format'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'

describe('REQ-285 / rule 27 — formatDate/formatTime/formatDateTime', () => {
  const sample = new Date(Date.UTC(2026, 0, 15, 13, 30, 0)) // 18:30 in the zone of the company

  it('en: YYYY-MM-DD and YYYY-MM-DD HH:mm, whatever the browser locale', () => {
    expect(formatDate(sample, undefined, 'en')).toBe('2026-01-15')
    expect(formatTime(sample, undefined, 'en')).toBe('18:30')
    expect(formatDateTime(sample, undefined, 'en')).toBe('2026-01-15 18:30')
    expect(formatDateTime(sample, { second: 'numeric' }, 'en')).toBe('2026-01-15 18:30:00')
  })

  it('options that ask for a month name do not change the format', () => {
    expect(formatDate(sample, { year: 'numeric', month: 'short', day: 'numeric' }, 'en')).toBe('2026-01-15')
  })

  it('accepts string and numeric timestamp inputs, not just Date objects', () => {
    expect(formatDate('2026-01-15T13:30:00.000Z', undefined, 'en')).toBe('2026-01-15')
    expect(formatDateTime(sample.getTime(), undefined, 'en')).toBe('2026-01-15 18:30')
  })
})

describe('rule 27 — a date without a time never moves; a time is shown in the company zone', () => {
  it.each(['en', 'ru', 'kk'])('%s: 1 December stays 1 December in any zone', (loc) => {
    for (const timeZone of ['Pacific/Kiritimati', 'Pacific/Pago_Pago']) {
      expect(formatDate('2026-12-01', { timeZone }, loc)).toBe(loc === 'en' ? '2026-12-01' : '01-12-2026')
    }
  })
  it('an instant late in the UTC day is the next day in the company zone', () => {
    expect(formatDate('2026-11-30T22:00:00Z', undefined, 'en')).toBe('2026-12-01')
  })
  it('a date of the print data (DD.MM.YYYY) is not read month first', () => {
    expect(formatDate('09.01.2026', undefined, 'en')).toBe('2026-01-09')
    expect(formatDate('09.01.2026', undefined, 'ru')).toBe('09-01-2026')
  })
  it.each([
    ['en', '2026-12-01 – 2026-12-31', 'from 2026-12-01'],
    ['ru', '01-12-2026 – 31-12-2026', 'с 01-12-2026'],
    ['kk', '01-12-2026 – 31-12-2026', '01-12-2026 бастап'],
  ])('%s: a period and an open end', (loc, closed, open) => {
    expect(formatPeriod('2026-12-01', '2026-12-31', loc)).toBe(closed)
    expect(formatPeriod('2026-12-01', null, loc)).toBe(open)
    expect(formatPeriod(null, '2026-12-31', loc)).toBe(formatDate('2026-12-31', undefined, loc))
    expect(formatPeriod(null, undefined, loc)).toBe('')
  })
})

describe('T-1381 — DD-MM-YYYY in ru, kk, uz', () => {
  const instant = '2026-11-10T04:30:00Z' // 09:30 in Asia/Almaty
  const zone = 'Asia/Almaty'
  const sample = new Date(Date.UTC(2026, 0, 15, 13, 30, 0))

  it.each(['ru', 'kk', 'uz', 'ru-RU'])('F1 %s: date and date-time', (loc) => {
    expect(formatDate(instant, { timeZone: zone }, loc)).toBe('10-11-2026')
    expect(formatDateTime(instant, { timeZone: zone }, loc)).toBe('10-11-2026 09:30')
    expect(formatDateTime(instant, { timeZone: zone, second: 'numeric' }, loc)).toBe('10-11-2026 09:30:00')
    expect(formatTime(instant, { timeZone: zone }, loc)).toBe('09:30')
    expect(formatDateTimeInZone(instant, { timeZone: zone, locale: loc })).toBe('10-11-2026 09:30')
    expect(formatDateTimeInZone(instant, { timeZone: zone, locale: loc, seconds: true })).toBe('10-11-2026 09:30:00')
  })
  it('F1 date-style options with a time part add HH:mm; midnight is 00:05, the zone can move the day', () => {
    expect(formatDate(instant, { dateStyle: 'medium', timeStyle: 'short', timeZone: zone }, 'ru')).toBe('10-11-2026 09:30')
    expect(formatDateTime('2026-11-09T19:05:00Z', { timeZone: zone }, 'kk')).toBe('10-11-2026 00:05')
    expect(formatDateTimeInZone('2026-11-09T23:30:00Z', { timeZone: zone, locale: 'ru' })).toBe('10-11-2026 04:30')
  })
  it('F1 a date-only string never shifts the day', () => {
    expect(formatDate('2026-11-10', undefined, 'ru')).toBe('10-11-2026')
  })
  it('F1 the UI language store drives the default', () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    try {
      expect(formatDate(instant, { timeZone: zone })).toBe('10-11-2026')
    } finally {
      useUiLocaleStore.getState().reloadFromEnvironment()
    }
  })
  it('F2 en is ISO order, 24 hours (rule 27)', () => {
    expect(formatDate(sample, { timeZone: 'UTC' }, 'en')).toBe('2026-01-15')
    expect(formatDateTime(sample, { timeZone: 'UTC' }, 'en')).toBe('2026-01-15 13:30')
    expect(formatDateTimeInZone(instant, { timeZone: zone, locale: 'en' })).toBe('2026-11-10 09:30')
  })
  it.each(['en', 'ru'])('F3 %s: null, undefined and empty give an empty string; garbage comes back as text', (loc) => {
    for (const fn of [
      (v: unknown) => formatDate(v as string, undefined, loc),
      (v: unknown) => formatTime(v as string, undefined, loc),
      (v: unknown) => formatDateTime(v as string, undefined, loc),
      (v: unknown) => formatDateTimeInZone(v as string, { timeZone: zone, locale: loc }),
    ]) {
      expect(fn(null)).toBe('')
      expect(fn(undefined)).toBe('')
      expect(fn('')).toBe('')
      expect(fn('not a date')).toBe('not a date')
    }
  })
  it('F4 formatLocalInput', () => {
    expect(formatLocalInput('2026-11-03', 'date', 'ru')).toBe('03-11-2026')
    expect(formatLocalInput('2026-11-03T09:05', 'datetime', 'kk')).toBe('03-11-2026 09:05')
    expect(formatLocalInput('2026-11-03T09:05', 'datetime', 'en')).toBe('2026-11-03 09:05')
    expect(formatLocalInput('2026-11-03', 'date', 'en')).toBe('2026-11-03')
    expect(formatLocalInput('2026-11-03', 'datetime', 'ru')).toBe('')
    expect(formatLocalInput('garbage', 'date', 'ru')).toBe('')
    expect(formatLocalInput('', 'date', 'ru')).toBe('')
    expect(formatLocalInput(null, 'date', 'ru')).toBe('')
  })
})
