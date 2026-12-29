// @vitest-environment jsdom
/**
 * T-5440: the screen registry of the harness is split into one file per module (`web/src/dev/harness/screens/`).
 * This proves what the split claims:
 *   - the registry holds every screen the fixtures define and nothing else: no screen was lost in the join;
 *   - it holds as many screens as the trunk held before the split (a screen added later updates the number);
 *   - the screens of the HR fixtures are registered by the HR file alone: a new HR screen is registered in the
 *     HR file and in no other;
 *   - the four names that two fixtures define still show the screen the trunk showed.
 */
import { describe, expect, it } from 'vitest'
import { HARNESS_SCREENS } from '../registry'
import { MODULE_SCREENS } from '../screens'
import type { HarnessScreen } from '../types'

/** The screens the trunk held before the split (T-5440): the registry of origin/main holds 1342 names in 1346
 *  registrations - four names are registered twice there (the list-detail slice 5 and the fixtures of their own
 *  page), every other name once. The split holds the same 1342 names in the same 1346 registrations. A screen
 *  added later updates these two numbers. */
const SCREENS_BEFORE_THE_SPLIT = 1342
/** The registrations of the split: the four names that two fixtures define are registered twice, so there are
 *  four more registrations than screens. `verify-certificate` is one of them NOT: the trunk held that screen
 *  inline in its registry.tsx and the split holds the same screen in the public-pages fixture, once each. */
const REGISTRATIONS_BEFORE_THE_SPLIT = 1346
/** The four names that two fixtures define (the list-detail slice 5 and the fixtures of their own page). */
const DOUBLE_SCREENS = ['module-rollouts', 'module-rollouts-halted', 'tasks-inbox', 'tasks-inbox-post']

/** Every fixture file of the harness: the screens they export are the screens the registry must hold. */
const FIXTURE_FILES = import.meta.glob<Record<string, unknown>>([
  '../fixtures/*.tsx',
  '../fixtures/*.ts',
  '../*.tsx',
  '../*.ts',
])

/** The screens every fixture file exports, by file. A fixture exports its screens as an array or as one
 *  screen; a fixture that exports the same screens twice (the hr fixture does) is counted once per file:
 *  the registry holds one screen per name. */
async function screensByFixture(): Promise<Map<string, HarnessScreen[]>> {
  const byFile = new Map<string, HarnessScreen[]>()
  const isScreen = (item: unknown): item is HarnessScreen =>
    !!item && typeof item === 'object' && 'name' in item && 'render' in item
  for (const [path, load] of Object.entries(FIXTURE_FILES)) {
    const fixture = await load()
    const screens: HarnessScreen[] = []
    for (const value of Object.values(fixture)) {
      if (Array.isArray(value)) {
        for (const item of value) if (isScreen(item)) screens.push(item)
      } else if (isScreen(value)) {
        screens.push(value)
      }
    }
    byFile.set(path, screens)
  }
  return byFile
}

describe('the screen registry of the harness', () => {
  it('holds every screen the fixtures define', async () => {
    const byFile = await screensByFixture()
    const missing: string[] = []
    for (const screens of byFile.values()) {
      for (const screen of screens) if (!HARNESS_SCREENS[screen.name]) missing.push(screen.name)
    }
    expect(missing).toEqual([])
  })

  it('holds as many screens as the trunk held before the split', () => {
    expect(Object.keys(HARNESS_SCREENS)).toHaveLength(SCREENS_BEFORE_THE_SPLIT)
  })

  it('registers the screens of the modules and every screen once but the four the trunk defined twice', () => {
    const registrations = Object.values(MODULE_SCREENS).flat()
    expect(registrations).toHaveLength(REGISTRATIONS_BEFORE_THE_SPLIT)
    const counts = new Map<string, number>()
    for (const screen of registrations) counts.set(screen.name, (counts.get(screen.name) ?? 0) + 1)
    expect([...counts].filter(([, n]) => n > 1).map(([name]) => name).sort()).toEqual([...DOUBLE_SCREENS].sort())
    expect(new Set(registrations.map(s => s.name))).toEqual(new Set(Object.keys(HARNESS_SCREENS)))
  })

  it('shows the screen the trunk showed for the names that two fixtures define', () => {
    expect(HARNESS_SCREENS['tasks-inbox'].initialPath).toBe('/tasks')
    expect(HARNESS_SCREENS['tasks-inbox-post'].initialPath).toBe('/tasks')
    expect(HARNESS_SCREENS['module-rollouts'].initialPath).toBe('/admin/module-rollouts')
    expect(HARNESS_SCREENS['module-rollouts-halted'].initialPath).toBe('/admin/module-rollouts?rollout=r-halt')
    // the trunk held `verify-certificate` inline in its registry.tsx; the split holds the same screen in the
    // public-pages fixture, once
    expect(HARNESS_SCREENS['verify-certificate'].initialPath).toBe('/verify/demo-handle')
    expect(HARNESS_SCREENS['verify-certificate'].routePattern).toBe('/verify/:handle')
  })

  it('keeps the screens of the HR fixtures in the HR file', async () => {
    const byFile = await screensByFixture()
    const hrFiles = [...byFile.keys()].filter(path => /^\.\.\/fixtures\/hr[^/]*\.(tsx|ts)$/.test(path))
    expect(hrFiles.length).toBeGreaterThan(0)
    const hrNames = new Set(MODULE_SCREENS.hr.map(s => s.name))
    for (const path of hrFiles) {
      for (const screen of byFile.get(path) ?? []) {
        expect(hrNames.has(screen.name)).toBe(true)
      }
    }
    // and the HR file holds no screen of another module
    const otherNames = new Set<string>()
    for (const [path, screens] of byFile) {
      if (hrFiles.includes(path)) continue
      for (const screen of screens) otherNames.add(screen.name)
    }
    for (const screen of MODULE_SCREENS.hr) {
      expect(otherNames.has(screen.name)).toBe(false)
    }
  })
})
