/** T-4362 (BP-PLATFORM-48): offline tests of the Mailpit reader of the browser scenario driver. No tunnel, no browser:
 *  the client is GET-only (the ONE fence test), finds the mail of THIS run by recipient and arrival, keeps the password out
 *  of every line, and the mail step / blank actor obey the format validator. */
import { readFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import { failureLine, validateScenario } from '../e2e/uat-browser/format'
import { extractFirst, findMailText, mailpitGet, mailpitReachable, type FetchLike } from '../e2e/uat-browser/mailpit'

const FILE = join(resolve(__dirname, '..', '..', '..'), 'test', 'uat', 'browser', 'BP-PLATFORM-01-first-admin-ui.json')
const SECRET = 'Zq8-one-time-VALUE'

function fakeMailpit(calls: { method: string; url: string }[] = []): FetchLike {
  const messages = [
    { ID: 'old', Subject: 'Your workspace account', Created: '2026-12-10T01:00:00Z', To: [{ Address: 'uat-tmp-a@gmail.com' }] },
    { ID: 'other', Subject: 'Your workspace account', Created: '2026-12-10T03:00:00Z', To: [{ Address: 'someone@gmail.com' }] },
    { ID: 'mine', Subject: 'Your workspace account', Created: '2026-12-10T03:00:05Z', To: [{ Address: 'UAT-tmp-a@gmail.com' }] },
  ]
  return async (url, init) => {
    calls.push({ method: init.method, url })
    const ok = (body: unknown) => ({ ok: true, status: 200, json: async () => body })
    if (url.includes('/api/v1/message/mine')) return ok({ Text: `Hello\nUser name: uat-tmp-a@gmail.com\nTemporary password: ${SECRET}\n\nbye` })
    if (url.includes('/api/v1/messages')) return ok({ messages })
    return { ok: false, status: 404, json: async () => ({}) }
  }
}

describe('mailpit client: GET only', () => {
  it('refuses DELETE, PUT, POST and PATCH before any request is made', async () => {
    const calls: { method: string; url: string }[] = []
    for (const m of ['DELETE', 'PUT', 'POST', 'PATCH']) {
      await expect(mailpitGet('/api/v1/messages', fakeMailpit(calls), m)).rejects.toThrow(/refused/)
    }
    expect(calls).toEqual([])
  })
  it('every request of a mail lookup is a GET', async () => {
    const calls: { method: string; url: string }[] = []
    await findMailText({ to: 'uat-tmp-a@gmail.com', since: Date.parse('2026-12-10T02:00:00Z') }, fakeMailpit(calls))
    expect(calls.length).toBe(2)
    expect(calls.every((c) => c.method === 'GET')).toBe(true)
  })
})

describe('finding the mail of this run', () => {
  it('matches the recipient (any case) and arrival after the start, not an older or another recipient mail', async () => {
    const text = await findMailText({ to: 'uat-tmp-a@gmail.com', since: Date.parse('2026-12-10T02:00:00Z'), subject: 'Your workspace account' }, fakeMailpit())
    expect(extractFirst(text ?? '', '^Temporary password: (.+)$')).toBe(SECRET)
  })
  it('answers undefined while the mail has not arrived', async () => {
    expect(await findMailText({ to: 'uat-tmp-a@gmail.com', since: Date.parse('2026-12-10T04:00:00Z') }, fakeMailpit())).toBeUndefined()
  })
  it('a down tunnel is "not reachable", not an error', async () => {
    const down: FetchLike = async () => {
      throw new Error('ECONNREFUSED')
    }
    expect(await mailpitReachable(down)).toBe(false)
    expect(await mailpitReachable(fakeMailpit())).toBe(true)
  })
  it('a missing pattern fails without quoting the mail', () => {
    expect(() => extractFirst(`x ${SECRET}`, '^nothing: (.+)$')).toThrow(/no text matching/)
    try {
      extractFirst(`x ${SECRET}`, '^nothing: (.+)$')
    } catch (e) {
      expect(String(e)).not.toContain(SECRET)
    }
  })
  it('the failure line of a later step redacts the password', () => {
    expect(failureLine({ id: 'U6', verb: 'fill', expected: 'field', saw: `typed ${SECRET}` }, [SECRET])).not.toContain(SECRET)
  })
})

describe('the scenario file of S1b', () => {
  const s = JSON.parse(readFileSync(FILE, 'utf8')) as Record<string, any> // eslint-disable-line @typescript-eslint/no-explicit-any
  it('obeys the format', () => expect(validateScenario(s)).toEqual([]))
  it('reads the password into a variable whose name says it is a secret', () => {
    const mail = s.steps.find((x: { mail?: unknown }) => x.mail).mail
    expect(Object.keys(mail.save)).toEqual(['first_password'])
  })
  it('a mail step needs a recipient and a pattern, and cleanup is never mail', () => {
    const bad = structuredClone(s)
    bad.steps[4].mail = { subject: 'x', save: {} }
    bad.cleanup[0].mail = { to: 'a@b.c', save: { p: '(.+)' } }
    const p = validateScenario(bad)
    expect(p.some((x) => x.includes('mail needs'))).toBe(true)
    expect(p.some((x) => x.includes('exactly one'))).toBe(true)
  })
})
