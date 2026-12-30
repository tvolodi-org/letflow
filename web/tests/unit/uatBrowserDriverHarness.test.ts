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
function actorsOf(page: unknown = emptyPage()) {
  return new ActorRegistry<Session>(
    {},
    async () => ({
      session: { page: page as never, context: {} as never, bearer: async () => 'Bearer admin' },
      secrets: [],
    }),
  )
}

/**
 * The locator of the fake page: what it matches and what a click on it does.
 *
 * The driver reaches its elements through `getByRole`, `locator` and their `or`/`first` chains, so
 * the fake carries the same shape.
 */
interface FakeLocator {
  first: () => FakeLocator
  or: (other: FakeLocator) => FakeLocator
  count: () => Promise<number>
  isVisible: () => Promise<boolean>
  click: (opts?: unknown) => Promise<void>
  waitFor: (opts?: unknown) => Promise<void>
  innerText: () => Promise<string>
}

/** A locator that matches `matchCount()` elements; a click on it runs `onClick`, a wait on it `onWait`. */
function fakeLocator(matchCount: () => number, onClick?: () => void, onWait?: () => void): FakeLocator {
  const self: FakeLocator = {
    first: () => self,
    count: async () => matchCount(),
    isVisible: async () => matchCount() > 0,
    click: async () => {
      if (matchCount() === 0) throw new Error('nothing to click')
      onClick?.()
    },
    waitFor: async () => {
      onWait?.()
      if (matchCount() === 0) throw new Error('not visible')
    },
    innerText: async () => '',
    or: (other: FakeLocator) => unionOf([self, other]),
  }
  return self
}

/** The locator that matches the elements of every part of it. */
function unionOf(parts: FakeLocator[]): FakeLocator {
  const self: FakeLocator = {
    first: () => self,
    count: async () => (await Promise.all(parts.map((p) => p.count()))).reduce((a, b) => a + b, 0),
    isVisible: async () => (await Promise.all(parts.map((p) => p.isVisible()))).some((v) => v),
    click: async (opts?: unknown) => {
      for (const p of parts) {
        if (await p.isVisible()) {
          await p.click(opts)
          return
        }
      }
      throw new Error('nothing to click')
    },
    waitFor: async () => {
      for (const p of parts) if (await p.isVisible()) return
      throw new Error('not visible')
    },
    innerText: async () => '',
    or: (other: FakeLocator) => unionOf([...parts, other]),
  }
  return self
}

/**
 * The side menu of the shell: one group that is CLOSED with one entry under it, and one entry that
 * stands flat (it is in no group).
 *
 * The menu draws its entries only after the answer of /me/access arrives, so the page starts empty
 * and the menu draws when the driver waits for it. The tree of the shell draws the entries of a group
 * only when the group is open, so the entry under the group is not on the page until the branch is
 * clicked (REQ-945).
 */
