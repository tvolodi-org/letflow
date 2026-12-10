/** T-4372 (BP-PLATFORM-48): the run keeps the WORDS of a screen and of a mail as text, not only pictures.
 *  Offline: no QA, no browser, no tunnel. Three things are proved here:
 *    1. the format accepts the new verb `record_text` and refuses a nameless one;
 *    2. the driver records the host of the page and its visible text, with every secret masked out of it;
 *    3. the mail step records the subject and the first lines of the body, and the one-time password is NOT in them. */
import { describe, expect, it } from 'vitest'
import { ActorRegistry } from '../e2e/uat-browser/actors'
import { playScenario, visibleText, type Session } from '../e2e/uat-browser/driver'
import { validateScenario, type Scenario } from '../e2e/uat-browser/format'
import type { FetchLike } from '../e2e/uat-browser/mailpit'

const SECRET = 'Zq8-one-time-VALUE'

/** A page that shows what a sign-in page shows; the value of a password field is not text (as in a browser). */
function fakePage(host: string, text: string) {
  return {
    url: () => `https://${host}/realms/t-x/login-actions/authenticate`,
    locator: () => ({ innerText: async () => text }),
    screenshot: async () => undefined,
    waitForTimeout: async () => undefined,
  } as never
}

function fakeMailpit(): FetchLike {
  const messages = [
    { ID: 'mine', Subject: 'Your workspace account', Created: '2026-12-10T03:00:05Z', To: [{ Address: 'uat-tmp-a@gmail.com' }] },
  ]
  return async (url) => {
    const ok = (body: unknown) => ({ ok: true, status: 200, json: async () => body })
    if (url.includes('/api/v1/message/mine')) return ok({ Text: `Hello\nTemporary password: ${SECRET}\nUse it once.\nbye` })
    if (url.includes('/api/v1/messages')) return ok({ messages })
    return { ok: false, status: 404, json: async () => ({}) }
  }
}

function scenario(steps: unknown[], cleanup: unknown[] = []): Scenario {
  return {
    id: 'fake',
    mode: 'browser',
    language: 'en',
    viewport: '1440x900',
    steps: steps as never,
    cleanup: cleanup as never,
  }
}

async function play(s: Scenario, page: unknown, notes: string[], mailFetch?: FetchLike, extraVars: Record<string, string> = {}): Promise<void> {
  const vars: Record<string, string> = { slug: 'uat-tmp-a', first_password: '', ...extraVars }
  const reg = new ActorRegistry<Session>(
    {},
    async () => ({ session: { page: page as never, context: {} as never, bearer: async () => 'Bearer admin' }, secrets: [] }),
    vars,
  )
  await playScenario(s, reg, vars, {
    outDir: 'web/test-results/uat-browser-record',
    base: 'https://qa.example',
    request: { fetch: async () => ({ status: () => 200, text: async () => '{}' }) } as never,
    mailFetch,
    since: Date.parse('2026-12-10T02:00:00Z'),
    record: (text) => {
      notes.push(text)
    },
  })
}

describe('the verb record_text', () => {
  it('is a known verb and needs the name of the note', () => {
    const s = { id: 'x', mode: 'browser', language: 'en', viewport: '1440x900', steps: [{ id: 'S1', actor: 'admin', ui: [{ record_text: 'the sign-in page' }] }], cleanup: [{ id: 'c1', actor: 'admin', do: { api: 'GET', path: '/x' }, expect: { status: 200 } }] }
    expect(validateScenario(s)).toEqual([])
    const bad = structuredClone(s)
    bad.steps[0].ui = [{ record_text: '  ' }]
    expect(validateScenario(bad).join()).toMatch(/record_text needs the name of the note/)
  })
  it('names no text of the screen: the catalogue check does not see it', () => {
    const s = { id: 'x', mode: 'browser', language: 'en', viewport: '1440x900', catalogue: 'c.ts', steps: [{ id: 'S1', actor: 'admin', ui: [{ record_text: 'a note nobody sees' }] }], cleanup: [{ id: 'c1', actor: 'admin', do: { api: 'GET', path: '/x' }, expect: { status: 200 } }] }
    expect(validateScenario(s, 'const nothing = 1')).toEqual([])
  })
})

describe('the driver records the words of the page', () => {
  it('keeps the host of the page and its visible text', async () => {
    const notes: string[] = []
    await play(scenario([{ id: 'S1', actor: 'admin', ui: [{ record_text: 'the sign-in page' }] }]), fakePage('auth.qa.bizdala.com', 'Sign in\nUsername or email\nPassword\nSign In'), notes)
    expect(notes).toHaveLength(1)
    expect(notes[0]).toContain('the sign-in page')
    expect(notes[0]).toContain('auth.qa.bizdala.com')
    expect(notes[0]).toContain('Username or email')
    expect(notes[0]).toContain('Sign In')
  })
  it('masks a secret out of the text it keeps', async () => {
    const notes: string[] = []
    const page = fakePage('auth.qa.bizdala.com', `Welcome\n${SECRET}\nSign In`)
    await play(scenario([{ id: 'S1', actor: 'admin', ui: [{ record_text: 'the sign-in page' }] }]), page, notes, undefined, { first_password: SECRET })
    expect(notes[0]).not.toContain(SECRET)
    expect(notes[0]).toContain('***')
    expect(await visibleText(page, [SECRET])).not.toContain(SECRET)
    expect(await visibleText(page, [SECRET])).toContain('***')
  })
})

describe('the mail step records the words of the mail', () => {
  it('keeps the subject and the first lines of the body, and never the one-time password', async () => {
    const notes: string[] = []
    const s = scenario(
      [{ id: 'S1', actor: 'admin', mail: { to: 'uat-tmp-a@gmail.com', subject: 'Your workspace account', save: { first_password: '^Temporary password: (.+)$' } } }],
      [{ id: 'c1', actor: 'admin', do: { api: 'GET', path: '/x' }, expect: { status: 200 } }],
    )
    await play(s, fakePage('qa.example', ''), notes, fakeMailpit())
    expect(notes).toHaveLength(1)
    expect(notes[0]).toContain('subject: Your workspace account')
    expect(notes[0]).toContain('Use it once.')
    expect(notes[0]).not.toContain(SECRET)
    expect(notes[0]).toContain('***')
  })
})
