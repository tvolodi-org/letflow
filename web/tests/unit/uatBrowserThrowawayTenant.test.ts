/** T-5773: a browser scenario that looks in the Tenants list for the throw-away tenant of its own run must have
 *  registered it first. The slug of a run is generated (`uat-tmp-<id>`), so a file with no registration step searches
 *  for a tenant that does not exist (nightly red of BP-PLATFORM-05-first-admin-invitation-ui, step U1, and the 404 of
 *  both cleanup steps). Offline: reads the files of test/uat/browser only. */
import { readdirSync, readFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import type { Scenario, Step } from '../e2e/uat-browser/format'

const DIR = join(resolve(__dirname, '..', '..', '..'), 'test', 'uat', 'browser')
const load = (f: string): Scenario => JSON.parse(readFileSync(join(DIR, f), 'utf8')) as Scenario
type Ui = { fill?: Record<string, string>; click?: string; expect_row?: string }
const uiOf = (s: Step): Ui[] => (s.ui ?? []) as Ui[]

/** A step that makes the tenant: the Register tenant form is filled with the slug, or an API POST carries it. */
const registers = (s: Step): boolean =>
  uiOf(s).some((u) => u.fill?.Slug === '${slug}') ||
  (s.do?.api === 'POST' && (s.do.body as { slug?: string } | undefined)?.slug === '${slug}')

describe('guard: a scenario registers the throw-away tenant it looks for (T-5773)', () => {
  const files = readdirSync(DIR).filter((f) => f.endsWith('.json'))
  it.each(files)('%s', (f) => {
    const s = load(f)
    const generated = s.inputs?.includes('slug') && s.defaults?.slug === undefined
    const looks = s.steps.findIndex((st) => uiOf(st).some((u) => u.expect_row === '${slug}'))
    if (!generated || looks === -1) return
    expect(s.steps.slice(0, looks).some(registers)).toBe(true)
  })

  it('the invitation walk waits for the administrator address before it opens the Tenants list', () => {
    const s = load('BP-PLATFORM-05-first-admin-invitation-ui.json')
    const list = s.steps.findIndex((st) => uiOf(st).some((u) => u.expect_row === '${slug}'))
    const waits = s.steps
      .slice(0, list)
      .some((st) => st.poll && Object.values(st.save ?? {}).includes('$.admin_email'))
    expect(waits).toBe(true)
  })
})
