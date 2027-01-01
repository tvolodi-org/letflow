// @vitest-environment node
/** T-5428, round 3 (the chief designer, 31 Dec): jsdom has no layout, so these are the rules of the
 *  stylesheet that carry the phone layout. The screenshots carry the proof of the pixels.
 *
 *  The rules are read as RULES, not as the text of the file: a reformat of the stylesheet (a space, a
 *  line break, the order of two declarations) does not break this test, but a changed value does.
 *
 *  1. The title of a phone header never breaks inside a word, and the actions drop to the row below
 *     when the title and the main action do not fit on one line.
 *  2. The title of the phone header is a size of the type scale.
 *  3. The page of a phone is not wider than the phone: the margins are equal and nothing scrolls sideways.
 *  4. The filter bar of a list panel is one frame with the panel, and every control has its full width.
 *  5. On the card of a table on a phone every label stands in the label column and every value in the
 *     value column; the blocks of the conclusions screen stand with a normal space between them.
 *  6. The cells of the card of a line stand with a space of the scale between them. */
import { readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'

const css = readFileSync(new URL('../../../styles/base.css', import.meta.url), 'utf8')
/** The released copy of the design system: the rule of the toolbar of the editor lives there. */
const design = readFileSync(new URL('../../../styles/components.css', import.meta.url), 'utf8')

/** The declarations of the rule of `selector`, read out of the stylesheet (out of `source` when the rule is
 *  searched in a part of it - a phone block, for a selector that a rule outside it names too). */
const declarations = (selector: string, source = css): Record<string, string> => {
  const at = source.indexOf(`${selector} {`)
  expect(at, `base.css has no rule of ${selector}`).toBeGreaterThan(-1)
  const body = source.slice(at + selector.length + 2, source.indexOf('}', at))
  const out: Record<string, string> = {}
  for (const part of body.split(';')) {
    const colon = part.indexOf(':')
    if (colon < 0) continue
    const name = part.slice(0, colon).trim()
    if (name) out[name] = part.slice(colon + 1).trim()
  }
  return out
}

/** The ranges of the phone blocks of the stylesheet (the rules that hold only on a phone). */
const phoneRanges = (): Array<[number, number]> => {
  const out: Array<[number, number]> = []
  const re = /@media \(max-width: 640px\) \{/g
  let m: RegExpExecArray | null
  while ((m = re.exec(css)) !== null) {
    let depth = 0
    for (let i = m.index; i < css.length; i++) {
      if (css[i] === '{') depth++
      else if (css[i] === '}') {
        depth--
        if (depth === 0) {
          out.push([m.index, i])
          break
        }
      }
    }
  }
  return out
}

/** The declarations of a rule that holds only on a phone. */
const phoneDeclarations = (selector: string): Record<string, string> => {
  const at = css.indexOf(`${selector} {`)
  expect(at, `base.css has no rule of ${selector}`).toBeGreaterThan(-1)
  expect(
    phoneRanges().some(([from, to]) => at > from && at < to),
    `the rule of ${selector} does not hold only on a phone`,
  ).toBe(true)
  return declarations(selector)
}

describe('T-5428 the phone header of a converted page', () => {
  it('the title keeps its word whole: the row may wrap and the text keeps the width of its longest word', () => {
    // `overflow-wrap: anywhere` (the released rule of the title) breaks a word inside itself; the phone
    // rule replaces it with `break-word`, which breaks a word only when it does not fit on a line of its own.
    expect(phoneDeclarations('.lf-pagehead--row')['flex-wrap']).toBe('wrap')
    expect(phoneDeclarations('.lf-pagehead--row .lf-pagehead__text')['flex']).toBe('1 1 0')
    expect(phoneDeclarations('.lf-pagehead--row .lf-pagehead__text')['min-width']).toBe('min-content')
    expect(phoneDeclarations('.lf-pagehead--row .lf-pagehead__title')['overflow-wrap']).toBe('break-word')
    expect(phoneDeclarations('.lf-pagehead--row .lf-pagehead__title')['overflow-wrap']).not.toBe('anywhere')
  })

  it('the title of the phone header is a size of the type scale', () => {
    // A size pair of its own (20px/24px) is not a size of the scale; the phone title takes a token.
    const title = phoneDeclarations('.lf-pagehead--row .lf-pagehead__title')
    expect(title['font']).toBe('var(--type-heading-2)')
    expect(title['font-size']).toBeUndefined()
    expect(title['line-height']).toBeUndefined()
  })

  it('the actions stand at the end of the row, beside the title and under it alike', () => {
    expect(phoneDeclarations('.lf-pagehead--row .lf-pagehead__actions')['margin-left']).toBe('auto')
    expect(phoneDeclarations('.lf-pagehead--row .lf-pagehead__actions')['width']).toBe('auto')
  })
})

describe('T-5428 the filter bar of a list panel', () => {
  it('is no card of its own: the panel carries the only frame', () => {
    expect(declarations('.lf-doc__list .lf-toolbar')['background']).toBe('none')
  })

  it('gives every control of the bar the full width of the panel', () => {
    expect(declarations('.lf-doc__list .lf-toolbar__search')['flex']).toBe('0 0 100%')
    expect(declarations('.lf-doc__list .lf-toolbar__search .lf-field')['width']).toBe('100%')
    expect(declarations('.lf-doc__list .lf-toolbar > .lf-field')['width']).toBe('100%')
  })

  it('the search of the conclusions fills the place the bar gives it (no empty hole after it)', () => {
    expect(declarations('.lf-concl__filters .lf-toolbar__search .lf-field')['width']).toBe('100%')
  })
})

describe('T-5428 the card of a table on a phone', () => {
  it('keeps the label in the label column and the value in the value column', () => {
    expect(declarations('.lf-table--stack td.is-end, .lf-table--stack td.is-num')['text-align']).toBe('left')
    expect(declarations('.lf-table--stack td::before')['text-align']).toBe('left')
  })
})

describe('T-5428 the card of a line on a phone', () => {
  it('the cells stand with a space of the scale between them', () => {
    // A raw pixel value (2px) is not a space of the scale; the scale starts at --space-1.
    expect(phoneDeclarations('.lf-le__table--saved td')['padding']).toBe('var(--space-1) 0')
  })

  it('the number stands in a column of its own width, so the item of every card starts at the same place', () => {
    // A column of `auto` grows with the number: the cards 10 to 13 would start their item further
    // right than the cards 1 to 9.
    const row = phoneDeclarations('.lf-le__table--saved tr.lf-le__row')
    expect(row['grid-template-columns']).toBe('minmax(2.25rem, auto) minmax(0, 1fr)')
    expect(row['grid-template-columns']).not.toBe('auto minmax(0, 1fr)')
  })
})

describe('T-5428 the blocks of the conclusions screen', () => {
  it('stand with a normal space between them', () => {
    expect(declarations('.lf-concl__filters')['margin-block']).toBe('var(--space-3)')
    expect(declarations('.lf-concl__count')['margin-bottom']).toBe('var(--space-3)')
  })
})

describe('T-5470 the lines of a document on a phone', () => {
  /** The rule of `selector` inside a phone block: the body of the editor is named by a list of selectors
   *  outside the phone blocks too, so the search starts inside them. */
  const phoneRule = (selector: string): Record<string, string> => {
    for (const [from, to] of phoneRanges()) {
      const block = css.slice(from, to)
      if (block.includes(`${selector} {`)) return declarations(selector, block)
    }
    throw new Error(`base.css has no phone rule of ${selector}`)
  }

  it('the heading, "Add a line" and the cards keep the side space of the search field above them', () => {
    // The search field above them keeps 12 px on every side (the rule of the released design system for the
    // toolbar of the editor); the body of the editor keeps the same, so nothing of it touches the frame.
    expect(design).toContain('.lf-le__toolbar { padding: var(--space-3); }')
    expect(phoneRule('.lf-le__formwrap')['padding']).toBe('var(--space-3)')
    expect(phoneRule('.lf-le__formwrap')['padding']).not.toBe('var(--space-3) 0')
  })
})
