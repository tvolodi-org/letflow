/** T-4987: the HARNESS errors of the browser driver and the realm line of the run.
 *
 *  1. an error the driver or the format raises before the product is reached (an input the run was
 *     not given, a variable with no value, a file that breaks the format) is thrown with the prefix
 *     `HARNESS: ` in front of its text;
 *  2. a failure a STEP raises (a selector not found, an expectation that did not hold) is NOT
 *     prefixed: it is a red of the product;
 *  3. the realm of the run is printed ONCE as `uat realm: <name>`, so the nightly's "realm recorded"
 *     check (project/scripts/nightly_realm_run.sh of the team repository) finds it.
 *
 *  No browser and no QA: the driver is played on a fake page and a fake API. */
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { afterAll, describe, expect, it, vi } from 'vitest'

vi.mock('@playwright/test', async (importOriginal) => ({
  ...(await importOriginal<Record<string, unknown>>()),
  expect: (loc: { isVisible: () => boolean }) => ({
    toBeVisible: async () => {
      if (!loc.isVisible()) throw new Error('not visible')
    },
  }),
}))

import { ActorRegistry } from '../e2e/uat-browser/actors'
import {
  buildVars,
  loadScenario,
  playScenario,
  realmInUrl,
  realmNote,
  type Session,
} from '../e2e/uat-browser/driver'
import type { Scenario } from '../e2e/uat-browser/format'

/**
 * The scratch directory of this run.
 *
 * It is a private directory of the test, NOT `web/test-results`: that is the output directory of
 * Playwright, and every browser run wipes it -- a file of this test that lives there can vanish
 * between the moment it is written and the moment it is read.
 */
const SCRATCH = mkdtempSync(join(tmpdir(), 'uat-browser-harness-'))
afterAll(() => rmSync(SCRATCH, { recursive: true, force: true }))

/** A page with nothing on it: every lookup of an element finds nothing. */
function emptyPage() {
  const none = {
    first: () => none,
    count: async () => 0,
    innerText: async () => '',
    isVisible: () => false,
    waitFor: async () => {
      throw new Error('not visible')
    },
  }
  return {
    getByText: () => none,
    getByRole: () => none,
    getByLabel: () => none,
    getByTestId: () => none,
    locator: () => none,
    screenshot: async () => undefined,
    url: () => 'https://qa.example/',
  }
}

/** The actors of a run: one actor, no login of its own. */
function actorsOf() {
  return new ActorRegistry<Session>(
    {},
    async () => ({
      session: { page: emptyPage() as never, context: {} as never, bearer: async () => 'Bearer admin' },
      secrets: [],
    }),
  )
}

/** A request that answers every call with the same body. */
function requestOf(body: unknown, status = 200) {
  return {
    fetch: async () => ({ status: () => status, text: async () => JSON.stringify(body) }),
  }
}

