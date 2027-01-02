/** REQ-970 slice E (the design of 1 Jan 2027): the style points of the purchase request form, held in
 *  web/src/styles/base.css — on a phone the pickers of the form take the whole width of the row (like the
 *  pickers of the maintenance screens, T-5408), and neither the last field of a section nor the button that
 *  adds a line touches the rule under it: the blocks of the form keep the normal gap of a section (16 px).
 *  jsdom has no layout, so the stylesheet carries the rules and the screenshots carry the proof of the
 *  pixels. */
import { describe, expect, it } from 'vitest'
import { readFileSync } from 'node:fs'
import path from 'node:path'

const css = readFileSync(path.resolve(__dirname, '../../../styles/base.css'), 'utf-8')

describe('the style of the pickers of the purchase request form', () => {
  it('gives every picker of the form the whole width of the row on a phone', () => {
    expect(css).toMatch(
      /@media \(max-width: 640px\) \{\s*\.lf-procurement \.lf-form__row > \.lf-refpicker \{ width: 100%; \}\s*\}/,
    )
  })

  it('keeps the normal gap of a section between the two sections of the form', () => {
    expect(css).toMatch(
      /\.lf-procurement > \.lf-form__section \+ \.lf-form__section \{ margin-top: var\(--space-4\); \}/,
    )
  })

  it('keeps the same gap between the button that adds a line and the rule under it', () => {
    expect(css).toMatch(/\.lf-procurement > \.lf-form__actions \{ margin-top: var\(--space-4\); \}/)
  })
})
