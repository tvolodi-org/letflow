// @vitest-environment node
/**
 * T-4411: the boundary of the web modules (0039 D3), the part that a module may not cross.
 *
 * `web/src/modules/registry.ts` is the one file that imports the module code: it holds the module
 * definitions and the route objects of every module. A module that imports the registry BACK closes
 * a cycle, and the cycle breaks the registry itself: its own body then reads a module definition
 * that is not built yet, so the route table of every module comes out empty and every module route
 * answers "no route matched" (the whole SPA answers "no route matched" for every module path).
 *
 * The rule has no natural home in the product's own guards: the boundary lint of ISS-0845 runs on the
 * Elixir side, and the web side had nothing. This test is that pin. It is a source scan over the
 * module folders of `web/src/modules`, and it names the offender.
 *
 * The exception is a TEST file of a module: a test may read the registry (a route guard of a module
 * renders the route objects of the registry), because a test is not part of the module's own runtime.
 */
import { describe, it, expect } from 'vitest'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import fg from 'fast-glob'

const MODULES_DIR = join(__dirname, '..')

describe('the boundary of the web modules', () => {
  it('no module file imports the registry of the modules', async () => {
    const files = await fg('**/*.{ts,tsx}', { cwd: MODULES_DIR })
    const offenders: string[] = []

    for (const rel of files) {
      // a test of a module may read the registry; the runtime of a module may not
      if (rel.split('/').includes('__tests__')) continue
      const content = readFileSync(join(MODULES_DIR, rel), 'utf8')
      if (/from\s+['"]@\/modules\/registry['"]/.test(content)) offenders.push(rel)
    }

    expect(
      offenders,
      'a module imports the registry of the modules: the registry imports every module, so the ' +
        'import closes a cycle and the route table of every module comes out empty (every module ' +
        'route answers "no route matched"). A module that needs the list of the contributions reads ' +
        'it from the provider of the registry (useRecordPanels), never from the registry itself.',
    ).toEqual([])
  })
})
