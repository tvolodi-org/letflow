// @vitest-environment jsdom
/** C7 — BP-STOCK-56 part 2: every stock.low.* message exists, non-empty, in en, ru and kk. */
import { describe, expect, it } from 'vitest'
import { lowEn, lowKk, lowRu } from '../lowStock/lowStockMessages'
import { stockMessages } from '../stockMessages'

describe('stock.low messages', () => {
  it('have the same non-empty keys in en, ru, kk and reach the merged catalog', () => {
    const keys = Object.keys(lowEn).sort()
    expect(keys.length).toBeGreaterThan(30)
    for (const [l, cat] of [['ru', lowRu], ['kk', lowKk]] as const) {
      expect(Object.keys(cat).sort()).toEqual(keys)
      for (const k of keys) expect(cat[k].trim(), `${l} ${k}`).not.toBe('')
    }
    for (const l of ['en', 'ru', 'kk'] as const) for (const k of keys) expect(stockMessages[l][k], `${l} ${k}`).toBeTruthy()
  })
  it('kk differs from ru for the words that name the screen', () => {
    for (const k of ['stock.low.col.minimum', 'stock.low.new', 'stock.low.save']) expect(lowKk[k]).not.toBe(lowRu[k])
  })
})