describe('the harness errors of the driver carry the prefix HARNESS:', () => {
  it('an input the run was not given', () => {
    const s = {
      id: 'x', mode: 'browser', language: 'en', viewport: '1440x900',
      inputs: ['slug', 'hr_officer_username'], defaults: { slug: 'uat-tmp-x' }, steps: [], cleanup: [],
    } as unknown as Scenario
    expect(() => buildVars(s, {})).toThrow(
      'HARNESS: input hr_officer_username has no value (UAT_BROWSER_INPUT_HR_OFFICER_USERNAME)',
    )
  })

  it('a variable with no value', () => {
    const s = {
      id: 'x', mode: 'browser', language: 'en', viewport: '1440x900',
      inputs: ['slug'], defaults: { slug: 'uat-tmp-${no_such_variable}' }, steps: [], cleanup: [],
    } as unknown as Scenario
    expect(() => buildVars(s, {})).toThrow('HARNESS: variable no_such_variable has no value')
  })

  it('a file that breaks the format (an unknown verb)', () => {
    const file = join(SCRATCH, 'bad-verb.json')
    writeFileSync(
      file,
      JSON.stringify({
        id: 'BP-T-4987-bad', mode: 'browser', language: 'en', viewport: '1440x900',
        steps: [{ id: 'U1', actor: 'admin', ui: [{ hover: 'x' }] }],
        cleanup: [{ id: 'c1', actor: 'admin', do: { api: 'GET', path: '/api/v1/me' }, expect: { status: 200 } }],
      }),
    )
    try {
      expect(() => loadScenario(file)).toThrow(/^HARNESS: scenario .* breaks the format: .*unknown verb "hover"/)
    } finally {
      rmSync(file, { force: true })
    }
  })

  it('a step that failed is a red of the product: no prefix', async () => {
    const s = {
      id: 'BP-T-4987-step', mode: 'browser', language: 'en', viewport: '1440x900',
      steps: [{ id: 'U1', actor: 'admin', ui: [{ expect_text: 'Напечатан' }] }],
      cleanup: [],
    } as unknown as Scenario
    const error = await playScenario(s, actorsOf(), {}, {
      outDir: SCRATCH, base: 'https://qa.example', request: requestOf({}) as never,
    }).catch((e: Error) => e)
    expect(error).toBeInstanceOf(Error)
    expect((error as Error).message).toMatch(/^step U1 \| verb expect_text /)
    expect((error as Error).message).not.toContain('HARNESS:')
  })

  it('an API step that answers another status is a red of the product: no prefix', async () => {
    const s = {
      id: 'BP-T-4987-api', mode: 'browser', language: 'en', viewport: '1440x900',
      steps: [{ id: 'U1', actor: 'admin', do: { api: 'GET', path: '/api/v1/me' }, expect: { status: 200 } }],
      cleanup: [],
    } as unknown as Scenario
    const error = await playScenario(s, actorsOf(), {}, {
      outDir: SCRATCH, base: 'https://qa.example', request: requestOf({}, 409) as never,
    }).catch((e: Error) => e)
    expect((error as Error).message).toMatch(/^step U1 \| verb do GET \/api\/v1\/me \| expected status 200 \| saw status 409/)
    expect((error as Error).message).not.toContain('HARNESS:')
  })
})

describe('the realm of the run is printed once', () => {
  const REALM = 't-0123456789abcdef0123'

  it('the realm the scenario saved (the throw-away company it registered)', async () => {
    const lines: string[] = []
    const realm = realmNote((line) => lines.push(line))
    const s = {
      id: 'BP-T-4987-realm', mode: 'browser', language: 'en', viewport: '1440x900',
      steps: [
        { id: 'U1', actor: 'admin', do: { api: 'GET', path: '/api/v1/tenants/${slug}' }, expect: { status: 200 }, save: { realm: '$.idp_realm_id' } },
        { id: 'U2', actor: 'admin', do: { api: 'GET', path: '/api/v1/tenants/${slug}' }, expect: { status: 200 }, save: { realm: '$.idp_realm_id' } },
      ],
      cleanup: [],
    } as unknown as Scenario
    await playScenario(s, actorsOf(), { slug: 'uat-tmp-x' }, {
      outDir: SCRATCH, base: 'https://qa.example', request: requestOf({ idp_realm_id: REALM }) as never, realm,
    })
    expect(lines).toEqual([`uat realm: ${REALM}`])
    expect(realm.printed()).toBe(true)
  })

  it('the realm of a fixed company, from the address of the identity provider', () => {
    expect(realmInUrl('https://auth.qa.bizdala.com/realms/t-0123456789abcdef0123/protocol/openid-connect/auth?x=1')).toBe(
      't-0123456789abcdef0123',
    )
    expect(realmInUrl('https://sss-co.letflow.qa.bizdala.com/admin')).toBeUndefined()
    const lines: string[] = []
    const realm = realmNote((line) => lines.push(line))
    realm.note('t-0123456789abcdef0123')
    realm.note('t-99999999999999999999')
    realm.note(undefined)
    expect(lines).toEqual(['uat realm: t-0123456789abcdef0123'])
  })
})
