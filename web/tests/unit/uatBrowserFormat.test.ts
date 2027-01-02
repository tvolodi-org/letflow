/** T-4348 (BP-PLATFORM-48): offline tests of the browser scenario format. No QA, no browser:
 *  1. the GUARD: every file of test/uat/browser/ obeys docs/bp/uat-browser-scenario-format.md (a bad file fails the build);
 *  2. the validator itself, on the example of the page and on one bad file per rule;
 *  3. the actor mechanism with ONE worked case (admin + a tenant admin made in the same run) through the driver's own
 *     playScenario, with a fake session and a fake API (the verbs that need a page are covered by the real run of the leg). */
import { existsSync, readdirSync, readFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import { ActorRegistry } from '../e2e/uat-browser/actors'
import { playScenario, realOpener, countedLabelRe, driverCases, type Session } from '../e2e/uat-browser/driver'
import { expectedStatus, failureLine, isReadableRefusal, jsonPath, jsonVerdict, previousMonthVars, readPath, runYearVars, redact, subst, validateScenario, type Scenario } from '../e2e/uat-browser/format'

const ROOT = resolve(__dirname, '..', '..', '..')
const DIR = join(ROOT, 'test', 'uat', 'browser')

/** The example of section 5 of the format page, reduced to what the validator reads. */
function good(): Record<string, unknown> {
  return {
    id: 'BP-PLATFORM-01-register-tenant-ui',
    bp_entry: 'BP-PLATFORM-48',
    mode: 'browser',
    language: 'en',
    viewport: '1440x900',
    inputs: ['slug'],
    steps: [
      { id: 'U1', actor: 'admin', ui: [{ open: 'menu:Register tenant' }, { expect_visible: 'Slug' }] },
      { id: 'U2', actor: 'admin', ui: [{ fill: { Slug: '${slug}' } }, { fill: { 'Tenant type': 'test' } }, { screenshot: 'form-filled' }] },
      { id: 'U4', actor: 'admin', ui: [{ expect_row: '${slug}' }], poll: { every_s: 5, for_s: 120 } },
    ],
    cleanup: [
      { id: 'c1', actor: 'admin', do: { api: 'POST', path: '/api/v1/tenants/${slug}/deactivate', body: {} }, expect: { status: 200 } },
      { id: 'c2', actor: 'admin', do: { api: 'POST', path: '/api/v1/tenants/${slug}/purge', body: {} }, expect: { status: 200 } },
    ],
  }
}
// eslint-disable-next-line @typescript-eslint/no-explicit-any
function mutate(f: (s: Record<string, any>) => void): string[] {
  const s = good()
  f(s)
  return validateScenario(s)
}

describe('guard: the scenario files of test/uat/browser obey the format page', () => {
  const files = existsSync(DIR) ? readdirSync(DIR).filter((f) => f.endsWith('.json')) : []
  it.each(files)('%s', (f) => {
    const raw = JSON.parse(readFileSync(join(DIR, f), 'utf8')) as { catalogue?: string }
    const cat = raw.catalogue ? readFileSync(join(ROOT, raw.catalogue), 'utf8') : undefined
    expect(validateScenario(raw, cat)).toEqual([])
  })
  it('a file name follows <BP-ID>-<name>.json, or the seed form seed-<name>-ui.json', () => {
    // T-4491: the id of a row may carry more than one word (the tenant-admin area: BP-TENANT-ADMIN-19),
    // so the name of the file may too.
    // T-4936: the folder holds a SECOND kind of file, the seed recipe of section 9 of the format page
    // (seed-<name>-ui.json): it builds a person or a datum for another scenario, it is not the walk of
    // a row, so it carries no BP id. Every other rule of the page holds for it.
    for (const f of files) expect(f).toMatch(/^(BP-[A-Z]+(-[A-Z]+)*-\d+-.+|seed-[a-z0-9]+(-[a-z0-9]+)*-ui)\.json$/)
  })
  it('a file name of a seed recipe is accepted', () => {
    expect('seed-technician-task-worker-ui.json').toMatch(/^(BP-[A-Z]+(-[A-Z]+)*-\d+-.+|seed-[a-z0-9]+(-[a-z0-9]+)*-ui)\.json$/)
    expect('BP-TENANT-ADMIN-19-first-admin-installs-module.json').toMatch(/^(BP-[A-Z]+(-[A-Z]+)*-\d+-.+|seed-[a-z0-9]+(-[a-z0-9]+)*-ui)\.json$/)
  })
  it('a file name of a row with a two-word id is accepted', () => {
    expect('BP-TENANT-ADMIN-19-first-admin-installs-module.json').toMatch(/^BP-[A-Z]+(-[A-Z]+)*-\d+-.+\.json$/)
  })
})

describe('guard: a scenario finds a row of the Tenants list through the Search field (T-4616)', () => {
  // The list holds twenty tenants per page, oldest first: on QA the throw-away tenant of a run is not on
  // the first page, so an expect_row without the search is red as soon as the registry grows.
  type Ui = { open?: string; fill?: Record<string, string>; expect_row?: string }
  const unsearched = (ui: Ui[]): string[] => {
    const out: string[] = []
    let onTenants = false
    let search: string | undefined
    for (const el of ui) {
      if (el.open !== undefined) {
        onTenants = el.open === 'menu:Tenants'
        search = undefined
      }
      if (el.fill?.Search !== undefined) search = el.fill.Search
      if (onTenants && el.expect_row !== undefined && search !== el.expect_row) out.push(el.expect_row)
    }
    return out
  }
  const files = readdirSync(DIR).filter((f) => f.endsWith('.json'))
  it.each(files)('%s', (f) => {
    const raw = JSON.parse(readFileSync(join(DIR, f), 'utf8')) as { steps: { id: string; ui?: Ui[] }[] }
    const bad = raw.steps.flatMap((st) => unsearched(st.ui ?? []).map((row) => `${st.id}: expect_row ${row}`))
    expect(bad).toEqual([])
  })
})

describe('guard: a scenario does not bind a built-in role a new company already has (T-5049)', () => {
  // The seed of a company binds every built-in role name to a group of the same name
  // (RoleRegistry.seed_default_platform_role_groups/1), so POST /identity/roles for such a name with another
  // group answers 409 role_already_bound (GH 2524). A persona JOINS the seeded group (recipe 9.1).
  const builtin = ['TENANT_ADMIN', 'TASK_WORKER', 'TENANT_AUDITOR', 'PROCESS_DESIGNER', 'PROCESS_OPERATOR', 'AGENT_RUNNER', 'CANDIDATE', 'STOREKEEPER']
  const files = readdirSync(DIR).filter((f) => f.endsWith('.json'))
  it.each(files)('%s', (f) => {
    const s = JSON.parse(readFileSync(join(DIR, f), 'utf8')) as Scenario
    const bound = [...s.steps, ...(s.cleanup ?? [])].filter(
      (x) => x.do?.api === 'POST' && x.do.path === '/api/v1/identity/roles' && builtin.includes((x.do.body as { name?: string })?.name ?? ''),
    )
    expect(bound.map((x) => x.id)).toEqual([])
  })
})

describe('validateScenario', () => {
  it('accepts the example of the format page', () => expect(validateScenario(good())).toEqual([]))
  it('refuses an unknown verb', () => expect(mutate((s) => (s.steps[0].ui = [{ hover: 'x' }])).join()).toMatch(/unknown verb "hover"/))
  it('refuses two verbs in one element', () => expect(mutate((s) => (s.steps[0].ui = [{ click: 'a', check: 'b' }])).join()).toMatch(/ONE verb/))
  it('refuses a fixed sleep', () => expect(mutate((s) => (s.steps[0].sleep = 5)).join()).toMatch(/fixed sleep/))
  it('refuses a duplicate id, across steps and cleanup', () => expect(mutate((s) => (s.cleanup[0].id = 'U1')).join()).toMatch(/U1: id is used twice/))
  it('refuses a step with both do and ui, and with neither', () => {
    expect(mutate((s) => (s.steps[0].do = { api: 'GET', path: '/x' })).join()).toMatch(/not both/)
    expect(mutate((s) => delete s.steps[0].ui).join()).toMatch(/not neither/)
  })
  it('refuses a missing or empty cleanup', () => {
    expect(mutate((s) => delete s.cleanup).join()).toMatch(/cleanup/)
    expect(mutate((s) => (s.cleanup = [])).join()).toMatch(/cleanup/)
  })
  it('refuses a ui step in cleanup, an undeclared actor and a bad poll', () => {
    expect(mutate((s) => (s.cleanup[0] = { id: 'c1', actor: 'admin', ui: [{ click: 'x' }] })).join()).toMatch(/cleanup steps are API/)
    expect(mutate((s) => (s.steps[0].actor = 'nobody')).join()).toMatch(/actor "nobody"/)
    expect(mutate((s) => (s.steps[2].poll = { every_s: 0, for_s: 1 })).join()).toMatch(/poll needs/)
  })
  it('refuses a production-type tenant, in a form fill and in an API body', () => {
    expect(mutate((s) => (s.steps[1].ui[1] = { fill: { 'Tenant type': 'production' } })).join()).toMatch(/production-type/)
    expect(mutate((s) => (s.cleanup[0].do.body = { tenant_type: 'production' })).join()).toMatch(/production-type/)
  })
  it('refuses a save of a password or token', () => {
    expect(mutate((s) => s.steps[0].ui.push({ save: { admin_password: 'text:Password' } })).join()).toMatch(/never saved/)
  })
  it('checks labels against the catalogue text when the file names one', () => {
    const s = good()
    s.catalogue = 'x.ts'
    const cat = "const m = { slug: 'Slug', menu: 'Register tenant', type: 'Tenant type' }"
    expect(validateScenario(s, cat)).toEqual([])
    expect(validateScenario(s, "const m = { slug: 'Slug' }").join()).toMatch(/"Register tenant" is not in the catalogue/)
  })
  it('refuses a header without mode, language or viewport', () => {
    expect(mutate((s) => (s.mode = 'api')).join()).toMatch(/mode/)
    expect(mutate((s) => (s.language = 'de')).join()).toMatch(/language/)
    expect(mutate((s) => (s.viewport = 'wide')).join()).toMatch(/viewport/)
  })
  // T-5252: the RECORDED LIMIT of the environment of a step (the answer that means "this walk
  // cannot be performed here"). A limit without the status of the refusal, without the code or
  // without the reason is no limit: the reader of a run must know WHY the walk stopped.
  it('accepts a step that declares the recorded limit of the environment', () => {
    const s = good()
    s.steps = [{
      id: 'U1', actor: 'admin',
      do: { api: 'POST', path: '/api/v1/identity/users/x/sign-in' }, expect: { status: 201 },
      limit: { status: 409, code: 'sign_in_creation_off', because: 'the setting is off in this deployment' },
    }]
    expect(validateScenario(s)).toEqual([])
  })
  it('refuses a limit without the status of the refusal, without the code or without the reason', () => {
    const withLimit = (limit: Record<string, unknown>) => {
      const s = good()
      s.steps = [{ id: 'U1', actor: 'admin', do: { api: 'GET', path: '/x' }, expect: { status: 200 }, limit }]
      return validateScenario(s).join()
    }
    expect(withLimit({ because: 'the setting is off in this deployment' })).toMatch(/limit needs the status/)
    expect(withLimit({ status: 409 })).toMatch(/limit needs "because"/)
    expect(withLimit({ status: '409', because: 'the setting is off in this deployment' })).toMatch(/limit needs the status/)
    expect(withLimit({ status: 409, code: 7, because: 'the setting is off in this deployment' })).toMatch(/limit "code"/)
  })
  it('refuses a limit on a step that calls no route', () => {
    const s = good()
    s.steps[0].limit = { status: 409, because: 'the setting is off in this deployment' }
    expect(validateScenario(s).join()).toMatch(/limit is the answer of a route/)
  })
})

describe('templating, failure line, secrets', () => {
  it('fills ${var} and refuses an unbound one', () => {
    expect(subst('${a}.${b}', { a: 'x', b: 'y' })).toBe('x.y')
    expect(() => subst('${c}', {})).toThrow(/c has no value/)
  })
  it('writes the failure line as one line without a secret', () => {
    const line = failureLine({ id: 'U3', verb: 'expect_text', expected: 'text "Task completed"', saw: 'bad\nPassw0rd-123 here' }, ['Passw0rd-123'])
    expect(line).toBe('step U3 | verb expect_text | expected text "Task completed" | saw bad *** here')
    expect(line).not.toContain('\n')
  })
  it('redact leaves very short values alone', () => expect(redact('a ab abc', ['ab'])).toBe('a ab abc'))
  it('a refusal is readable only as a sentence, never the generic failure', () => {
    expect(isReadableRefusal('The action failed. Try again.')).toBe(false)
    expect(isReadableRefusal('Slug is reserved')).toBe(true)
    expect(isReadableRefusal('Bad')).toBe(false)
  })
  it('names the month before the day of the run, over the turn of the year too (T-4414)', () => {
    expect(previousMonthVars(new Date(2026, 11, 16))).toEqual({ previous_month_year: '2026', previous_month: '11' })
    expect(previousMonthVars(new Date(2027, 0, 1))).toEqual({ previous_month_year: '2026', previous_month: '12' })
  })
  it('dates an HR bonus order in the year of the run, also in January (T-5570)', () => {
    expect(runYearVars(new Date(2027, 0, 1))).toEqual({ run_year: '2027' })
    for (const name of ['22-cancel-order', '24-order-numbering', '71-card-documents', '72-director-orders']) {
      const text = readFileSync(join(DIR, `BP-HR-${name}-ui.json`), 'utf8')
      expect(text).toContain('"order_date": "${run_year}-01-01"')
      expect(text).not.toContain('"order_date": "${previous_month_year}')
    }
  })
  it('dates no order in the year of the month before, in any file (T-5571)', () => {
    for (const name of readdirSync(DIR).filter((f) => f.endsWith('.json'))) {
      // An order is numbered in the year of its approval: a year of the month before is last year in January.
      expect(readFileSync(join(DIR, name), 'utf8'), name).not.toContain('"order_date": "${previous_month_year}')
    }
  })
  it('reads a path of an answer', () => expect(readPath({ a: { b: 'v' } }, '$.a.b')).toBe('v'))
  it('a path of a save names a list item by its key, never by its position (T-4482)', () => {
    // The reader of a save path is the reader of expect.json (jsonPath): a list item is NAMED by its
    // key, so a list that grows cannot move the read. A path that counts an item names nothing.
    const answer = { items: [{ node_name: 'alpha', id: 'id-a' }, { node_name: 'beta', id: 'id-b' }] }
    expect(readPath(answer, '$.items[?node_name=beta].id')).toBe('id-b')
    expect(readPath(answer, '$.items[?node_name=gamma].id')).toBeUndefined()
    expect(readPath(answer, '$.items.0.id')).toBeUndefined()
  })
  it('a purge must answer 200 whatever the step expects', () => {
    const st = { id: 'c2', actor: 'admin', do: { api: 'POST', path: '/api/v1/tenants/x/purge' }, expect: { status: 409 } }
    expect(expectedStatus(st as never)).toBe(200)
  })
})

describe('actors: a tenant admin made in the same run (worked case)', () => {
  const scenario: Scenario = {
    id: 'fake',
    mode: 'browser',
    language: 'en',
    viewport: '1440x900',
    actors: { tadmin: { login: 'password', username: '${admin_email}', password: '${admin_password}' } },
    steps: [
      { id: 'S1', actor: 'admin', do: { api: 'POST', path: '/api/v1/tenants', body: { slug: '${slug}' } }, expect: { status: 201 }, save: { admin_email: '$.admin_email', admin_password: '$.initial_password' } },
      { id: 'S2', actor: 'tadmin', do: { api: 'GET', path: '/api/v1/me' }, expect: { status: 200 } },
    ],
    cleanup: [{ id: 'c1', actor: 'admin', do: { api: 'POST', path: '/api/v1/tenants/${slug}/purge', body: {} }, expect: { status: 409 } }],
  }
  const fakePage = { locator: () => ({}), screenshot: async () => undefined, waitForTimeout: async () => undefined } as never
  function setup(purge: number) {
    const opened: string[] = []
    const calls: string[] = []
    const vars: Record<string, string> = { slug: 'uat-tmp-x' }
    const reg = new ActorRegistry<Session>(
      scenario.actors ?? {},
      async (name, spec, who) => {
        opened.push(`${name}:${spec.login}:${who.username}`)
        return { session: { page: fakePage, context: {} as never, bearer: async () => `Bearer ${name}` }, secrets: who.password ? [who.password] : [] }
      },
      vars,
    )
    const request = {
      fetch: async (url: string, o: { method: string; headers: Record<string, string> }) => {
        const path = new URL(url).pathname
        calls.push(`${o.method} ${path} as ${o.headers.authorization}`)
        const status = path.endsWith('/purge') ? purge : o.method === 'POST' ? 201 : 200
        return { status: () => status, text: async () => JSON.stringify({ admin_email: 'uat-tmp-x@gmail.com', initial_password: 'Sup3rSecret!' }) }
      },
    }
    return { reg, request, calls, opened, vars }
  }
  it('makes the actor once, from values saved by an earlier step, and calls the API with that actor\'s session', async () => {
    const t = setup(200)
    const s = { ...scenario, cleanup: [{ ...scenario.cleanup[0], expect: { status: 200 } }] }
    await playScenario(s, t.reg, t.vars, { outDir: join(ROOT, 'web', 'test-results', 'uat-browser-offline'), base: 'https://qa.example', request: t.request as never })
    expect(t.opened).toEqual(['admin:platform:undefined', 'tadmin:password:uat-tmp-x@gmail.com'])
    expect(t.calls).toEqual(['POST /api/v1/tenants as Bearer admin', 'GET /api/v1/me as Bearer tadmin', 'POST /api/v1/tenants/uat-tmp-x/purge as Bearer admin'])
  })
  it('a purge that answers 409 fails the scenario, with one line that holds no password', async () => {
    const t = setup(409)
    await expect(
      playScenario(scenario, t.reg, t.vars, { outDir: join(ROOT, 'web', 'test-results', 'uat-browser-offline'), base: 'https://qa.example', request: t.request as never }),
    ).rejects.toThrow(/^step c1 \| verb do POST \/api\/v1\/tenants\/uat-tmp-x\/purge \| expected status 200 \| saw status 409 /)
  })
  it('cleanup still runs after a red step', async () => {
    const t = setup(200)
    t.vars.slug = 'uat-tmp-y'
    const bad = { ...scenario, steps: [{ ...scenario.steps[0], expect: { status: 500 } }, scenario.steps[1]], cleanup: [{ ...scenario.cleanup[0], expect: { status: 200 } }] }
    await expect(playScenario(bad, t.reg, t.vars, { outDir: join(ROOT, 'web', 'test-results', 'uat-browser-offline'), base: 'https://qa.example', request: t.request as never })).rejects.toThrow(/^step S1 /)
    expect(t.calls.at(-1)).toBe('POST /api/v1/tenants/uat-tmp-y/purge as Bearer admin')
  })
  it('a poll that never succeeds ends in the one failure line with verb, expected and saw', async () => {
    const t = setup(200)
    const st = { id: 'P1', actor: 'admin', do: { api: 'GET', path: '/api/v1/me' }, expect: { status: 418 }, poll: { every_s: 1, for_s: 1 } }
    await expect(
      playScenario({ ...scenario, steps: [st], cleanup: [] } as never, t.reg, t.vars, { outDir: join(ROOT, 'web', 'test-results', 'uat-browser-offline'), base: 'https://qa.example', request: t.request as never }),
    ).rejects.toThrow(/^step P1 \| verb do GET \/api\/v1\/me \| expected status 418 \| saw status 200 /)
  })
  it('the platform session loads the app to find its token when no request was made yet', async () => {
    const seenReq = { headers: () => ({ authorization: 'Bearer real' }), url: () => 'https://qa.example/api/v1/me' }
    let gotoCalls = 0
    let resolveReq: (r: typeof seenReq) => void = () => undefined
    const page = {
      url: () => 'https://qa.example/',
      on: () => undefined,
      context: () => ({}),
      waitForRequest: () => new Promise((res) => (resolveReq = res as never)),
      goto: async () => {
        gotoCalls++
        resolveReq(seenReq)
      },
    }
    const open = realOpener(page as never, {} as never, 'https://qa.example', 'en', { width: 1, height: 1 })
    const a = await open('admin', { login: 'platform' }, {})
    expect(await a.session.bearer()).toBe('Bearer real')
    expect(gotoCalls).toBe(1)
  })
  it('T-4371: the platform session opens the app on a blank tab, so a first menu step finds its entry', async () => {
    const visited: string[] = []
    const mk = (url: string) => ({
      url: () => url,
      on: () => undefined,
      context: () => ({}),
      goto: async (u: string) => void visited.push(u),
    })
    const open = (p: ReturnType<typeof mk>) => realOpener(p as never, {} as never, 'https://qa.example', 'en', { width: 1, height: 1 })
    await open(mk('about:blank'))('admin', { login: 'platform' }, {})
    expect(visited).toEqual(['https://qa.example'])
    await open(mk('https://qa.example/admin/tenants'))('admin', { login: 'platform' }, {})
    expect(visited).toEqual(['https://qa.example'])
  })
  it('T-5513: an API step during the sign-in of a blank actor does not move its page, and the token is the one of its own address', async () => {
    type Req = { headers: () => Record<string, string>; url: () => string }
    const req = (origin: string, token: string): Req => ({ headers: () => ({ authorization: token }), url: () => `${origin}/api/v1/me/access` })
    const visited: string[] = []
    const listeners: ((r: Req) => void)[] = []
    const waiting: { match: (r: Req) => boolean; done: (r: Req) => void }[] = []
    const emit = (r: Req) => {
      listeners.forEach((l) => l(r))
      waiting.filter((w) => w.match(r)).forEach((w) => w.done(r))
    }
    const page = {
      url: () => 'https://idp.example/realms/co/login', // the click on "Sign In" has not come back yet
      on: (_e: string, l: (r: Req) => void) => void listeners.push(l),
      waitForRequest: (match: (r: Req) => boolean) => new Promise<Req>((done) => waiting.push({ match, done })),
      goto: async (u: string) => void visited.push(u),
    }
    const browser = { newContext: async () => ({ addInitScript: async () => undefined, newPage: async () => page }) }
    const open = realOpener({} as never, browser as never, 'https://qa.example', 'en', { width: 1, height: 1 })
    const a = await open('tenant_admin', { login: 'blank', base: 'https://co.example' } as never, {})
    const token = a.session.bearer()
    emit(req('https://co.example', 'Bearer company'))
    expect(await token).toBe('Bearer company')
    expect(visited).toEqual([])
    // A later request of the same tab to another address (the platform's own session) does not take the token over.
    emit(req('https://qa.example', 'Bearer platform'))
    expect(await a.session.bearer()).toBe('Bearer company')
  })
  it('an undeclared actor is refused', async () => {
    const t = setup(200)
    await expect(t.reg.get('ghost')).rejects.toThrow(/not declared/)
  })
})

describe('an API step that must HOLD something (T-4507)', () => {
  // the four default modules of a fresh tenant, as the provisioner installs them
  const wants = {
    '$.installed_modules[?module_id=org].module_id': 'org',
    '$.installed_modules[?module_id=locations].module_id': 'locations',
    '$.installed_modules[?module_id=catalog_items].module_id': 'catalog_items',
    '$.installed_modules[?module_id=stock].module_id': 'stock',
  }
  const answer = (ids: string[]) => ({ installed_modules: ids.map((m) => ({ module_id: m, version: '1.0.0' })) })

  it('reads a list item NAMED by its key, never by its position', () => {
    expect(jsonPath(answer(['org', 'stock']), '$.installed_modules[?module_id=stock].module_id')).toEqual({ ok: true, value: 'stock' })
    expect(jsonPath(answer(['org']), '$.installed_modules[?module_id=stock].module_id').ok).toBe(false)
    expect(jsonPath(answer(['org']), '$.installed_modules.0.module_id').ok).toBe(false)
    expect(jsonPath({ a: { b: 'v' } }, '$.a.b')).toEqual({ ok: true, value: 'v' })
  })
  it('names the missing ones and holds the ones that are there', () => {
    expect(jsonVerdict(answer(['org', 'locations', 'catalog_items', 'stock']), wants).ok).toBe(true)
    const bad = jsonVerdict(answer(['org']), wants)
    expect(bad.ok).toBe(false)
    expect(bad.expected).toBe('org, locations, catalog_items, stock')
    expect(bad.saw).toBe('missing: locations, catalog_items, stock')
    expect(jsonVerdict(answer([]), wants).saw).toBe('missing: org, locations, catalog_items, stock')
  })
  it('the driver fails the step with the missing one in the one failure line', async () => {
    const fakePage = { locator: () => ({}), screenshot: async () => undefined, waitForTimeout: async () => undefined } as never
    const vars: Record<string, string> = {}
    const reg = new ActorRegistry<Session>(
      {},
      async () => ({ session: { page: fakePage, context: {} as never, bearer: async () => 'Bearer admin' }, secrets: [] }),
      vars,
    )
    const request = {
      fetch: async () => ({ status: () => 200, text: async () => JSON.stringify(answer(['org'])) }),
    }
    const step = { id: 'M0', actor: 'admin', do: { api: 'GET', path: '/api/v1/me/modules' }, expect: { status: 200, json: wants } }
    const sc: Scenario = {
      id: 'fake', mode: 'browser', language: 'en', viewport: '1440x900',
      steps: [step], cleanup: [{ id: 'c1', actor: 'admin', do: { api: 'POST', path: '/api/v1/tenants/x/purge' }, expect: { status: 200 } }],
    }
    await expect(
      playScenario(sc, reg, vars, { outDir: join(ROOT, 'web', 'test-results', 'uat-browser-offline'), base: 'https://qa.example', request: request as never }),
    ).rejects.toThrow(/^step M0 \| verb do GET \/api\/v1\/me\/modules \| expected org, locations, catalog_items, stock \| saw missing: locations, catalog_items, stock/)
  })
  it('the browser leg reads the module list of the new tenant and runs it', () => {
    const raw = JSON.parse(readFileSync(join(DIR, 'BP-PLATFORM-01-first-admin-ui.json'), 'utf8')) as Scenario
    const u9 = raw.steps.find((s) => s.id === 'U9')!
    expect(u9.do).toEqual({ api: 'GET', path: '/api/v1/me/modules' })
    expect(u9.expect?.status).toBe(200)
    expect(u9.expect?.json).toEqual(wants)
    // T-4525: a tenant registered from the OPERATOR route carries the operator row, so the platform step
    // tenant.install_default_modules installs the four for it too. The step is not marked any more, so the leg
    // plays it and it proves the change on QA.
    expect(u9.blocked_by).toBeUndefined()
    expect(u9.says).toMatch(/operator row/)
    expect(u9.says).not.toMatch(/no lifecycle row/)
  })
  it('the driver does not run a step that is marked blocked_by', async () => {
    const fakePage = { locator: () => ({}), screenshot: async () => undefined, waitForTimeout: async () => undefined } as never
    const vars: Record<string, string> = {}
    const reg = new ActorRegistry<Session>(
      {},
      async () => ({ session: { page: fakePage, context: {} as never, bearer: async () => 'Bearer admin' }, secrets: [] }),
      vars,
    )
    const calls: string[] = []
    const request = {
      fetch: async (url: string) => {
        calls.push(url)
        return { status: () => 200, text: async () => JSON.stringify(answer(['org'])) }
      },
    }
    const step = {
      id: 'U9', actor: 'admin', blocked_by: 'the change that makes a registered tenant get the default modules',
      do: { api: 'GET', path: '/api/v1/me/modules' }, expect: { status: 200, json: wants },
    }
    const sc: Scenario = {
      id: 'fake', mode: 'browser', language: 'en', viewport: '1440x900',
      steps: [step], cleanup: [{ id: 'c1', actor: 'admin', do: { api: 'POST', path: '/api/v1/tenants/x/purge' }, expect: { status: 200 } }],
    }
    await playScenario(sc, reg, vars, { outDir: join(ROOT, 'web', 'test-results', 'uat-browser-offline'), base: 'https://qa.example', request: request as never })
    expect(calls.filter((u) => u.includes('/me/modules'))).toEqual([])  // the marked step is not run: the leg stays green
  })
  it('a save path names the list item of this run: the variables are put into it', async () => {
    const fakePage = { locator: () => ({}), screenshot: async () => undefined, waitForTimeout: async () => undefined } as never
    const vars: Record<string, string> = { run_id: 'mine' }
    const reg = new ActorRegistry<Session>(
      {},
      async () => ({ session: { page: fakePage, context: {} as never, bearer: async () => 'Bearer admin' }, secrets: [] }),
      vars,
    )
    const items = [{ id: 'o-old', basis: 'UAT: order other' }, { id: 'o-mine', basis: 'UAT: order mine' }]
    const request = { fetch: async () => ({ status: () => 200, text: async () => JSON.stringify({ items }) }) }
    const step = { id: 'c1', actor: 'admin', do: { api: 'GET', path: '/x' }, expect: { status: 200 }, save: { found: '$.items[?basis=UAT: order ${run_id}].id' } }
    const sc: Scenario = { id: 'fake', mode: 'browser', language: 'en', viewport: '1440x900', steps: [], cleanup: [step] }
    await playScenario(sc, reg, vars, { outDir: join(ROOT, 'web', 'test-results', 'uat-browser-offline'), base: 'https://qa.example', request: request as never })
    expect(vars.found).toBe('o-mine')
  })
  it('the validator accepts a json expectation and refuses a bad one', () => {
    const s = good()
    s.steps.push({ id: 'U5', actor: 'admin', do: { api: 'GET', path: '/api/v1/me/modules' }, expect: { status: 200, json: wants } })
    expect(validateScenario(s)).toEqual([])
    const bad = good()
    bad.steps.push({ id: 'U5', actor: 'admin', do: { api: 'GET', path: '/api/v1/me/modules' }, expect: { status: 200, json: { 'installed_modules': 'org' } } })
    expect(validateScenario(bad).join()).toMatch(/expect\.json path "installed_modules" must start with \$\./)
    const worse = good()
    worse.steps.push({ id: 'U5', actor: 'admin', do: { api: 'GET', path: '/api/v1/me/modules' }, expect: { status: 200, json: { '$.a': { exists: true } } } })
    expect(validateScenario(worse).join()).toMatch(/expect\.json "\$\.a" wants a text, a number or a boolean/)
    const positional = good()
    positional.steps.push({ id: 'U5', actor: 'admin', do: { api: 'GET', path: '/api/v1/me/modules' }, expect: { status: 200, json: { '$.installed_modules[0].module_id': 'org' } } })
    expect(validateScenario(positional).join()).toMatch(/counts a list item; name it by its key/)
  })
})

describe('the reset walk waits for the administrator address, not only for the realm (T-5772)', () => {
  it('U4 polls while the record has the realm and no address yet (test/uat/browser/BP-PLATFORM-01-first-admin-reset-ui.json)', async () => {
    const raw = JSON.parse(readFileSync(join(DIR, 'BP-PLATFORM-01-first-admin-reset-ui.json'), 'utf8')) as Scenario
    const u4 = raw.steps.find((s) => s.id === 'U4')!
    const fakePage = { locator: () => ({}), screenshot: async () => undefined, waitForTimeout: async () => undefined } as never
    const vars: Record<string, string> = { slug: 'uat-tmp-x' }
    const reg = new ActorRegistry<Session>(
      {},
      async () => ({ session: { page: fakePage, context: {} as never, bearer: async () => 'Bearer admin' }, secrets: [] }),
      vars,
    )
    // The process binds the realm BEFORE it stores the administrator grant: the record has a state between the two.
    const records = [
      { idp_realm_id: 't-1', admin_email: null },
      { idp_realm_id: 't-1', admin_email: 'uat-tmp-x@gmail.com' },
    ]
    let reads = 0
    const request = {
      fetch: async () => {
        const record = records[Math.min(reads++, records.length - 1)]
        return { status: () => 200, text: async () => JSON.stringify(record) }
      },
    }
    const sc: Scenario = { id: 'fake', mode: 'browser', language: 'en', viewport: '1440x900', steps: [u4], cleanup: [] }
    await playScenario(sc, reg, vars, { outDir: join(ROOT, 'web', 'test-results', 'uat-browser-offline'), base: 'https://qa.example', request: request as never })
    expect(reads).toBe(2)
    expect(vars.address).toBe('uat-tmp-x@gmail.com')
  })
})

describe('the verb expect_value_shape (T-4485): a value of the right shape, and the value itself nowhere', () => {
  const VALUE = 'Zq8-one-time-VALUE'

  /** A page that shows the result panel of the row action: the one-time password in a [data-secret]
   *  element, the warning in an alert. */
  function fakePanel(value: string) {
    const texts: Record<string, string> = {
      body: `One-time password: ${value}\nInvitation not sent`,
      '[role="alert"]': `The panel holds ${value}`,
      '[data-testid="toast"], [role="status"]': '',
      'h1, h2, [role="heading"]': 'Tenants',
      '[data-secret]': value,
    }
    const locator = (sel: string) => {
      const text = texts[sel] ?? ''
      const node = {
        innerText: async () => text,
        count: async () => (text ? 1 : 0),
        nth: () => node,
        first: () => node,
      }
      return node
    }
    return {
      url: () => 'https://qa.example/admin/tenants',
      locator,
      getByTestId: () => ({ waitFor: async () => undefined, innerText: async () => value }),
      screenshot: async () => undefined,
      waitForTimeout: async () => undefined,
    } as never
  }

  function scenario(steps: unknown[]): Scenario {
    return {
      id: 'fake',
      mode: 'browser',
      language: 'en',
      viewport: '1440x900',
      steps: steps as never,
      cleanup: [{ id: 'c1', actor: 'admin', do: { api: 'GET', path: '/x' }, expect: { status: 200 } }],
    }
  }

  async function play(s: Scenario, page: unknown, notes: string[]): Promise<void> {
    const vars: Record<string, string> = {}
    const reg = new ActorRegistry<Session>(
      {},
      async () => ({ session: { page: page as never, context: {} as never, bearer: async () => 'Bearer admin' }, secrets: [] }),
      vars,
    )
    await playScenario(s, reg, vars, {
      outDir: join(ROOT, 'web', 'test-results', 'uat-browser-offline'),
      base: 'https://qa.example',
      request: { fetch: async () => ({ status: () => 200, text: async () => '{}' }) } as never,
      record: (text) => {
        notes.push(text)
      },
    })
  }

  it('is a known verb and needs the element and the shape', () => {
    expect(
      mutate((s) => s.steps[0].ui.push({ expect_value_shape: { id: 'tenant-first-admin-password', pattern: '^\\S{8,}$' } })),
    ).toEqual([])
    expect(
      mutate((s) => s.steps[0].ui.push({ expect_value_shape: { pattern: '^\\S{8,}$' } })).join(),
    ).toMatch(/needs the test id of the element that holds the value/)
    expect(
      mutate((s) => s.steps[0].ui.push({ expect_value_shape: { id: 'tenant-first-admin-password' } })).join(),
    ).toMatch(/needs the shape the value must have/)
    expect(mutate((s) => s.steps[0].ui.push({ expect_value_shape: { id: 'x', pattern: '([' } })).join()).toMatch(
      /is not a valid pattern/,
    )
  })

  it('names no text of the screen: the catalogue check does not see it', () => {
    const cat = "const m = { slug: 'Slug', menu: 'Register tenant', type: 'Tenant type' }"
    const sc: Scenario = {
      id: 'fake', mode: 'browser', language: 'en', viewport: '1440x900', catalogue: 'c.ts',
      steps: [{ id: 'U1', actor: 'admin', ui: [{ expect_value_shape: { id: 'tenant-first-admin-password', pattern: '^\\S{8,}$' } }] }],
      cleanup: [{ id: 'c1', actor: 'admin', do: { api: 'GET', path: '/x' }, expect: { status: 200 } }],
    }
    expect(validateScenario(sc, cat)).toEqual([])
  })

  it('a value of the right shape passes, and the value never reaches a note', async () => {
    const notes: string[] = []
    const s = scenario([{ id: 'S1', actor: 'admin', ui: [{ expect_value_shape: { id: 'tenant-first-admin-password', pattern: '^\\S{8,}$' } }] }])
    await play(s, fakePanel(VALUE), notes)
    expect(notes).toEqual([])
  })

  it('waits for the value to take the shape: a status that the screen reads again after an action (T-5800)', async () => {
    // web/tests/e2e/uat-browser/driver.ts: the row of a revoked token reads the old status until the list
    // is fetched again, so one read right after the confirm click is not the verdict of the step.
    const reads = ['Active', 'Active', 'Revoked']
    const page = {
      ...(fakePanel('') as object),
      getByTestId: () => ({
        waitFor: async () => undefined,
        innerText: async () => (reads.length > 1 ? reads.shift()! : reads[0]),
      }),
    }
    const s = scenario([{ id: 'S1', actor: 'admin', ui: [{ expect_value_shape: { id: 'token-status', pattern: '^Revoked$' } }] }])
    await play(s, page, [])
    expect(reads).toEqual(['Revoked'])
  })

  it('a value of another shape fails the step with one line that names the shape and not the value', async () => {
    const notes: string[] = []
    // wait_s: the bound the step reads again within, before it gives the verdict.
    const s = scenario([{ id: 'S1', actor: 'admin', wait_s: 1, ui: [{ expect_value_shape: { id: 'tenant-first-admin-password', pattern: '^\\S{8,}$' } }] }])
    await expect(play(s, fakePanel('***'), notes)).rejects.toThrow(
      /^step S1 \| verb expect_value_shape \| expected a value of the shape \^\\S\{8,\}\$ \| saw a value of another shape is shown/,
    )
    await expect(play(s, fakePanel('***'), notes)).rejects.not.toThrow(/Zq8|\*\*\*/)
  })

  it('a secret that is on the screen is masked in the failure line of another verb', async () => {
    const notes: string[] = []
    const s = scenario([{ id: 'S1', actor: 'admin', ui: [{ expect_text: 'Nothing like this' }] }])
    await expect(play(s, fakePanel(VALUE), notes)).rejects.toThrow(/saw The panel holds \*\*\*/)
    await expect(play(s, fakePanel(VALUE), notes)).rejects.not.toThrow(new RegExp(VALUE))
  })

  it('the words of the screen are kept without the secret that is on it', async () => {
    const notes: string[] = []
    const s = scenario([{ id: 'S1', actor: 'admin', ui: [{ record_text: 'the result panel' }] }])
    await play(s, fakePanel(VALUE), notes)
    expect(notes).toHaveLength(1)
    expect(notes[0]).toContain('the result panel')
    expect(notes[0]).not.toContain(VALUE)
  })

  it('the browser scenario of the reset (T-4485) asserts the shape of the password and saves no password', () => {
    const raw = JSON.parse(readFileSync(join(DIR, 'BP-PLATFORM-01-first-admin-reset-ui.json'), 'utf8')) as Scenario
    const shape = raw.steps.flatMap((s) => s.ui ?? []).find((el) => 'expect_value_shape' in el) as
      | { expect_value_shape: { id: string; pattern: string } }
      | undefined
    expect(shape).toBeDefined()
    expect(shape!.expect_value_shape.id).toBe('tenant-first-admin-password')
    expect(shape!.expect_value_shape.pattern).toBe('^\\S{8,}$')
    // Rule 3: a password is never saved by a scenario, and the run never writes it down.
    const saved = raw.steps.flatMap((s) => Object.keys(s.save ?? {}))
    expect(saved.filter((k) => /pass|secret|token/i.test(k))).toEqual([])
    // The throw-away tenant is purged at the end.
    expect(raw.cleanup.map((s) => s.do?.path)).toContain('/api/v1/tenants/${slug}/purge')
  })

  it('the browser scenario of the timesheet (T-4414) saves only paths and restores the role grants as a list', () => {
    const raw = JSON.parse(readFileSync(join(DIR, 'BP-PLATFORM-60-hr-timesheet-ui.json'), 'utf8')) as Scenario
    // The driver reads every save value as a path (readPath): an object there throws at the step.
    for (const step of [...raw.steps, ...raw.cleanup]) {
      for (const path of Object.values(step.save ?? {})) expect(typeof path).toBe('string')
    }
    // The PUT of the cleanup sends a JSON list, never a substituted string.
    const restore = raw.cleanup.find((s) => s.do?.api === 'PUT' && s.do?.path === '/api/v1/tenant/role-grants')
    expect(restore).toBeDefined()
    const body = restore!.do!.body as { role: string; permissions: unknown }
    expect(body.role).toBe('TENANT_ADMIN')
    expect(Array.isArray(body.permissions)).toBe(true)
  })
})

describe('the walk of the labour contract saves a PDF as well (T-5507)', () => {
  // The Word-to-PDF converter is on in QA since 31 Dec 2026 (T-5473), so a Word template has a
  // PDF: the walk saves the empty contract with the PDF button of the dialog of the print action
  // and reads the same file from the route. The Word steps stay.
  const raw = JSON.parse(readFileSync(join(DIR, 'BP-HR-35-contract-and-z2-print-ui.json'), 'utf8')) as Scenario

  /** The test ids the steps click: the buttons of the print action are named by their test id. */
  const clickIds = (): string[] =>
    raw.steps.flatMap((step) =>
      (step.ui ?? []).flatMap((el) => {
        const click = el.click as { id?: string } | undefined
        return typeof click === 'object' && click !== null && typeof click.id === 'string' ? [click.id] : []
      }),
    )

  it('saves the PDF of the empty contract with the button of the dialog', () => {
    expect(clickIds()).toContain('hr-employees-print-empty-save-pdf')
  })

  it('reads the same file from the route', () => {
    const step = raw.steps.find((s) => s.do?.path.includes('format=pdf'))
    expect(step?.do?.path).toBe('/api/v1/modules/hr/employees/print-empty?form=hr_contract&format=pdf&lang=ru')
    expect(step?.expect?.status).toBe(200)
  })

  it('keeps the Word steps of the same file', () => {
    expect(clickIds()).toContain('hr-employees-print-empty-save-word')
    const word = raw.steps.find((s) => s.do?.path.includes('format=docx'))
    expect(word?.do?.path).toBe('/api/v1/modules/hr/employees/print-empty?form=hr_contract&format=docx&lang=ru')
    expect(word?.expect?.status).toBe(200)
  })
})

describe('the cases of the driver spec (T-4485): the spec file is never empty', () => {
  // A playwright spec that collects NO test is an error ("No tests found", exit 1), and the driver
  // is named by the specs that play a scenario file: the change lane plays them for every change
  // that touches the driver, and it names no scenario file and no saved state.
  it('plays one case per scenario file', () => {
    expect(driverCases(['a.json', 'b.json'])).toEqual([
      { title: 'scenario a.json', file: 'a.json' },
      { title: 'scenario b.json', file: 'b.json' },
    ])
  })

  it('holds one case when no scenario file is named', () => {
    const cases = driverCases([])
    expect(cases).toHaveLength(1)
    expect(cases[0].file).toBe('')
    expect(cases[0].title).toContain('UAT_BROWSER_SCENARIO_FILE')
  })
})

describe('the button the user calls by its label', () => {
  // The task filter carries a COUNT BADGE: the visible text of "All Tasks" is "All Tasks 50"
  // (TaskInboxPage.tsx). The robot must find it by the label the user reads (the nightly browser run of
  // 11 Dec 2026 failed on it: `step U3b | verb click | expected button "All Tasks" | saw My Tasks`).
  it('a label with a count badge after it still matches', () => {
    expect(countedLabelRe('All Tasks').test('All Tasks 50')).toBe(true)
    expect(countedLabelRe('All Tasks').test('All Tasks')).toBe(true)
    expect(countedLabelRe('All Tasks').test('My Tasks 35')).toBe(false)
    expect(countedLabelRe('My Tasks').test('My Tasks 35')).toBe(true)
  })
  it('a required field keeps its trailing asterisk out of the way', () => {
    expect(countedLabelRe('Slug').test('Slug *')).toBe(true)
    expect(countedLabelRe('Slug').test('Slug')).toBe(true)
    expect(countedLabelRe('Slug').test('Slug name')).toBe(false)
  })
  it('the label is matched as a whole, not as a part of another text', () => {
    expect(countedLabelRe('Tasks').test('All Tasks 50')).toBe(false)
    expect(countedLabelRe('Tasks').test('Tasks 3')).toBe(true)
  })
})

describe('the order of the rows (T-4482)', () => {
  // The order of a list is what the screen shows of the order the server applied; the verbs of the
  // format could name a row but not its place, so the scenario could not check that a sort really
  // moved the rows. `expect_row_order` names the rows whose relative order the run knows.
  /**
   * A page whose list holds the given FRAMES of rows: the first read sees frame 0, the second read
   * frame 1 and so on (the last frame is held). The list of the screen reloads after a click that
   * changed the order, so a read can see the rows of the OLD order first.
   */
  const rowsPage = (frames: string[][]) => {
    let read = 0
    let current: string[] = frames[0] ?? []
    return {
      locator: () => ({
        count: async () => {
          current = frames[Math.min(read, frames.length - 1)] ?? []
          read += 1
          return current.length
        },
        nth: (i: number) => ({ innerText: async () => current[i] }),
      }),
      screenshot: async () => undefined,
    } as never
  }

  async function play(frames: string[][], order: string[]): Promise<void> {
    const vars: Record<string, string> = {}
    const reg = new ActorRegistry<Session>(
      {},
      async () => ({ session: { page: rowsPage(frames), context: {} as never, bearer: async () => 'Bearer admin' }, secrets: [] }),
      vars,
    )
    const sc: Scenario = {
      id: 'fake',
      mode: 'browser',
      language: 'en',
      viewport: '1440x900',
      // wait_s: 1 -- the bound of the wait of the verb; a short one keeps the offline run quick.
      steps: [{ id: 'S1', actor: 'admin', ui: [{ expect_row_order: order }], wait_s: 1 }],
      cleanup: [{ id: 'c1', actor: 'admin', do: { api: 'POST', path: '/api/v1/tenants/x/purge' }, expect: { status: 200 } }],
    }
    const request = { fetch: async () => ({ status: () => 200, text: async () => '{}' }) }
    await playScenario(sc, reg, vars, {
      outDir: join(ROOT, 'web', 'test-results', 'uat-browser-offline'),
      base: 'https://qa.example',
      request: request as never,
    })
  }

  it('the validator accepts the verb and refuses an unknown one', () => {
    expect(mutate((s) => (s.steps[0].ui = [{ expect_row_order: ['first row', 'second row'] }])).join()).toEqual('')
    expect(mutate((s) => (s.steps[0].ui = [{ expect_row_oder: ['x'] }])).join()).toMatch(/unknown verb "expect_row_oder"/)
  })

  it('the validator refuses a bad list of texts', () => {
    expect(mutate((s) => (s.steps[0].ui = [{ expect_row_order: 'first row' }])).join()).toMatch(/at least two texts/)
    expect(mutate((s) => (s.steps[0].ui = [{ expect_row_order: ['first row'] }])).join()).toMatch(/at least two texts/)
    expect(mutate((s) => (s.steps[0].ui = [{ expect_row_order: ['first row', ''] }])).join()).toMatch(/non-empty texts/)
  })

  it('the rows that hold the texts in that order pass', async () => {
    await expect(play([['alpha row', 'beta row']], ['alpha', 'beta'])).resolves.toBeUndefined()
    // the rows between them may be any: the run names the rows whose relative order it knows
    await expect(play([['alpha row', 'other row', 'beta row']], ['alpha', 'beta'])).resolves.toBeUndefined()
  })

  it('the verb waits for the list to reload: the order that comes later is the order it reads', async () => {
    // the click that changed the order reloads the list: the first read still sees the rows of the
    // old order, the second the rows of the new one. The verb waits for the order, so it passes.
    await expect(play([['beta row', 'alpha row'], ['alpha row', 'beta row']], ['alpha', 'beta'])).resolves.toBeUndefined()
  })

  it('the rows in the other order fail with the one failure line', async () => {
    await expect(play([['beta row', 'alpha row']], ['alpha', 'beta'])).rejects.toThrow(
      /^step S1 \| verb expect_row_order \| expected "alpha" above "beta" \| saw "beta" is above "alpha"/,
    )
  })

  it('a row that is not in the list fails', async () => {
    // the list is shorter than the texts the run names
    await expect(play([['alpha row']], ['alpha', 'beta'])).rejects.toThrow(
      /^step S1 \| verb expect_row_order \| expected 2 rows in the order alpha \| beta \| saw 1 rows in the list/,
    )
    // the list holds as many rows, but none of them holds the text
    await expect(play([['alpha row', 'gamma row']], ['alpha', 'beta'])).rejects.toThrow(
      /^step S1 \| verb expect_row_order \| expected a row with "beta" \| saw no row of the list holds it/,
    )
  })
})

describe('the leave scenarios prove the balance through the register (T-4462)', () => {
  // `expect.json` values are not templated, so these files assert a movement with a `save` path that names it
  // by kind, source and days: a wrong movement reads nothing and the driver fails the step.
  const vars = { order_id: 'o1', cancel_id: 'x1', counted_days: '6', run_id: 'r1' }
  const pathOf = (file: string, step: string, name: string): string => {
    const s = JSON.parse(readFileSync(join(DIR, file), 'utf8')) as Scenario
    const st = [...s.steps, ...s.cleanup].find((x) => x.id === step)
    return subst(st?.save?.[name] ?? '', vars)
  }
  const annual = 'BP-PLATFORM-55-annual-leave-ui.json'
  const setting = 'BP-PLATFORM-57-leave-holidays-setting-ui.json'
  const reason = 'UAT: корректировка r1'
  const cases = [
    { file: annual, step: 'U6b', name: 'taken_id', row: { kind: 'taken', source_id: 'o1', days: '-6.00' }, wrong: { days: '-7.00' } },
    { file: annual, step: 'U6b', name: 'taken_id', row: { kind: 'taken', source_id: 'o1', days: '-6.00' }, wrong: { source_id: 'older' } },
    { file: annual, step: 'c3', name: 'returned_id', row: { kind: 'returned', source_id: 'x1', days: '6.00' }, wrong: { source_id: 'older' } },
    { file: setting, step: 'U4c', name: 'correction_id', row: { kind: 'correction', reason, days: '1.50' }, wrong: { days: '15.00' } },
  ]
  it.each(cases)('$file $step: the right movement is read, $wrong is not', ({ file, step, name, row, wrong }) => {
    const path = pathOf(file, step, name)
    expect(readPath({ movements: [{ ...row, id: 'm1' }] }, path)).toBe('m1')
    expect(readPath({ movements: [{ ...row, ...wrong, id: 'm1' }] }, path)).toBeUndefined()
  })
})

describe('guard: a scenario chooses the year of its days on the working calendar (T-5595)', () => {
  // HrCalendarPage opens on the CURRENT year, and the buttons of a new day and of a swap exist only in a
  // year the company has opened. The scenarios open the year of the month before the run
  // (`previous_month_year`), which in January is not the current year, so the walk has to choose it.
  type Ui = { open?: string; click?: unknown; fill?: Record<string, string> }
  const files = readdirSync(DIR).filter(
    (f) => f.endsWith('.json') && readFileSync(join(DIR, f), 'utf8').includes('menu:Рабочий календарь'),
  )
  it('finds the walks of the calendar screen', () =>
    expect(files).toEqual(expect.arrayContaining(['BP-HR-92-holiday-ui.json', 'BP-HR-93-transfer-ui.json'])))
  it.each(files)('%s fills the year and shows it before any other click', (f) => {
    const s = JSON.parse(readFileSync(join(DIR, f), 'utf8')) as { steps: { ui?: Ui[] }[] }
    const ui = s.steps.flatMap((st) => st.ui ?? [])
    const after = ui.slice(ui.findIndex((el) => el.open === 'menu:Рабочий календарь') + 1)
    expect(after.slice(0, 3)).toEqual([
      { fill: { Год: '${previous_month_year}' } },
      { click: 'Показать год' },
      { expect_visible: 'Дни ${previous_month_year} года' },
    ])
  })
})

describe('guard: the name of the company of a run holds no word the walk asks the screen for (T-5799)', () => {
  // The side menu shows the name of the company on every screen of its users, and a text verb matches a
  // SUBSTRING in any case: a company "UAT deactivate user <run>" answered for the dialog "Deactivate user"
  // and for the button "Deactivate", so one check was always red and the others were always green.
  type Step = { ui?: Record<string, unknown>[] }
  const clashes = (steps: Step[]): string[] => {
    const ui = steps.flatMap((s) => s.ui ?? [])
    const names = ui.flatMap((el) => {
      const name = (el.fill as Record<string, string> | undefined)?.Name
      // The variables of the run are no text of the file: '${slug}' must not answer for the label "Slug".
      return name ? [name.replace(/\$\{[^}]*\}/g, '').toLowerCase()] : []
    })
    return ui.flatMap((el) =>
      [el.expect_visible, el.expect_text, el.expect_not_text].filter(
        (text): text is string => typeof text === 'string' && names.some((name) => name.includes(text.toLowerCase())),
      ),
    )
  }

  it('BP-TENANT-ADMIN-06-deactivate-user-ui.json', () => {
    const raw = JSON.parse(readFileSync(join(DIR, 'BP-TENANT-ADMIN-06-deactivate-user-ui.json'), 'utf8')) as { steps: Step[] }
    expect(clashes(raw.steps)).toEqual([])
  })
})
