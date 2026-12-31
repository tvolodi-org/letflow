/** T-5519: the walk BP-HR-31-hiring-ui (step U5b) read the employee of the run from `POST /entities/query` as
 *  `$.items[?entity_type=org_employee].record_id`. A row of the entity query carries no `entity_type` (only the
 *  answer of a module write does), so the selector named nothing and the step failed with 'no such field'.
 *
 *  Proved here: the three save paths of the step read the answer in the shape the server gives it
 *  (`lib/letflow/routers/entities.ex`, `entity_row_map`), and no other scenario names a row of an entity
 *  query (one with no join) by a key that such a row does not carry. */
import { readdirSync, readFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import { readPath } from '../e2e/uat-browser/format'

const DIR = resolve(__dirname, '../../../test/uat/browser')
const WALK = 'BP-HR-31-hiring-ui.json'
/** The keys of a row a selector can compare (`field_values` is an object, so no selector names it). */
const ROW_KEYS = ['record_id', 'deleted', 'entity_def_version', 'last_event_global_seq']

interface Step {
  id: string
  do?: { path?: string; body?: { join?: unknown } }
  expect?: { json?: Record<string, unknown> }
  save?: Record<string, string>
}

const stepsOf = (file: string): Step[] => {
  const raw = JSON.parse(readFileSync(join(DIR, file), 'utf8')) as { steps?: Step[]; cleanup?: Step[] }
  return [...(raw.steps ?? []), ...(raw.cleanup ?? [])]
}

describe('the rows of an entity query are named by a key they carry', () => {
  it(`${WALK} U5b reads the id, the code and the full name of the employee from the answer`, () => {
    const answer = {
      items: [
        {
          record_id: '13949cd1-cc2a-48ef-b734-0d22ea1ee3c3',
          field_values: { active: true, code: 'T-HR31-abc', full_name: 'Уат-HR31-abc Алия Сериковна' },
          deleted: false,
          entity_def_version: '587b40ec',
          last_event_global_seq: 21,
        },
      ],
      next_cursor: null,
    }
    const save = stepsOf(WALK).find((s) => s.id === 'U5b')?.save ?? {}
    const read = Object.fromEntries(Object.entries(save).map(([name, path]) => [name, readPath(answer, path)]))
    expect(read).toEqual({
      employee_id: '13949cd1-cc2a-48ef-b734-0d22ea1ee3c3',
      employee_code: 'T-HR31-abc',
      employee_full_name: 'Уат-HR31-abc Алия Сериковна',
    })
  })

  it('no scenario selects a row of an entity query by a key the row does not carry', () => {
    const wrong: string[] = []
    let read = 0
    for (const file of readdirSync(DIR).filter((f) => f.endsWith('.json'))) {
      for (const step of stepsOf(file)) {
        if (step.do?.path !== '/api/v1/entities/query' || step.do.body?.join) continue
        for (const path of [...Object.values(step.save ?? {}), ...Object.keys(step.expect?.json ?? {})]) {
          const selector = /^\$\.items\[\?([^\]]+)\]/.exec(path)
          if (!selector) continue
          read += 1
          const keys = selector[1]!.split('&').map((pair) => pair.split('=')[0]!)
          if (keys.some((key) => !ROW_KEYS.includes(key))) wrong.push(`${file} ${step.id}: ${path}`)
        }
      }
    }
    expect(read).toBeGreaterThan(0)
    expect(wrong).toEqual([])
  })
})
