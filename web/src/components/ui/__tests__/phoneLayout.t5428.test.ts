// @vitest-environment node
/** T-5428, round 3 (the chief designer, 31 Dec): jsdom has no layout, so these are the rules of the
 *  stylesheet that carry the phone layout. The screenshots carry the proof of the pixels.
 *
 *  1. The title of a phone header never breaks inside a word, and the actions drop to the row below
 *     when the title and the main action do not fit on one line.
 *  3. The page of a phone is not wider than the phone: the margins are equal and nothing scrolls sideways.
 *  4. The filter bar of a list panel is one frame with the panel, and every control has its full width.
 *  5. On the card of a table on a phone every label stands in the label column and every value in the
 *     value column; the blocks of the conclusions screen stand with a normal space between them. */
import { readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'

const css = readFileSync(new URL('../../../styles/base.css', import.meta.url), 'utf8')

/** The rule of the phone header, as the stylesheet writes it. */
const rowRule = (): string => {
  const start = css.indexOf('.lf-pagehead--row {')
  expect(start, 'base.css has no phone rule of the page header').toBeGreaterThan(-1)
  return css.slice(start, css.indexOf('}', start) + 1)
}

describe('T-5428 the phone header of a converted page', () => {
  it('the title keeps its word whole: the row may wrap and the text keeps the width of its longest word', () => {
    // `overflow-wrap: anywhere` (the released rule of the title) breaks a word inside itself; the phone
    // rule replaces it with `break-word`, which breaks a word only when it does not fit on a line of its own.
    expect(rowRule()).toContain('flex-wrap: wrap')
    expect(css).toContain('.lf-pagehead--row .lf-pagehead__text { flex: 1 1 0; min-width: min-content; }')
    expect(css).toContain('.lf-pagehead--row .lf-pagehead__title { font-size: 20px; line-height: 24px; overflow-wrap: break-word; }')
    expect(css).not.toMatch(/\.lf-pagehead--row[^{]*\{[^}]*overflow-wrap: anywhere/)
  })

  it('the actions stand at the end of the row, beside the title and under it alike', () => {
    expect(css).toContain('.lf-pagehead--row .lf-pagehead__actions { width: auto; flex: 0 0 auto; flex-wrap: nowrap; margin-left: auto; }')
  })
})

describe('T-5428 the filter bar of a list panel', () => {
  it('is no card of its own: the panel carries the only frame', () => {
    expect(css).toContain('.lf-doc__list .lf-toolbar { background: none; border: 0; border-radius: 0; }')
  })

  it('gives every control of the bar the full width of the panel', () => {
    expect(css).toContain('.lf-doc__list .lf-toolbar__search { flex: 0 0 100%; min-width: 0; }')
    expect(css).toContain('.lf-doc__list .lf-toolbar__search .lf-field { width: 100%; min-width: 0; }')
    expect(css).toContain('.lf-doc__list .lf-toolbar > .lf-field { width: 100%; min-width: 0; }')
  })

  it('the search of the conclusions fills the place the bar gives it (no empty hole after it)', () => {
    expect(css).toContain('.lf-concl__filters .lf-toolbar__search .lf-field { width: 100%; }')
  })
})

describe('T-5428 the card of a table on a phone', () => {
  it('keeps the label in the label column and the value in the value column', () => {
    expect(css).toContain('.lf-table--stack td.is-end, .lf-table--stack td.is-num { text-align: left; }')
    expect(css).toContain('.lf-table--stack td::before { text-align: left; }')
  })
})

describe('T-5428 the blocks of the conclusions screen', () => {
  it('stand with a normal space between them', () => {
    expect(css).toContain('.lf-concl__filters { margin-block: var(--space-3); }')
    expect(css).toContain('.lf-concl__count { margin-bottom: var(--space-3); }')
  })
})
