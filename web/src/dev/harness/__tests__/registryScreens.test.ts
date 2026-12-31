// @vitest-environment jsdom
/**
 * T-5440: the screen registry of the harness is split into one file per module (`web/src/dev/harness/screens/`).
 * This proves what the split claims:
 *   - the registry holds every screen the fixtures define: no screen was lost in the split;
 *   - the join of the modules loses nothing: the registry holds every name the modules register;
 *   - every screen is registered in the file of ONE module: a new screen of a module is registered in the file of
 *     that module and in no other, so two screen tasks of two modules never edit one file;
 *   - the screens of the HR fixtures are registered by the HR file alone;
 *   - the four names that two fixtures define still show the screen the trunk showed;
 *   - the harness lists the screens grouped by module, in the order of the index.
 *
 * The NUMBER of the screens is not pinned here. A number in this file would be an edit that every screen task of
 * every module has to make - the hotspot this split removes. The population is derived from the fixtures instead,
 * so a screen added later needs no change in this file. The comparison with the trunk (the list of the screens
 * before and after the split is equal) is the one-time parity run of the task, in the task folder.
 */
import { describe, expect, it } from 'vitest'
import { HARNESS_SCREENS } from '../registry'
import { MODULE_SCREENS } from '../screens'
import type { HarnessScreen } from '../types'

/** Every fixture file of the harness: the screens they export are the screens the registry must hold. */
const FIXTURE_FILES = import.meta.glob<Record<string, unknown>>([
  '../fixtures/*.tsx',
  '../fixtures/*.ts',
  '../*.tsx',
  '../*.ts',
])

/** A screen of the harness: the entry of the registry. */
const isScreen = (item: unknown): item is HarnessScreen =>
  !!item && typeof item === 'object' && 'name' in item && 'render' in item

/** The screens one export of a fixture carries: an array of them, one of them, or the screens a builder
 *  returns. A builder that takes arguments is skipped: the file of the module calls it with them. */
function screensOf(value: unknown): HarnessScreen[] {
  if (Array.isArray(value)) return value.filter(isScreen)
  if (isScreen(value)) return [value]
  if (typeof value === 'function' && value.length === 0 && value.name.endsWith('Screens')) {
    try {
      const built = (value as () => unknown)()
      if (Array.isArray(built)) return built.filter(isScreen)
      if (isScreen(built)) return [built]
    } catch {
      // a builder that needs a React dispatcher is no screen builder
    }
  }
  return []
}

/** The screens every fixture file exports, by file. A fixture that exports the same screens twice (the hr
 *  fixture does) is counted once per file: the registry holds one screen per name. */
async function screensByFixture(): Promise<Map<string, HarnessScreen[]>> {
  const byFile = new Map<string, HarnessScreen[]>()
  for (const [path, load] of Object.entries(FIXTURE_FILES)) {
    const fixture = await load()
    const screens: HarnessScreen[] = []
    for (const value of Object.values(fixture)) screens.push(...screensOf(value))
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

  it('joins the modules without losing a screen', () => {
    const registrations = Object.values(MODULE_SCREENS).flat()
    expect(new Set(registrations.map(s => s.name))).toEqual(new Set(Object.keys(HARNESS_SCREENS)))
  })

  it('registers every screen in the file of one module alone', () => {
    const modulesOf = new Map<string, Set<string>>()
    for (const [module, screens] of Object.entries(MODULE_SCREENS)) {
      for (const screen of screens) {
        const modules = modulesOf.get(screen.name) ?? new Set<string>()
        modules.add(module)
        modulesOf.set(screen.name, modules)
      }
    }
    const shared = [...modulesOf].filter(([, modules]) => modules.size > 1).map(([name]) => name).sort()
    expect(shared).toEqual([])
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

  it('shows the screen the trunk showed for the names that two fixtures define', () => {
    expect(HARNESS_SCREENS['tasks-inbox'].initialPath).toBe('/tasks')
    expect(HARNESS_SCREENS['tasks-inbox-post'].initialPath).toBe('/tasks')
    expect(HARNESS_SCREENS['module-rollouts'].initialPath).toBe('/admin/module-rollouts')
    expect(HARNESS_SCREENS['module-rollouts-halted'].initialPath).toBe('/admin/module-rollouts?rollout=r-halt')
    // the two registrations of 'module-rollouts-halted' carry the same path, so the path tells them apart no:
    // the one the trunk showed is the screen inside the real frame, and only that one answers the shell's routes
    expect(HARNESS_SCREENS['module-rollouts-halted'].routes.some(r => r.match('/health', 'GET'))).toBe(true)
    // the trunk held `verify-certificate` inline in its registry.tsx; the split holds the same screen in the
    // public-pages fixture, once
    expect(HARNESS_SCREENS['verify-certificate'].initialPath).toBe('/verify/demo-handle')
    expect(HARNESS_SCREENS['verify-certificate'].routePattern).toBe('/verify/:handle')
  })

  it('lists the screens grouped by module, in the order of the index', () => {
    const expected: string[] = []
    for (const screens of Object.values(MODULE_SCREENS)) {
      for (const screen of screens) if (!expected.includes(screen.name)) expected.push(screen.name)
    }
    expect(Object.keys(HARNESS_SCREENS)).toEqual(expected)
  })
})
