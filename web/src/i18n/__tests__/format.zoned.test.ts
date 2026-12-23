/** D-1 / T-TZ — GH 3735 R7: one date format per language, in the tenant zone. */
import { describe, expect, it } from 'vitest'
import { dayIsoInZone, formatDateInZone, formatDateTimeInZone, localIsoInZone, localToIsoInZone } from '../format'

const AT = '2026-11-05T11:24:00Z'

describe('D-1 formatDateTimeInZone', () => {
  it('en: Nov 5, 2026 16:24 (with seconds on request)', () => {
    expect(formatDateTimeInZone(AT, { timeZone: 'Asia/Almaty', locale: 'en' })).toBe('Nov 5, 2026 16:24')
    expect(formatDateTimeInZone('2026-11-05T11:24:09Z', { timeZone: 'Asia/Almaty', locale: 'en', seconds: true })).toBe('Nov 5, 2026 16:24:09')
  })
  it.each(['ru', 'kk', 'uz'])('%s: DD-MM-YYYY HH:mm', (locale) => {
    expect(formatDateTimeInZone(AT, { timeZone: 'Asia/Almaty', locale })).toBe('05-11-2026 16:24')
  })
  it('a date only', () => {
    expect(formatDateInZone(AT, { timeZone: 'Asia/Almaty', locale: 'en' })).toBe('Nov 5, 2026')
    expect(formatDateInZone(AT, { timeZone: 'Asia/Almaty', locale: 'ru' })).toBe('05-11-2026')
    expect(formatDateInZone(null, { timeZone: 'Asia/Almaty' })).toBe('')
  })
  it('the day follows the zone, not the browser', () => {
    expect(formatDateTimeInZone('2026-11-05T22:30:00Z', { timeZone: 'Asia/Almaty', locale: 'en' })).toBe('Nov 6, 2026 03:30')
  })
})

describe('dayIsoInZone', () => {
  it('the day of the zone as the value of a date input (YYYY-MM-DD)', () => {
    // 22:30 UTC on 5 Nov is 03:30 on 6 Nov in Almaty: the day of the tenant is the day after
    expect(dayIsoInZone('2026-11-05T22:30:00Z', 'Asia/Almaty')).toBe('2026-11-06')
    expect(dayIsoInZone('2026-11-05T22:30:00Z', 'UTC')).toBe('2026-11-05')
    expect(dayIsoInZone(new Date('2026-11-05T22:30:00Z'), 'Asia/Almaty')).toBe('2026-11-06')
  })
  it('no day for a blank value, an unparsable value or a zone the browser does not know', () => {
    expect(dayIsoInZone(null, 'Asia/Almaty')).toBe('')
    expect(dayIsoInZone(undefined, 'Asia/Almaty')).toBe('')
    expect(dayIsoInZone('not a date', 'Asia/Almaty')).toBe('')
    expect(dayIsoInZone('2026-11-05T22:30:00Z', 'Not/AZone')).toBe('')
  })
})

describe('localToIsoInZone', () => {
  it('the wall clock of the tenant becomes the instant with the offset of that zone', () => {
    expect(localToIsoInZone('2026-11-04T10:00', 'Asia/Almaty')).toBe('2026-11-04T10:00:00+05:00')
    expect(localToIsoInZone('2026-11-04T10:00', 'Asia/Tokyo')).toBe('2026-11-04T10:00:00+09:00')
    expect(localToIsoInZone('2026-11-04T10:00', 'UTC')).toBe('2026-11-04T10:00:00+00:00')
  })
  it('the wall clock belongs to the tenant, not to the browser', () => {
    // 10:00 in Tokyo is 01:00 UTC: the instant is the one of the tenant zone
    expect(new Date(localToIsoInZone('2026-11-04T10:00', 'Asia/Tokyo') as string).toISOString()).toBe(
      '2026-11-04T01:00:00.000Z',
    )
    expect(new Date(localToIsoInZone('2026-11-04T10:00', 'Asia/Almaty') as string).toISOString()).toBe(
      '2026-11-04T05:00:00.000Z',
    )
  })
  it('nothing for a value that is not a wall clock or a zone the browser does not know', () => {
    expect(localToIsoInZone('2026-11-04', 'Asia/Almaty')).toBeNull()
    expect(localToIsoInZone('garbage', 'Asia/Almaty')).toBeNull()
    expect(localToIsoInZone('2026-11-04T10:00', 'Not/AZone')).toBeNull()
  })
})

describe('localIsoInZone', () => {
  it('the wall clock of the tenant (the value of a date-time field)', () => {
    expect(localIsoInZone('2026-11-05T11:24:00Z', 'Asia/Almaty')).toBe('2026-11-05T16:24')
    expect(localIsoInZone('2026-11-05T22:30:00Z', 'Asia/Almaty')).toBe('2026-11-06T03:30')
    expect(localIsoInZone(new Date('2026-11-05T11:24:00Z'), 'Asia/Tokyo')).toBe('2026-11-05T20:24')
  })
  it('nothing for a blank value, an unparsable value or a zone the browser does not know', () => {
    expect(localIsoInZone(null, 'Asia/Almaty')).toBe('')
    expect(localIsoInZone(undefined, 'Asia/Almaty')).toBe('')
    expect(localIsoInZone('not a date', 'Asia/Almaty')).toBe('')
    expect(localIsoInZone('2026-11-05T22:30:00Z', 'Not/AZone')).toBe('')
  })
})
