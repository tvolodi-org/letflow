/** REQ-970 slice D (the design of 1 Jan 2027): the style point of the maintenance pickers, held in
 *  web/src/styles/base.css — on a phone the meter of a reading and the class of the card take the whole
 *  width of the row of the form, like the pickers that stand alone in a form section do. jsdom has no
 *  layout, so the stylesheet carries the rule and the screenshots carry the proof of the pixels. */
import { describe, expect, it } from 'vitest'
import { readFileSync } from 'node:fs'
import path from 'node:path'

const css = readFileSync(path.resolve(__dirname, '../../../styles/base.css'), 'utf-8')

describe('the style of the pickers of the maintenance screens', () => {
  it('gives the meter of a reading and the class of the card the whole width of the row on a phone', () => {
    expect(css).toMatch(
      /@media \(max-width: 640px\) \{\s*\.lf-meters \.lf-form__row > \.lf-refpicker,\s*\.lf-cardclass \.lf-form__row > \.lf-refpicker \{ width: 100%; \}\s*\}/,
    )
  })
})
