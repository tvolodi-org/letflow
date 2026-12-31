/** REQ-970: the two shared style points of the picker page, held in web/src/styles/base.css: on a phone the
 *  field is as wide as the other fields of the form, and every row of the open list has the same space above
 *  and below its text. */
import { describe, expect, it } from 'vitest'
import { readFileSync } from 'node:fs'
import path from 'node:path'

const css = readFileSync(path.resolve(__dirname, '../../../styles/base.css'), 'utf-8')

describe('the shared style of the picker', () => {
  it('lets the field fill the row on a phone', () => {
    expect(css).toMatch(/@media \(max-width: 640px\) \{\s*\.lf-refpicker__anchor \{ flex: 1 1 auto; \}\s*\}/)
  })

  it('gives every row of the list the same space above and below', () => {
    expect(css).toMatch(/\.lf-refpicker__pop \.lf-ref-opt \{ padding-block: var\(--space-2\); \}/)
  })
})
