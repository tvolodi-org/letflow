/** T-5503: the walk of the leave tab of the employee card (test/uat/browser/BP-HR-52-leave-ui.json)
 *  compares the ACCRUAL LINES of the months of service and their SUM with the screen.
 *
 *  The gap this file closes (REQ-954, AC7, the sync of 29 Dec 2026): the walk compared the earned
 *  days and the recalculated balance with the screen, but no accrual line and no sum of the lines.
 *  The sum of the accrual lines is the earned days of the answer (the server computes the earned
 *  days as the sum of the lines, lib/letflow/modules/hr/leave_movements.ex::accrual/1), and the sum
 *  of the recorded movements is the balance of the answer (the key `balance`).
 *
 *  The line is named by its DATE: the assignment of the card opens with the start date of the
 *  contract of the run (the first of January of the year before the run), and the line of a month is
 *  dated the first of the month after it, so the first line of the answer is the first of February of
 *  that year. The screen writes a date the way the language writes it (the Russian screen writes the
 *  day first), so the row of the screen carries `01-02-<year>`.
 */
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { describe, expect, it } from 'vitest'

const FILE = 'test/uat/browser/BP-HR-52-leave-ui.json'
type Step = {
  id: string
  actor?: string
  says?: string
  do?: { api?: string; path?: string; body?: unknown }
  expect?: { status?: number }
  save?: Record<string, string>
  skip_if?: { var: string; equals?: string; not_equals?: string }
  ui?: Record<string, unknown>[]
}
const scenario = JSON.parse(readFileSync(resolve(__dirname, '../../..', FILE), 'utf8')) as {
  steps: Step[]
}
const step = (id: string): Step => {
  const found = scenario.steps.find((s) => s.id === id)
  if (!found) throw new Error(`the step ${id} is not in the file`)
  return found
}
const verbsOf = (id: string): Record<string, unknown>[] => step(id).ui ?? []

describe(`${FILE}: the walk compares the accrual lines and their sum with the screen`, () => {
  it('gives the card an assignment before the leave steps (the accrual starts at the assignment)', () => {
    const hiring = scenario.steps.filter((s) => /^H\d/.test(s.id)).map((s) => s.id)
    expect(hiring).toEqual(['H1', 'H2', 'H3', 'H4', 'H5', 'H6'])
    const ids = scenario.steps.map((s) => s.id)
    expect(ids.indexOf('H6')).toBeLessThan(ids.indexOf('U1'))
    expect(ids.indexOf('H6')).toBeLessThan(ids.indexOf('U5'))
  })

  it('reads the balance with the accrual lines of the months of service', () => {
    expect(step('U1').do?.path).toBe('/api/v1/modules/hr/employees/${employee_card_id}/leave-balance?accrual=months')
  })

  it('names the first accrual line of the answer by its date and keeps its days', () => {
    expect(step('U1').save?.accrual_line_days).toBe('$.accrual[?date=${previous_month_year}-02-01].days')
  })

  it('compares the line with the row of the screen: the date of the first month of service and the days of the answer', () => {
    const rows = verbsOf('U2').flatMap((v) => (typeof v.expect_row === 'string' ? [v.expect_row] : []))
    expect(rows).toContain('01-02-${previous_month_year}')
    expect(rows).toContain('${accrual_line_days}')
  })

  it('compares the second month of service with the screen, and skips the step when the card has one month only', () => {
    const rows = verbsOf('U2b').flatMap((v) => (typeof v.expect_row === 'string' ? [v.expect_row] : []))
    expect(rows).toEqual(['01-03-${previous_month_year}'])
    expect(step('U2b').skip_if).toEqual({ var: 'previous_month', equals: '1' })
  })

  it('compares the sum of the lines with the screen: the earned days and the sum of the recorded movements', () => {
    expect(step('U1').save?.earned_days).toBe('$.earned')
    expect(step('U1').save?.movements_sum).toBe('$.balance')
    const texts = verbsOf('U2').flatMap((v) => (typeof v.expect_visible === 'string' ? [v.expect_visible] : []))
    expect(texts).toContain('${earned_days}')
    expect(texts).toContain('${movements_sum}')
  })

  it('compares the sum of the lines again after the correction of the run', () => {
    expect(step('U4b').save?.correction_recorded).toBe('$.balance')
    const texts = verbsOf('U4c').flatMap((v) => (typeof v.expect_visible === 'string' ? [v.expect_visible] : []))
    expect(texts).toContain('${correction_recorded}')
  })
})
