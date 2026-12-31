/** T-5590: an order of a series that counts per year (К, П) is approved only in the year of its order date
 *  (lib/letflow/modules/hr/orders.ex, `order_date_outside_period`). The scenarios dated such an order with
 *  `previous_month_year`, which names the year before in January: the night of 1 Jan 2027 was red.
 */
import { readdirSync, readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import { runYearVars } from '../e2e/uat-browser/format'

const dir = resolve(__dirname, '../../../test/uat/browser')
/** The kinds of the series К and П (lib/letflow/modules/hr/order_kinds.ex); Л/С has no period. */
const PER_YEAR = ['bonus', 'leave', 'transfer', 'weekend_work', 'overtime', 'business_trip']

type Step = { id: string; do?: { method?: string; path?: string; body?: { kind?: string; order_date?: string } } }

describe('the order date of a per-year series in the browser scenarios', () => {
  it('run_year is the year of the day in the tenant zone, also in the night of New Year', () => {
    expect(runYearVars(new Date('2026-12-31T18:59:59Z'))).toEqual({ run_year: '2026' })
    expect(runYearVars(new Date('2026-12-31T19:00:00Z'))).toEqual({ run_year: '2027' })
    expect(runYearVars(new Date('2027-01-15T12:00:00Z'))).toEqual({ run_year: '2027' })
  })

  it('every API step that creates such an order dates it in the year of the run', () => {
    const dated: string[] = []
    const wrong: string[] = []
    for (const file of readdirSync(dir).filter((f) => f.endsWith('.json'))) {
      const scenario = JSON.parse(readFileSync(resolve(dir, file), 'utf8')) as { steps?: Step[] }
      for (const step of scenario.steps ?? []) {
        const { path, body } = step.do ?? {}
        if (path !== '/api/v1/modules/hr/orders' || !body?.order_date || !PER_YEAR.includes(body.kind ?? '')) continue
        dated.push(`${file} ${step.id}`)
        if (!body.order_date.startsWith('${run_year}-')) wrong.push(`${file} ${step.id}: ${body.order_date}`)
      }
    }
    expect(dated).toContain('BP-HR-22-cancel-order-ui.json U1')
    expect(wrong).toEqual([])
  })
})
