/** T-5791: the walk BP-STOCK-09-10-count-order-ui seeds its count with a receipt made in the form. At the width of the
 *  walk (1440) the lines card is in the line-by-line mode: the typed line is a DRAFT and joins the document only on
 *  "Save and close". Without that click "Save draft" refuses the blank line of the document ("1 line has errors")
 *  and step W3 waits for "Discard" for ever. */
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import { linesMessages } from '@/components/ui/lines/linesMessages'

const FILE = 'test/uat/browser/BP-STOCK-09-10-count-order-ui.json'
type Verbs = Record<string, unknown>
const scenario = JSON.parse(readFileSync(resolve(__dirname, '../../..', FILE), 'utf8')) as {
  steps: { id: string; ui?: Verbs[] }[]
}
const verbs = scenario.steps.flatMap((s) => (s.ui ?? []).map((v) => ({ step: s.id, v })))

describe(`${FILE}: the line of the receipt is saved into it before the receipt is saved`, () => {
  it('"Save and close", then the count of one line, stand between the typed line and "Save draft"', () => {
    const added = verbs.findIndex((x) => x.v.click === linesMessages.en.add)
    const saved = verbs.findIndex((x) => x.v.click === 'Save draft')
    expect(added).toBeGreaterThanOrEqual(0)
    expect(saved).toBeGreaterThan(added)
    const between = verbs.slice(added, saved).map((x) => x.v)
    const fills = between.flatMap((v, i) => ('fill' in v ? [i] : []))
    expect(fills.length).toBeGreaterThan(0)
    const close = between.findIndex((v) => v.click === linesMessages.en.saveClose)
    const count = linesMessages.en.count.replace('{n}', '1').replace('{max}', '1000')
    expect(close).toBeGreaterThan(fills[fills.length - 1]!)
    expect(between.findIndex((v) => v.expect_visible === count)).toBeGreaterThan(close)
  })
})
