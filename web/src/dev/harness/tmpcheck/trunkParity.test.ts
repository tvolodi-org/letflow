// @vitest-environment jsdom
/**
 * TEMPORARY parity check of T-5440 (not part of the change; the evidence is kept in the task folder).
 * It compares the registry of the trunk (origin/main, copied verbatim into tmpcheck/) with the
 * registry of the split: the same registrations, the same names, the same route of every screen.
 *
 * The trunk's registry.tsx and the trunk's fixtures/publicPages.tsx are BOTH copied: the trunk's
 * registry imports its own public-pages fixture, and the split's own copy of that fixture holds the
 * `verify-certificate` screen the trunk kept inline in its registry.tsx. Copying only the registry
 * would measure the trunk against the split's fixture and report one registration too many.
 */
import { describe, expect, it } from 'vitest'
import { HARNESS_SCREENS as NEW } from '../registry'
import { MODULE_SCREENS } from '../screens'
import { HARNESS_SCREENS as TRUNK, TRUNK_LIST } from './trunkRegistry'

function duplicates(list: { name: string }[]): string[] {
  const counts = new Map<string, number>()
  for (const s of list) counts.set(s.name, (counts.get(s.name) ?? 0) + 1)
  return [...counts].filter(([, n]) => n > 1).map(([name]) => name).sort()
}

describe('the split of the registry keeps the screens of the trunk', () => {
  const nowList = Object.values(MODULE_SCREENS).flat()

  it('measures the registrations and the screens of the trunk and of the split', () => {
    const trunkRegistrations = TRUNK_LIST.length
    const trunkScreens = Object.keys(TRUNK).length
    const nowRegistrations = nowList.length
    const nowScreens = Object.keys(NEW).length
    console.log(
      `MEASURED trunk: registrations=${trunkRegistrations} screens=${trunkScreens} ` +
      `duplicates=${JSON.stringify(duplicates(TRUNK_LIST))}\n` +
      `MEASURED split: registrations=${nowRegistrations} screens=${nowScreens} ` +
      `duplicates=${JSON.stringify(duplicates(nowList))}`,
    )
    expect(nowScreens).toBe(trunkScreens)
    expect(Object.keys(NEW).sort()).toEqual(Object.keys(TRUNK).sort())
    // the same number of registrations: the trunk's inline `verify-certificate` moved into the
    // public-pages fixture, so no registration was lost and none was added
    expect(nowRegistrations).toBe(trunkRegistrations)
    expect(duplicates(nowList)).toEqual(duplicates(TRUNK_LIST))
  })

  it('holds the same screen for every name', () => {
    for (const name of Object.keys(TRUNK)) {
      const t = TRUNK[name]
      const n = NEW[name]
      expect(n, name).toBeDefined()
      expect(n.initialPath, name).toEqual(t.initialPath)
      expect(n.routePattern, name).toEqual(t.routePattern)
      expect(typeof n.render, name).toBe('function')
      expect(n.routes.length, name).toEqual(t.routes.length)
      // the frame of the screen (T-5426): the trunk marks the screens that mount AppShell themselves and
      // the pages that have no frame. The split must mark the same screens the same way.
      expect(n.frame ?? null, name).toEqual(t.frame ?? null)
    }
  })
})
