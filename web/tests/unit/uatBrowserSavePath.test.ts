/** T-5434: the walk file of the change (BP-PLATFORM-54) and the driver that plays it.
 *
 *  The driver substitutes the variables of the run in the PATH of a step and in the path of a SAVE
 *  (`web/tests/e2e/uat-browser/driver.ts`: `const at = subst(path, vars)`), but it reads the path of an
 *  `expect.json` RAW (`const wants = step.expect?.json`). A claim about a value of the run (the id of
 *  the copy the run made) can therefore only be written as the path of a save: the path is substituted,
 *  and a path the answer does not carry fails the step ('no such field').
 *
 *  Two things are proved here, over the file of the change:
 *  1. no `expect.json` of the file holds a variable of the run - the rule 5 of the walk check of the
 *     team (`engine/browser_walk.py`, the driver it names);
 *  2. the save path of the file is read by the driver's own reader: it names the copy of THIS run and
 *     reads nothing when the answer names another definition.
 */
import { readFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import { readPath, subst } from '../e2e/uat-browser/format'

const ROOT = resolve(__dirname, '..', '..', '..')
const FILE = join(ROOT, 'test', 'uat', 'browser', 'BP-PLATFORM-54-process-binding-ui.json')

const COPY_ID = '11111111-1111-4111-8111-111111111111'
const OTHER_ID = '22222222-2222-4222-8222-222222222222'

interface Step {
  id: string
  expect?: { json?: Record<string, unknown> }
  save?: Record<string, string>
}

function steps(): Step[] {
  const raw = JSON.parse(readFileSync(FILE, 'utf8')) as { steps: Step[] }
  return raw.steps
}

describe('the walk file of T-5434 is read by the driver that plays it', () => {
  it('no expect.json of the file holds a variable of the run (the driver reads it raw)', () => {
    for (const step of steps()) {
      for (const [path, want] of Object.entries(step.expect?.json ?? {})) {
        expect(`${step.id}: ${path} = ${String(want)}`).not.toMatch(/\$\{[^}]*\}/)
      }
    }
  })

  it('the save path of U5 is substituted and read: it names the copy of THIS run and reads nothing else', () => {
    const step = steps().find((s) => s.id === 'U5')
    const path = step?.save?.bound_def_id
    expect(path).toBeTruthy()
    const answer = {
      items: [{ standard_key: 'stock_receipt', definition_id: COPY_ID, based_on_key: 'stock_receipt' }],
    }
    // the driver substitutes the variables of the run in the path of a save
    expect(subst(path!, { copy_def_id: COPY_ID })).toBe(
      `$.items[?definition_id=${COPY_ID}].definition_id`,
    )
    // the answer carries the binding of THIS run's copy: the path reads its id
    expect(readPath(answer, subst(path!, { copy_def_id: COPY_ID }))).toBe(COPY_ID)
    // an answer that names another definition carries nothing: the step fails ('no such field')
    expect(readPath(answer, subst(path!, { copy_def_id: OTHER_ID }))).toBeUndefined()
  })

  it('the refusal of U7 changed nothing: U8 saves the same path', () => {
    const u5 = steps().find((s) => s.id === 'U5')?.save?.bound_def_id
    const u8 = steps().find((s) => s.id === 'U8')?.save?.bound_def_id
    expect(u8).toBe(u5)
  })

  it('the step that reads the definition the binding names carries the id the binding carried', () => {
    const u5b = steps().find((s) => s.id === 'U5b')
    const call = u5b?.expect?.json
    expect(u5b).toBeTruthy()
    // the id of the definition is a value of the run: it goes into the path of the step, never into an expect.json
    expect(call).toEqual({ '$.name': 'stock_receipt-copy', '$.status': 'DRAFT' })
  })
})
