/** T-4506: the browser scenario of the module install order (BP-TENANT-ADMIN-19). The file itself is the test the
 *  nightly browser run plays; this file pins its contract:
 *  1. the file obeys the format page (the validator of the format module, the same one the guard of the folder runs);
 *  2. it walks the owner's case: a throw-away TEST tenant, the refusal that names the missing module, and the
 *     installs in the right order, each with the notification that names the module;
 *  3. the row of the map that the scenario covers names it (the link the catalog check will learn, T-4348 build task 6);
 *  4. the assumption the run rests on is still true in the product: the default modules of a new tenant carry every
 *     dependency of assets (so its install succeeds) and do NOT carry assets (so the install of maintenance is
 *     refused and the message names what is missing).
 */
import { readFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import { validateScenario, type Scenario } from '../e2e/uat-browser/format'

const ROOT = resolve(__dirname, '..', '..', '..')
const FILE = 'test/uat/browser/BP-TENANT-ADMIN-19-install-modules-in-order.json'

function scenario(): Scenario {
  return JSON.parse(readFileSync(join(ROOT, FILE), 'utf8')) as Scenario
}

/** The words of one step, joined: what the robot is told to look for. */
function words(s: Scenario, id: string): string {
  const step = [...s.steps, ...s.cleanup].find((x) => x.id === id)
  return JSON.stringify(step ?? {})
}

/** The `depends_on` of a product module, as its manifest declares it. */
function dependsOn(id: string): string[] {
  const src = readFileSync(join(ROOT, 'lib', 'letflow', 'modules', id, `${id}.ex`), 'utf8')
  const m = /^\s*depends_on:\s*\[([^\]]*)\]/m.exec(src)
  return (m?.[1] ?? '')
    .split(',')
    .map((x) => x.trim().replace(/"/g, ''))
    .filter(Boolean)
}

/** The default modules of a new tenant (the provisioner's own setting). */
function defaultModules(): string[] {
  const src = readFileSync(join(ROOT, 'lib', 'letflow', 'tenant_provisioner', 'config.ex'), 'utf8')
  const m = /@default_modules\s+\[([^\]]*)\]/.exec(src)
  return (m?.[1] ?? '')
    .split(',')
    .map((x) => x.trim().replace(/"/g, ''))
    .filter(Boolean)
}

/** The dependency closure of a list of modules: what a new tenant really carries. */
function closure(ids: string[]): Set<string> {
  const out = new Set<string>(ids)
  const visit = (id: string): void => {
    for (const d of dependsOn(id)) {
      if (out.has(d)) continue
      out.add(d)
      visit(d)
    }
  }
  ids.forEach(visit)
  return out
}

describe('the browser scenario of the module install order', () => {
  it('obeys the format page', () => expect(validateScenario(scenario())).toEqual([]))

  it('is named after the row it walks', () => {
    expect(FILE.split('/').pop()).toMatch(/^BP-[A-Z]+(-[A-Z]+)*-\d+-.+\.json$/)
    expect(scenario().bp_entry).toBe('BP-TENANT-ADMIN-19')
  })

  it('registers a throw-away TEST tenant and purges it at the end', () => {
    const s = scenario()
    expect(words(s, 'U2')).toContain('"Tenant type":"test"')
    expect(s.cleanup.map((x) => x.id)).toEqual(['c1', 'c2'])
    expect(words(s, 'c2')).toContain('/purge')
  })

  it('tries the module whose dependency is missing and reads the refusal that names it', () => {
    const w = words(scenario(), 'U10')
    expect(w).toContain('install-maintenance')
    expect(w).toContain('confirm-dialog-confirm')
    expect(w).toContain('Maintenance needs:')
    expect(w).toContain('Assets. Install the missing ones, in this order.')
    expect(w).toContain('Module maintenance is installed.')
  })

  it('installs in the right order and each install tells its result', () => {
    const assets = words(scenario(), 'U12')
    expect(assets).toContain('install-assets')
    expect(assets).toContain('Module assets is installed.')
    const maintenance = words(scenario(), 'U13')
    expect(maintenance).toContain('install-maintenance')
    expect(maintenance).toContain('Module maintenance is installed.')
  })

  it('the row of the map that the scenario covers names it', () => {
    const map = JSON.parse(readFileSync(join(ROOT, 'docs', 'bp', 'tenant-admin.json'), 'utf8')) as { id: string; browser_scenario?: string }[]
    const row = map.find((r) => r.id === 'BP-TENANT-ADMIN-19')
    expect(row, 'the row BP-TENANT-ADMIN-19 is in the map').toBeTruthy()
    expect(row?.browser_scenario, 'the row names the scenario').toContain(FILE)
  })

  it('the assumption of the run still holds: the default set carries the dependencies of assets, and not assets', () => {
    const defaults = defaultModules()
    expect(defaults).toContain('stock')
    expect(defaults).not.toContain('assets')
    const carried = closure(defaults)
    for (const d of dependsOn('assets')) expect(carried.has(d), `a new tenant carries ${d}`).toBe(true)
    // Maintenance needs assets, and assets is not there: the refusal of the run is the one of the product.
    expect(dependsOn('maintenance')).toEqual(['assets'])
    expect(carried.has('assets')).toBe(false)
  })
})
