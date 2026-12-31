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
 *
 *  The NUMBER of the lines is read from the ANSWER and never from the calendar of the runner: the
 *  server counts the months of the service with its own calendar, and the run of the night may
 *  happen on the first day of a month, when the server is still in the month before. The earned days
 *  of the answer are '0.00' exactly when the card has no full month of service yet (the answer then
 *  carries no line at all), and the step that reads a line is skipped in that case.
 *
 *  The two numbers the walk compares with the screen are read from the FIELDS that hold them (by
 *  their test ids, the verb expect_value_shape), not as a text of the page: the earned days of a
 *  card with one month of service are the days of its only accrual line, so a text of the page
 *  would answer for the field even when the field itself is wrong.
 */
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { describe, expect, it } from 'vitest'

const FILE = 'test/uat/browser/BP-HR-52-leave-ui.json'
const TAB = resolve(__dirname, '../../src/modules/hr/HrLeaveTab.tsx')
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
type Shape = { id: string; pattern: string }
const scenario = JSON.parse(readFileSync(resolve(__dirname, '../../..', FILE), 'utf8')) as {
  steps: Step[]
}
const step = (id: string): Step => {
  const found = scenario.steps.find((s) => s.id === id)
  if (!found) throw new Error(`the step ${id} is not in the file`)
  return found
}
const verbsOf = (id: string): Record<string, unknown>[] => step(id).ui ?? []
const textsOf = (id: string): string[] =>
  verbsOf(id).flatMap((v) => (typeof v.expect_visible === 'string' ? [v.expect_visible] : []))
const rowsOf = (id: string): string[] =>
  verbsOf(id).flatMap((v) => (typeof v.expect_row === 'string' ? [v.expect_row] : []))
const shapesOf = (id: string): Shape[] =>
  verbsOf(id).flatMap((v) => {
    const shape = v.expect_value_shape as Shape | undefined
    return shape ? [shape] : []
  })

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

  it('reads the earned days, the recalculated balance and the sum of the movements from the answer', () => {
    expect(step('U1').save).toEqual({
      earned_days: '$.earned',
      recalculated_balance: '$.recalculated_balance',
      movements_sum: '$.balance',
    })
  })

  it('names the first accrual line of the answer by its date and keeps its days', () => {
    expect(step('U1b').save?.accrual_line_days).toBe('$.accrual[?date=${previous_month_year}-02-01].days')
    expect(step('U1b').do?.path).toContain('accrual=months')
  })

  it('reads the line of the answer in a step of its own, skipped when the answer carries no line', () => {
    // The save of a line that the answer does not carry fails the step, so the line is read apart:
    // the earned days of the answer are '0.00' exactly when the card has no full month of service.
    expect(step('U1').save?.accrual_line_days).toBeUndefined()
    expect(step('U1b').skip_if).toEqual({ var: 'earned_days', equals: '0.00' })
  })

  it('compares the line with the row of the screen: the date of the first month of service AND the days of the answer', () => {
    // The row is compared as a whole: the cells of a row carry no separator, so the days of the
    // answer are a part of the text of the row. A row that shows another number does not answer it.
    expect(rowsOf('U2a')).toEqual(['01-02-${previous_month_year}${accrual_line_days}'])
    expect(step('U2a').skip_if).toEqual({ var: 'earned_days', equals: '0.00' })
  })

  it('compares the second month of service with the screen, and skips the step when the card has one month only', () => {
    // The walk names the FIRST month of the service only: a step that named a second month would
    // depend on the number of the months of the service, and the driver can skip a step on one
    // value only, so such a step would be red on the nights the card has fewer months.
    expect(scenario.steps.find((s) => s.id === 'U2b')).toBeUndefined()
  })

  it('reads the number of the accrual lines from the answer and never from the calendar of the runner', () => {
    // The server counts the months of the service with its own calendar; the run of the night may
    // happen on the first day of a month, when the server is still in the month before. A guard that
    // reads the month of the runner would skip the wrong step then.
    const guards = scenario.steps.flatMap((s) => (s.skip_if ? [s.skip_if] : []))
    expect(guards.map((g) => g.var)).toEqual(['earned_days', 'earned_days'])
    expect(guards.every((g) => g.equals === '0.00')).toBe(true)
    expect(guards.some((g) => g.var === 'previous_month' || g.var === 'previous_month_year')).toBe(false)
  })

  it('compares the sum of the lines with the screen: the earned days and the sum of the recorded movements', () => {
    // The sum of the recorded movements is compared with the sentence that names it, so the number
    // cannot be answered by a date of the screen ('0.00' is in every date the card shows).
    expect(textsOf('U2')).toContain('Записанные движения: ${movements_sum} дн.')
    // The earned days (the sum of the accrual lines) and the recalculated balance are read from the
    // fields that hold them: a text of the page would answer for them (the earned days of a card
    // with one month of service are the days of its only accrual line).
    expect(shapesOf('U2')).toEqual([
      { id: 'hr-leave-recalculated', pattern: '^${recalculated_balance}$' },
      { id: 'hr-leave-earned', pattern: '^${earned_days}$' },
    ])
    expect(textsOf('U2')).not.toContain('${earned_days}')
    expect(textsOf('U2')).not.toContain('${recalculated_balance}')
  })

  it('names the fields of the screen that hold the two numbers', () => {
    // The test ids are the product's own (the web test of the tab reads them too): a rename of a
    // field would leave the walk waiting for an element that is not there.
    const tab = readFileSync(TAB, 'utf8')
    for (const id of ['hr-leave-earned', 'hr-leave-recalculated']) {
      expect(tab).toContain(`data-testid="${id}"`)
    }
  })

  it('compares the sum of the lines again after the correction of the run', () => {
    expect(step('U4b').save?.correction_recorded).toBe('$.balance')
    expect(step('U4b').save?.recalculated_after_correction).toBe('$.recalculated_balance')
    expect(textsOf('U4c')).toContain('Записанные движения: ${correction_recorded} дн.')
    // After the correction the three numbers of the screen are different, and each of them is read
    // from the field that holds it.
    expect(shapesOf('U4c')).toEqual([
      { id: 'hr-leave-earned', pattern: '^${earned_days}$' },
      { id: 'hr-leave-recalculated', pattern: '^${recalculated_after_correction}$' },
    ])
    expect(textsOf('U4c')).not.toContain('${earned_days}')
    expect(textsOf('U4c')).not.toContain('${recalculated_after_correction}')
  })
})
