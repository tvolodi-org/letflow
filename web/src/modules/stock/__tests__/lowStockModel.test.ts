/** M1–M3 — BP-STOCK-56 part 2: the pure helpers of the low-stock screen. */
import { describe, expect, it } from 'vitest'
import { minimumErrorId, rowLabel, validateMinimum } from '../lowStock/lowStockModel'

describe('M1 minimumErrorId', () => {
  it.each([
    [{ status: 422, details: { reason: 'minimum_invalid' } }, 'stock.low.err.minimum'],
    [{ status: 422, details: { reason: 'field_invalid' } }, 'stock.low.err.field'],
    [{ status: 422, details: { reason: 'master_inactive' } }, 'stock.low.err.inactive'],
    [{ status: 422, details: { reason: 'too_many_minimums' } }, 'stock.low.err.tooMany'],
    [{ status: 422 }, 'stock.low.err.generic'],
    [{ status: 404 }, 'stock.low.err.notFound'],
    [{ status: 403 }, 'stock.low.err.forbidden'],
    [{ status: 500 }, 'stock.low.err.generic'],
    [null, 'stock.low.err.generic'],
  ])('%j -> %s', (err, id) => expect(minimumErrorId(err)).toBe(id))
})

describe('M2 validateMinimum', () => {
  it('accepts plain decimals and trims', () => {
    for (const ok of ['5', '0', '1.25', ' 7 ', '123456789012', '0.123456']) expect(validateMinimum(ok)).toBe(ok.trim())
  })
  it('refuses empty, signed, exponent, text, 7 decimals, 13 digits', () => {
    for (const bad of ['', '-1', '1e3', 'abc', '0.1234567', '1234567890123', '1,5']) expect(validateMinimum(bad)).toBeNull()
  })
})

describe('M3 rowLabel', () => {
  it('code and name, one of them, or a dash (never an id)', () => {
    expect(rowLabel('A1', 'Bolt')).toBe('A1 — Bolt')
    expect(rowLabel('A1', null)).toBe('A1')
    expect(rowLabel(null, 'Bolt')).toBe('Bolt')
    expect(rowLabel(null, null)).toBe('-')
  })
})
