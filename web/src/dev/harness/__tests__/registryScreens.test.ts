// @vitest-environment node
/**
 * T-5440: the screen registry of the harness is split into one file per module (`web/src/dev/harness/screens/`).
 * This proves what the split claims:
 *   - the registry holds every screen the fixtures define and nothing else: no screen was lost in the join;
 *   - it holds as many screens as the trunk held before the split (the number a new screen updates);
 *   - every registered screen comes from the file of a module, and the screens of the HR module live in the
 *     HR file: a new HR screen is registered in the HR file alone.
 */
import { describe, expect, it } from 'vitest'
import { HARNESS_SCREENS } from '../registry'
import { MODULE_SCREENS } from '../screens'
import type { HarnessScreen } from '../types'

/** The screens the trunk held before the split (T-5440). A screen added later updates this number. */
const SCREENS_BEFORE_THE_SPLIT = 1338

/** Every fixture file of the harness: the screens they export are the screens the registry must hold. */
const FIXTURE_FILES = import.meta.glob<Record<string, unknown>>([
  '../fixtures/*.tsx',
  '../fixtures/*.ts',
  '../*.tsx',
  '../*.ts',
])

/** The names of the screens every fixture file exports (a fixture that exports the same screens twice counts
 *  them once: the registry holds one screen per name). */
async function fixtureScreenNames(): Promise<string[]> {
  const names = new Set<string>()
  for (const path of Object.keys(FIXTURE_FILES)) {
    const fixture = await FIXTURE_FILES[path]()
    for (const value of Object.values(fixture)) {
      if (!Array.isArray(value)) continue
      for (const item of value) {
        if (item && typeof item === 'object' && 'name' in item && 'render' in item) {
          names.add((item as HarnessScreen).name)
        }
      }
    }
  }
  return [...names].sort()
}

describe('the screen registry of the harness', () => {
  it('holds every screen the fixtures define and nothing else', async () => {
    expect(Object.keys(HARNESS_SCREENS).sort()).toEqual(await fixtureScreenNames())
  })

  it('holds as many screens as the trunk held before the split', () => {
    expect(Object.keys(HARNESS_SCREENS)).toHaveLength(SCREENS_BEFORE_THE_SPLIT)
  })

  it('registers every screen of a module and no screen twice', () => {
    const registered = Object.keys(HARNESS_SCREENS).sort()
    const fromModules = Object.values(MODULE_SCREENS).flat().map(s => s.name).sort()
    expect(fromModules).toEqual(registered)
  })

  it('keeps the screens of the HR module in the HR file', () => {
    const hrNames = new Set(MODULE_SCREENS.hr.map(s => s.name))
    const hrScreens = Object.keys(HARNESS_SCREENS).filter(name => name.startsWith('hr-'))
    expect(hrScreens.length).toBeGreaterThan(0)
    for (const name of hrScreens) {
      expect(hrNames.has(name)).toBe(true)
    }
    for (const [module, screens] of Object.entries(MODULE_SCREENS)) {
      if (module === 'hr') continue
      expect(screens.filter(s => s.name.startsWith('hr-'))).toEqual([])
    }
  })
})
