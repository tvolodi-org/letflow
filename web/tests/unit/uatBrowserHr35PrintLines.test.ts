/** T-5469: the walk BP-HR-35-contract-and-z2-print-ui makes its receipt and its issue in the form. At the width of
 *  the walk (1440) the lines card is in the line-by-line mode: what is typed there is a DRAFT of a line, and it joins
 *  the document only on "Save and close". The walk saved the document without that click, so the save was refused
 *  ("1 line has errors") and the step waited for "Discard" for ever. */
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import { linesMessages } from '@/components/ui/lines/linesMessages'

const FILE = 'test/uat/browser/BP-HR-35-contract-and-z2-print-ui.json'
type Verbs = Record<string, unknown>
const scenario = JSON.parse(readFileSync(resolve(__dirname, '../../..', FILE), 'utf8')) as {
  steps: { id: string; ui?: Verbs[] }[]
}
const verbs = scenario.steps.flatMap((s) => (s.ui ?? []).map((v) => ({ step: s.id, v })))
const clicks = (label: string) => verbs.flatMap((x, i) => (x.v.click === label ? [i] : []))

describe(`${FILE}: the line of a document is saved into it before the document is saved`, () => {
  const added = clicks(linesMessages.en.add)
  const saved = clicks('Save draft')

  it('adds one line to the receipt and one to the issue', () => {
    expect(added.map((i) => verbs[i]!.step)).toEqual(['R2', 'I2'])
    expect(saved.map((i) => verbs[i]!.step)).toEqual(['R3', 'I3'])
  })

  it.each([0, 1])('document %i: "Save and close", then the count of one line, stand before "Save draft"', (n) => {
    const between = verbs.slice(added[n], saved[n]).map((x) => x.v)
    const close = between.findIndex((v) => v.click === linesMessages.en.saveClose)
    const count = linesMessages.en.count.replace('{n}', '1').replace('{max}', '1000')
    expect(close).toBeGreaterThan(between.findIndex((v) => 'fill' in v))
    expect(between.findIndex((v) => v.expect_visible === count)).toBeGreaterThan(close)
  })
})
