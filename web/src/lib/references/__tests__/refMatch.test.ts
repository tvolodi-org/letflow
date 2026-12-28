// @vitest-environment node
/**
 * REQ-964: the one search rule of a reference picker (web/src/lib/references/refMatch.ts). RM-1 the name matches,
 * RM-2 the code matches, RM-3 the case is ignored, RM-4 the spaces around the term are ignored, RM-5 the Russian ё
 * is read as its е, RM-6 an empty term matches every reference.
 */
import { describe, expect, it } from 'vitest'
import { foldReference, matchReference } from '../refMatch'

const ITEM = { name: 'Safety helmet', code: 'ITM-0042' }
const RU = { name: 'Каска', code: 'КАС-1' }

describe('RM-1 the name', () => {
  it('matches the name of the reference', () => {
    expect(matchReference(ITEM, 'helmet')).toBe(true)
    expect(matchReference(ITEM, 'safety')).toBe(true)
    expect(matchReference(ITEM, 'gloves')).toBe(false)
  })
})

describe('RM-2 the code', () => {
  it('matches the code of the reference', () => {
    expect(matchReference(ITEM, 'itm-0042')).toBe(true)
    expect(matchReference(ITEM, '0042')).toBe(true)
    expect(matchReference(ITEM, 'itm-0043')).toBe(false)
  })
})

describe('RM-3 the case', () => {
  it('is ignored', () => {
    expect(matchReference(ITEM, 'HELMET')).toBe(true)
    expect(matchReference(ITEM, 'SaFeTy')).toBe(true)
    expect(matchReference(RU, 'КАСКА')).toBe(true)
  })
})

describe('RM-4 the spaces', () => {
  it('around the term are ignored', () => {
    expect(matchReference(ITEM, '  helmet  ')).toBe(true)
    expect(matchReference(ITEM, '\thelmet\n')).toBe(true)
  })
})

describe('RM-5 the Russian ё', () => {
  it('is read as its е', () => {
    expect(matchReference({ name: 'Ёлка', code: 'ЁЛ-1' }, 'елка')).toBe(true)
    expect(matchReference({ name: 'Ёлка', code: 'ЁЛ-1' }, 'ёлка')).toBe(true)
    expect(matchReference({ name: 'Ёлка', code: 'ЁЛ-1' }, 'ёл')).toBe(true)
  })
})

describe('RM-6 an empty term', () => {
  it('matches every reference', () => {
    expect(matchReference(ITEM, '')).toBe(true)
    expect(matchReference(ITEM, '   ')).toBe(true)
    expect(foldReference('  Ё ')).toBe('е')
  })
})
