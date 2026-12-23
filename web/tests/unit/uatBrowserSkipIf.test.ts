/** T-4994: a step the state of the run makes pointless is SKIPPED, not failed.
 *
 *  The teardown file of the HR block signs the administrator of the company in only when the company is
 *  still alive: a company that was already torn down has no realm to sign in to, and the teardown of
 *  such a company must be GREEN (the calls that remove it answer 200 all the same). The state of the run
 *  says so through the field `skip_if`: the step runs only when the variable holds the text.
 */
import { mkdtempSync, readdirSync, readFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import { ActorRegistry } from '../e2e/uat-browser/actors'
import { playScenario, type Session } from '../e2e/uat-browser/driver'
import { validateScenario, type Scenario } from '../e2e/uat-browser/format'

/** A scratch directory of this run: no path of the machine is written in the test. */
function scratch(): string {
  return mkdtempSync(join(tmpdir(), 'uat-browser-skip-if-'))
}

const fakePage = { locator: () => ({}), screenshot: async () => undefined, waitForTimeout: async () => undefined } as never

/** The actors of the run: one platform session and one person of the company. */
function registry(vars: Record<string, string>): ActorRegistry<Session> {
  return new ActorRegistry<Session>(
    {},
    async (name) => ({
      session: { page: fakePage, context: {} as never, bearer: async () => `Bearer ${name}` },
      secrets: [],
    }),
    vars,
  )
}

/** The scenario of the teardown: the read of the row, the sign-in (skipped by the state), the purge. */
function scenario(): Scenario {
  return {
    id: 'T-4994-skip-if',
    mode: 'browser',
    language: 'en',
    viewport: '1440x900',
    inputs: [],
    steps: [
      { id: 'T1', actor: 'admin', do: { api: 'GET', path: '/api/v1/tenants/uat-tmp-x' }, expect: { status: 200 }, save: { company_status: '$.status' } },
      {
        id: 'T2',
        actor: 'admin',
        do: { api: 'POST', path: '/api/v1/tenants/uat-tmp-x/purge', body: {} },
        expect: { status: 200 },
        skip_if: { var: 'company_status', not_equals: 'active' },
      },
    ],
    cleanup: [{ id: 'c1', actor: 'admin', do: { api: 'GET', path: '/api/v1/tenants/uat-tmp-x' }, expect: { status: 200 } }],
  }
}

/** A request that answers 200 with a status, and records the calls it made. */
function fakeRequest(calls: string[], status: string): never {
  return {
    fetch: async (url: string, o: { method: string }) => {
      calls.push(`${o.method} ${new URL(url).pathname}`)
      return { status: () => 200, text: async () => JSON.stringify({ status }) }
    },
  } as never
}

describe('a step the state of the run skips', () => {
  it('runs the step when the variable holds the text', async () => {
    const calls: string[] = []
    const vars = { company_status: 'active' }
    await playScenario(scenario(), registry(vars), vars, {
      outDir: scratch(),
      base: 'https://qa.example',
      request: fakeRequest(calls, 'active'),
    })
    expect(calls).toContain('POST /api/v1/tenants/uat-tmp-x/purge')
  })

  it('skips the step, without failing the run, when the variable does not hold it', async () => {
    const calls: string[] = []
    const vars = { company_status: 'inactive' }
    await expect(
      playScenario(scenario(), registry(vars), vars, {
        outDir: scratch(),
        base: 'https://qa.example',
        request: fakeRequest(calls, 'inactive'),
      }),
    ).resolves.toBeUndefined()
    expect(calls).not.toContain('POST /api/v1/tenants/uat-tmp-x/purge')
  })

  it('skips the step when the run has no value of the variable at all', async () => {
    const calls: string[] = []
    const vars: Record<string, string> = {}
    // The read of the row keeps no status, so the variable of the run has no value.
    const s = scenario()
    delete s.steps[0].save
    await playScenario(s, registry(vars), vars, {
      outDir: scratch(),
      base: 'https://qa.example',
      request: fakeRequest(calls, 'active'),
    })
    expect(calls).not.toContain('POST /api/v1/tenants/uat-tmp-x/purge')
  })
})

describe('the validator of skip_if', () => {
  it('accepts one of the two forms', () => {
    expect(validateScenario(scenario())).toEqual([])
  })

  it('refuses a skip_if without a variable and a skip_if with both forms', () => {
    const withBad = (skipIf: unknown): string[] => {
      const s = scenario()
      s.steps[1].skip_if = skipIf as never
      return validateScenario(s)
    }
    expect(withBad({ equals: 'active' }).join()).toMatch(/skip_if needs the name of the variable it reads/)
    expect(withBad({ var: 'company_status' }).join()).toMatch(/exactly one of "equals" and "not_equals"/)
    expect(withBad({ var: 'company_status', equals: 'a', not_equals: 'b' }).join()).toMatch(/exactly one of/)
    expect(withBad({ var: 'company_status', equals: 7 }).join()).toMatch(/"equals" must be a text/)
  })
})

const CORPUS = resolve(__dirname, '../../../test/uat/browser')
const readScenario = (f: string): Scenario => JSON.parse(readFileSync(join(CORPUS, f), 'utf8')) as Scenario

describe('the teardown of a block removes the company also after a red sign-in (T-5051)', () => {
  it('deactivates and purges in the cleanup when the administrator of a half-made company cannot sign in', async () => {
    const calls: string[] = []
    let status = 'active'
    // The product: the purge of an ACTIVE company is refused (409), the deactivate makes it purgeable.
    const request = {
      fetch: async (url: string, o: { method: string }) => {
        const path = new URL(url).pathname
        calls.push(`${o.method} ${path}`)
        if (path.endsWith('/deactivate')) status = 'inactive'
        const code = path.endsWith('/purge') && status === 'active' ? 409 : 200
        return { status: () => code, text: async () => JSON.stringify({ status }) }
      },
    } as never
    const vars = {
      tenant_slug: 'uat-tmp-x',
      hostname_suffix: 'qa.example',
      tenant_admin_username: 'a@example.test',
      tenant_admin_password: 'never-set',
    }
    // The fake page has no browser behind it, so the sign-in (T2) is red.
    await expect(
      playScenario(readScenario('BP-HR-99-block-teardown-ui.json'), registry(vars), vars, {
        outDir: scratch(),
        base: 'https://qa.example',
        request,
      }),
    ).rejects.toThrow(/T2/)
    expect(calls.slice(-2)).toEqual([
      'POST /api/v1/tenants/uat-tmp-x/deactivate',
      'POST /api/v1/tenants/uat-tmp-x/purge',
    ])
  })

  it.each(readdirSync(CORPUS).filter((f) => f.endsWith('.json')))('%s deactivates before it purges in the cleanup', (f) => {
    const paths = (readScenario(f).cleanup ?? []).map((x) => x.do?.path ?? '')
    paths.forEach((path, i) => {
      if (path.endsWith('/purge')) expect(paths.slice(0, i)).toContain(path.replace(/purge$/, 'deactivate'))
    })
  })
})
