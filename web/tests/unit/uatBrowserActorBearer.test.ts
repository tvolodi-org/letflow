// @vitest-environment node
/**
 * T-5514: the token of an actor who signs in is the token of THAT actor. The night of 31 Dec 2026: the
 * first API step of a `blank` actor came right after the click on "Sign In", the driver (no request of
 * the actor seen yet) navigated the actor's page to the PLATFORM address, the saved state of the leg
 * signed it in there, and every later API step of the company's administrator carried the platform
 * administrator's token (BP-HR-03: the legal company went into the throw-away company, the site
 * answered 404 legal_entity_not_found). No browser here: the page is a fake that keeps the driver's
 * request listener and answers its waits.
 */
import { describe, expect, it } from 'vitest'
import { realOpener } from '../e2e/uat-browser/driver'

const PLATFORM = 'https://qa.example'
const TENANT = 'https://uat-tmp-x.letflow.qa.example'

type Req = { headers: () => Record<string, string>; url: () => string }
const req = (origin: string, token: string): Req => ({ headers: () => ({ authorization: token }), url: () => `${origin}/api/v1/me/access` })

/** A page at `url`. `onWait` is what the app requests while the driver waits; `goto` of an address makes
 *  the app of that address request with its own token (on the platform: the saved state of the leg). */
function fakePage(url: string, onWait?: Req) {
  const visited: string[] = []
  const listeners: ((r: Req) => void)[] = []
  const waiting: { match: (r: Req) => boolean; done: (r: Req) => void }[] = []
  const emit = (r: Req) => {
    listeners.forEach((l) => l(r))
    waiting.filter((w) => w.match(r)).forEach((w) => w.done(r))
  }
  const field = { first: () => ({ fill: async () => undefined, click: async () => undefined }) }
  const page = {
    url: () => url,
    on: (_: string, l: (r: Req) => void) => void listeners.push(l),
    context: () => ({}),
    getByLabel: () => field,
    getByRole: () => field,
    waitForURL: async () => undefined,
    waitForRequest: (match: (r: Req) => boolean) =>
      new Promise<Req>((done, fail) => {
        waiting.push({ match, done })
        // the request of the app lands a moment later; with none, the wait runs out
        setTimeout(() => (onWait ? emit(onWait) : fail(new Error('timeout'))), 0)
      }),
    goto: async (to: string) => {
      visited.push(to)
      url = to
      if (to.startsWith('http')) setTimeout(() => emit(to.startsWith(TENANT) ? req(TENANT, 'Bearer company') : req(PLATFORM, 'Bearer platform')), 0)
    },
  }
  return { page, visited, emit }
}

async function actorOf(f: ReturnType<typeof fakePage>, login: 'blank' | 'password') {
  const context = { addInitScript: async () => undefined, newPage: async () => f.page }
  const browser = { newContext: async () => context }
  const open = realOpener({} as never, browser as never, PLATFORM, 'en', { width: 1, height: 1 })
  return (await open('tenant_admin', login === 'blank' ? { login, base: TENANT } as never : { login }, {})).session
}

describe('T-5514: the token of an actor who signs in', () => {
  it('an API step right after the sign-in click waits for the app and does not navigate the page away', async () => {
    const f = fakePage(`${TENANT}/auth/callback?code=1`, req(TENANT, 'Bearer company'))
    const s = await actorOf(f, 'blank')
    expect(await s.bearer()).toBe('Bearer company')
    expect(f.visited).toEqual([])
  })

  it('a request to another address does not replace the token of the actor', async () => {
    const f = fakePage(`${TENANT}/`)
    const s = await actorOf(f, 'blank')
    f.emit(req(TENANT, 'Bearer company'))
    f.emit(req(PLATFORM, 'Bearer platform'))
    expect(await s.bearer()).toBe('Bearer company')
  })

  it('an actor whose page was never loaded opens its OWN address, not the platform', async () => {
    const f = fakePage('about:blank')
    const s = await actorOf(f, 'blank')
    expect(await s.bearer()).toBe('Bearer company')
    expect(f.visited).toEqual([TENANT])
  })

  it('a loaded page that makes no request is opened once, on the own address', async () => {
    const f = fakePage(`${TENANT}/`)
    const s = await actorOf(f, 'blank')
    expect(await s.bearer()).toBe('Bearer company')
    expect(f.visited).toEqual([TENANT])
  })

  it('a password actor right after its sign-in is not navigated either', async () => {
    const f = fakePage(`${PLATFORM}/auth/callback?code=1`, req(PLATFORM, 'Bearer person'))
    const s = await actorOf(f, 'password')
    f.visited.length = 0 // the opener's own visit of the sign-in form
    expect(await s.bearer()).toBe('Bearer person')
    expect(f.visited).toEqual([])
  })
})