function sideMenuPage(groupLabel: string, entryLabel: string, flatLabel: string) {
  const state = { drawn: false, open: false, branchClicks: 0, clicked: [] as string[] }

  const branch = fakeLocator(
    () => (state.drawn ? 1 : 0),
    () => {
      state.branchClicks += 1
      state.open = true
    },
  )
  const nested = fakeLocator(
    () => (state.drawn && state.open ? 1 : 0),
    () => {
      state.clicked.push(entryLabel)
    },
  )
  const flat = fakeLocator(
    () => (state.drawn ? 1 : 0),
    () => {
      state.clicked.push(flatLabel)
    },
  )
  const empty = fakeLocator(() => 0)

  const matches = (wanted: unknown, candidate: string) =>
    wanted instanceof RegExp ? wanted.test(candidate) : String(wanted ?? '') === candidate

  return {
    state,
    getByRole: (role: string, opts?: { name?: unknown }) => {
      const wanted = opts?.name
      if (role === 'button' && matches(wanted, groupLabel)) return branch
      if (role === 'link' && matches(wanted, entryLabel)) return nested
      if (role === 'link' && matches(wanted, flatLabel)) return flat
      return empty
    },
    getByText: () => empty,
    getByLabel: () => empty,
    getByTestId: () => empty,
    locator: (selector: string) => {
      // The closed branches of the menu: one while the group is closed, none after it opened.
      if (selector.includes('.lf-sidenav__branch[aria-expanded="false"]')) {
        return fakeLocator(
          () => (state.drawn && !state.open ? 1 : 0),
          () => {
            state.branchClicks += 1
            state.open = true
          },
        )
      }
      // The menu itself: it draws when the driver waits for it.
      if (selector.includes('.lf-sidenav__item') || selector.includes('.lf-sidenav__branch')) {
        return fakeLocator(
          () => (state.drawn ? 1 : 0),
          undefined,
          () => {
            state.drawn = true
          },
        )
      }
      return empty
    },
    screenshot: async () => undefined,
    url: () => 'https://qa.example/',
  }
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

/**
 * T-5252: the RECORDED LIMIT of the environment of a step.
 *
 * A step may declare the answer that means "this walk cannot be performed HERE" (the setting of the
 * environment is off, so the route refuses with the code the limit names). The product answered
 * CORRECTLY, so that answer is a fault of the ENVIRONMENT and not a red of the product: the walk
 * stops with a HARNESS fault and the leg of the night opens no p1 task for the file.
 *
 * The line the leg of the night reads is the FIRST line of the error-context.md that starts with
 * "Error:" or with "HARNESS:" (project/scripts/uat_nightly.py of the TEAM repository). Playwright
 * renders a thrown error as `<name>: <message>` (playwright/lib/worker/workerProcessEntry.js:
 * `message: name + e.message`), so a harness error must be thrown as a PLAIN Error whose message
 * carries the prefix: a `HarnessError` renders as "HarnessError: HARNESS: ...", which the leg does
 * not read, and the red falls back to FAIL (a red of the product) for a fault of the environment.
 */
describe('the recorded limit of the environment is a HARNESS fault, not a red of the product', () => {
  const LIMIT = {
    status: 409,
    code: 'sign_in_creation_off',
    because: 'the setting LETFLOW_REALM_USERS_ENABLED is off in this deployment',
  }

  it('the answer IS the limit: the walk stops with the prefix, and the line names the limit', async () => {
    const s = {
      id: 'BP-T-5252-limit', mode: 'browser', language: 'en', viewport: '1440x900',
      steps: [{
        id: 'U14', actor: 'admin',
        do: { api: 'POST', path: '/api/v1/identity/users/x/sign-in' },
        expect: { status: 201 }, limit: LIMIT,
      }],
      cleanup: [],
    } as unknown as Scenario
    const error = await playScenario(s, actorsOf(), {}, {
      outDir: SCRATCH, base: 'https://qa.example',
      request: requestOf({ detail: 'sign_in_creation_off' }, 409) as never,
    }).catch((e: Error) => e)
    expect((error as Error).message.startsWith('HARNESS: ')).toBe(true)
    expect((error as Error).message).toContain('LETFLOW_REALM_USERS_ENABLED')
    expect((error as Error).message).toContain('sign_in_creation_off')
    // The leg reads the line of the run: the name of the error is the name of a plain Error, so
    // Playwright writes "Error: HARNESS: ..." into the error-context.md.
    expect((error as Error).name).toBe('Error')
  })

  it('the answer is NOT the limit: it stays a red of the product', async () => {
    const s = {
      id: 'BP-T-5252-other', mode: 'browser', language: 'en', viewport: '1440x900',
      steps: [{
        id: 'U14', actor: 'admin',
        do: { api: 'POST', path: '/api/v1/identity/users/x/sign-in' },
        expect: { status: 201 }, limit: LIMIT,
      }],
      cleanup: [],
    } as unknown as Scenario
    const error = await playScenario(s, actorsOf(), {}, {
      outDir: SCRATCH, base: 'https://qa.example',
      request: requestOf({ detail: 'role_already_bound' }, 409) as never,
    }).catch((e: Error) => e)
    expect((error as Error).message).toMatch(/^step U14 \| verb do POST \/api\/v1\/identity\/users\/x\/sign-in \| expected status 201/)
    expect((error as Error).message).not.toContain('HARNESS:')
  })

  it('another status is not the limit either: the red of the product stays', async () => {
    const s = {
      id: 'BP-T-5252-status', mode: 'browser', language: 'en', viewport: '1440x900',
      steps: [{
        id: 'U14', actor: 'admin',
        do: { api: 'POST', path: '/api/v1/identity/users/x/sign-in' },
        expect: { status: 201 }, limit: LIMIT,
      }],
      cleanup: [],
    } as unknown as Scenario
    const error = await playScenario(s, actorsOf(), {}, {
      outDir: SCRATCH, base: 'https://qa.example',
      request: requestOf({ detail: 'sign_in_creation_off' }, 500) as never,
    }).catch((e: Error) => e)
    expect((error as Error).message).not.toContain('HARNESS:')
    expect((error as Error).message).toContain('status 500')
  })

  it('a harness error of any kind is thrown as a plain Error, so the leg reads the prefix', async () => {
    const s = {
      id: 'BP-T-5252-harness', mode: 'browser', language: 'en', viewport: '1440x900',
      steps: [{ id: 'U1', actor: 'admin', do: { api: 'GET', path: '/api/v1/tenants/${no_such_variable}' }, expect: { status: 200 } }],
      cleanup: [],
    } as unknown as Scenario
    const error = await playScenario(s, actorsOf(), {}, {
      outDir: SCRATCH, base: 'https://qa.example', request: requestOf({}) as never,
    }).catch((e: Error) => e)
    expect((error as Error).name).toBe('Error')
    expect((error as Error).message.startsWith('HARNESS: ')).toBe(true)
    expect((error as Error).message).toContain('variable no_such_variable has no value')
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

/**
 * REQ-945: the menu of the shell is a tree. An entry that sits in a group is drawn only when that
 * group is open, so a closed group draws no link of its entries at all and a walk that names such
 * an entry has to open the group first.
 *
 * The driver does it for the `menu:` verb: when the entry it names is not on the page, it opens the
 * closed branches of the side menu and clicks the entry again. No browser and no QA: the driver is
 * played on a fake page.
 */
describe('a menu entry that sits in a closed group is reached by opening the group', () => {
  const SCENARIO = {
    id: 'BP-T-5150-menu', mode: 'browser', language: 'en', viewport: '1440x900',
    cleanup: [],
  }

  it('the driver opens the closed branches of the menu and clicks the entry inside', async () => {
    const page = sideMenuPage('System', 'Module lifecycle', 'My Tasks')
    const s = {
      ...SCENARIO,
      steps: [{ id: 'U1', actor: 'admin', ui: [{ open: 'menu:Module lifecycle' }] }],
    } as unknown as Scenario
    await playScenario(s, actorsOf(page), {}, {
      outDir: SCRATCH, base: 'https://qa.example', request: requestOf({}) as never,
    })
    // The group of the entry was opened by the driver, and the entry itself was clicked.
    expect(page.state.branchClicks).toBe(1)
    expect(page.state.clicked).toEqual(['Module lifecycle'])
  })

  it('an entry that stands flat is clicked when the menu draws, and the branches are left alone', async () => {
    const page = sideMenuPage('System', 'Module lifecycle', 'My Tasks')
    const s = {
      ...SCENARIO,
      steps: [{ id: 'U1', actor: 'admin', ui: [{ open: 'menu:My Tasks' }] }],
    } as unknown as Scenario
    await playScenario(s, actorsOf(page), {}, {
      outDir: SCRATCH, base: 'https://qa.example', request: requestOf({}) as never,
    })
    // The menu draws its entries after the answer of /me/access arrives: the driver waits for the
    // menu, and the walk of an entry that stands flat opens nothing: the menu of the person stays as
    // it is.
    expect(page.state.drawn).toBe(true)
    expect(page.state.branchClicks).toBe(0)
    expect(page.state.clicked).toEqual(['My Tasks'])
  })
})
