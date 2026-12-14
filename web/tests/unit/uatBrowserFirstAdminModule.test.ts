/** T-4491: the browser scenario of the first administrator's module path (BP-TENANT-ADMIN-19, with BP-TENANT-ADMIN-02
 *  and BP-TENANT-ADMIN-03). The file itself is the test the nightly browser run plays; this file pins its contract:
 *  1. the file obeys the format page (the validator of the format module, the same one the guard of the folder runs);
 *  2. it walks the four steps of the owner's case: the Modules entry and the first-login hint are visible, one module
 *     is installed, the role the module's menu needs is taken on the Users screen, and the menu items appear;
 *  3. the rows of the map that the scenario covers name it (the link the catalog check will learn, T-4348 build task 6).
 */
import { readFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import { validateScenario, type Scenario } from '../e2e/uat-browser/format'

const ROOT = resolve(__dirname, '..', '..', '..')
const FILE = 'test/uat/browser/BP-TENANT-ADMIN-19-first-admin-installs-module.json'

function scenario(): Scenario {
  return JSON.parse(readFileSync(join(ROOT, FILE), 'utf8')) as Scenario
}

/** The words of one step, joined: what the robot is told to look for. */
function words(s: Scenario, id: string): string {
  const step = [...s.steps, ...s.cleanup].find((x) => x.id === id)
  return JSON.stringify(step ?? {})
}

describe('the browser scenario of the first administrator installs a module', () => {
  it('obeys the format page', () => expect(validateScenario(scenario())).toEqual([]))

  it('is named after the row it walks', () => {
    expect(FILE.split('/').pop()).toMatch(/^BP-[A-Z]+(-[A-Z]+)*-\d+-.+\.json$/)
    expect(scenario().bp_entry).toBe('BP-TENANT-ADMIN-19')
  })

  it('registers a throw-away TEST tenant and signs in as its first administrator', () => {
    const s = scenario()
    expect(s.steps.map((x) => x.id)).toEqual(['U1', 'U2', 'U3', 'U4', 'U5', 'U6', 'U7', 'U8', 'U9', 'U10', 'U11', 'U12'])
    expect(words(s, 'U2')).toContain('"Tenant type":"test"')
    expect(words(s, 'U6')).toContain('"Sign In"')
    expect(words(s, 'U7')).toContain('"Update password"')
  })

  it('sees the Modules entry and the first-login hint', () => {
    expect(words(scenario(), 'U8')).toContain('Your menu is almost empty. Three steps to see your modules:')
    expect(words(scenario(), 'U8')).toContain('Module lifecycle')
  })

  it('T-4513: the first administrator sees the company group and no platform tool', () => {
    const w = words(scenario(), 'U8')
    expect(w).toContain('"expect_visible":"Company administration"')
    expect(w).toContain('"expect_not_text":"Promotion Reviews"')
    expect(w).toContain('"expect_not_text":"DLQ"')
    expect(w).toContain('"expect_not_text":"Platform"')
  })

  it('installs one module', () => {
    const w = words(scenario(), 'U10')
    expect(w).toContain('install-assets')
    expect(w).toContain('confirm-dialog-confirm')
    expect(w).toContain('Module assets is installed.')
  })

  it('takes the role the module needs on the Users screen', () => {
    const w = words(scenario(), 'U11')
    expect(w).toContain('menu:Users')
    expect(w).toContain('"check":"Storekeeper"')
    expect(w).toContain('"Save changes"')
  })

  it('sees the menu items of the module', () => {
    const w = words(scenario(), 'U12')
    expect(w).toContain('Asset documents')
    expect(w).toContain('Asset balances')
  })

  it('purges the throw-away tenant at the end', () => {
    const s = scenario()
    expect(s.cleanup.map((x) => x.id)).toEqual(['c1', 'c2'])
    expect(words(s, 'c2')).toContain('/purge')
  })

  it('the rows of the map that the scenario covers name it', () => {
    const map = JSON.parse(readFileSync(join(ROOT, 'docs', 'bp', 'tenant-admin.json'), 'utf8')) as { id: string; browser_scenario?: string }[]
    for (const id of ['BP-TENANT-ADMIN-02', 'BP-TENANT-ADMIN-03', 'BP-TENANT-ADMIN-19']) {
      const row = map.find((r) => r.id === id)
      expect(row, `the row ${id} is in the map`).toBeTruthy()
      expect(row?.browser_scenario, `the row ${id} names the scenario`).toContain(FILE)
    }
  })
})
