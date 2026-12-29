// @vitest-environment node
/** T-1873 T2 — the generic `.is-collapsed { visibility: hidden }` of components.css also matched the splitter handle and hid the
 *  only way back; base.css must override it for `.lf-splitter.is-collapsed` (the rendered result is in the screenshot matrix). */
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { describe, expect, it } from 'vitest'

const read = (f: string) => readFileSync(join(__dirname, '..', f), 'utf8')

describe('collapsed splitter handle stays visible', () => {
  it('T2 base.css overrides the generic hidden rule for the handle and its button', () => {
    const base = read('base.css')
    expect(read('components.css')).toMatch(/\.is-collapsed\s*\{[^}]*visibility:\s*hidden/)
    expect(base).toMatch(/\.lf-splitter\.is-collapsed\s*\{[^}]*visibility:\s*visible/)
    expect(base).toMatch(/\.lf-splitter\.is-collapsed \.lf-splitter__btn\s*\{[^}]*display:\s*grid/)
    expect(base).toMatch(/\.lf-splitter\.is-collapsed \.lf-splitter__btn\s*\{[^}]*width:\s*var\(--control-h-s\)/)
  })

  it('L1 (T-1884) the collapsed expand button is position: fixed, so the engine can keep it inside the viewport', () => {
    expect(read('base.css')).toMatch(/\.lf-splitter\.is-collapsed \.lf-splitter__btn\s*\{[^}]*position:\s*fixed/)
  })
})

describe('the filter bar of the shared FilterBar', () => {
  it('T-5111 the toolbar aligns its items to the top, so the labels of a row stand on one line', () => {
    // The rules live in base.css: the design system's components.css is generated and the app copy
    // must equal the released copy (T-1177, tests/unit/designSystemCopy.test.ts).
    expect(read('base.css')).toMatch(/\.lf-toolbar\s*\{[^}]*align-items:\s*start/)
  })

  it('T-5111 a filter control is never narrower than 10 rem', () => {
    expect(read('base.css')).toMatch(/\.lf-toolbar\s*>\s*\.lf-field\s*\{[^}]*min-width:\s*10rem/)
  })

  it('T-5111 the search of a list stands first in the bar and takes the free space', () => {
    expect(read('base.css')).toMatch(/\.lf-toolbar__search\s*\{[^}]*flex:\s*1 1 16rem/)
  })
  it('T-5424 the choice field (RefPicker) counts as a labelled field of the bar: at the top, 10 rem at least', () => {
    const base = read('base.css')
    // Not sent to the bottom with the unlabelled controls.
    expect(base).toMatch(/\.lf-toolbar\s*>\s*:not\(\.lf-field\):not\(\.lf-refpicker\):not\(\.lf-toolbar__search\)\s*\{[^}]*align-self:\s*flex-end/)
    expect(base).toMatch(/\.lf-toolbar\s*>\s*\.lf-refpicker\s*\{[^}]*min-width:\s*10rem/)
    // The phone width: a row of its own, as a `.lf-field` of the bar.
    expect(base).toMatch(/@media \(max-width: 640px\) \{\s*\.lf-toolbar\s*>\s*\.lf-refpicker\s*\{\s*width:\s*100%/)
    // ... and its control fills that row, as the controls of the neighbours do.
    expect(base).toMatch(/\.lf-toolbar\s*>\s*\.lf-refpicker \.lf-refpicker__anchor\s*\{\s*flex:\s*1 1 auto/)
  })

  it('T-5424 a line under the choice field adds no width to the bar', () => {
    expect(read('base.css')).toMatch(/\.lf-toolbar\s*>\s*\.lf-refpicker\s*>\s*:not\(\.lf-refpicker__row\)\s*\{\s*width:\s*0;\s*min-width:\s*100%/)
  })

  it('T-5424 the two-line label band of the Audit log covers the choice field too', () => {
    const base = read('base.css')
    expect(base).toMatch(/\.audit-filters \.lf-toolbar > \.lf-refpicker \.lf-field[^{]*\{[^}]*grid-template-rows:\s*minmax\(36px, auto\) auto/)
    expect(base).toMatch(/\.audit-filters \.lf-toolbar > \.lf-refpicker \.lf-field > \.lf-label[^{]*\{[^}]*align-self:\s*end/)
  })
})

describe('the reading column of a page', () => {
  it('T-5100 the reading page type has its own column width (the measure of the text)', () => {
    // The compound class: `.lf-content` comes later in components.css and wins over a single class on equal
    // specificity, exactly as it did for the fluid column (T-1442).
    expect(read('base.css')).toMatch(
      /\.lf-content\.lf-content--reading\s*\{[^}]*max-width:\s*calc\(var\(--measure\)\s*\+\s*2\s*\*\s*var\(--space-8\)\)/,
    )
  })

  it('T-5100 the tokens of the reading column exist', () => {
    expect(read('tokens.css')).toMatch(/--measure:\s*64ch/)
  })
})
