/** T-4654: the verb `expect_readable_refusal`, played through `playScenario` on a fake page with the REAL `expect` of
 *  Playwright (no mock of `@playwright/test`): the verb used `expect.poll().toSatisfy`, a matcher of Vitest that
 *  Playwright does not have, so it failed every time, also with the refusal on the screen (nightly run of 17 Dec 2026). */
import { describe, expect, it } from 'vitest'

import { ActorRegistry } from '../e2e/uat-browser/actors'
import { playScenario, type Session } from '../e2e/uat-browser/driver'
import type { Scenario } from '../e2e/uat-browser/format'

/** A field "Slug" whose `aria-describedby` names the given ids, and the texts those ids hold. */
function fakePage(texts: Record<string, string>) {
  const none = {
    first: () => none,
    count: async () => 0,
    innerText: async (): Promise<string> => {
      throw new Error('no such element')
    },
  }
  const byId = (id: string) => (id in texts ? { ...none, innerText: async () => texts[id] } : none)
  const input = {
    first: () => input,
    getAttribute: async () => Object.keys(texts).join(' ') || null,
    locator: () => none,
  }
  return {
    getByLabel: () => input,
    locator: (sel: string) => {
      const id = /^\[id="(.+)"\]$/.exec(sel)?.[1]
      return id ? byId(id) : none
    },
    screenshot: async () => undefined,
    url: () => 'https://qa.example/',
  }
}

async function play(texts: Record<string, string>): Promise<void> {
  const s = {
    id: 'T-4654-refusal', bp_entry: 'BP-PLATFORM-48', mode: 'browser', language: 'en', viewport: '1440x900', inputs: [],
    steps: [{ id: 'U6', actor: 'admin', wait_s: 1, ui: [{ expect_readable_refusal: 'Slug' }] }], cleanup: [],
  } as unknown as Scenario
  const actors = new ActorRegistry<Session>(
    {},
    async () => ({ session: { page: fakePage(texts) as never, context: {} as never, bearer: async () => 'Bearer admin' }, secrets: [] }),
  )
  await playScenario(s, actors, {}, { outDir: '/tmp/uat-browser-driver-refusal', base: 'https://qa.example', request: {} as never })
}

describe('expect_readable_refusal', () => {
  it('passes when a sentence stands under the field', async () => {
    await expect(play({ ':r1:-error': 'This id is reserved. Choose another one.' })).resolves.toBeUndefined()
  })

  it('fails on the generic failure and names what was seen', async () => {
    await expect(play({ ':r1:-error': 'The action failed, try again.' })).rejects.toThrow(
      'saw The action failed, try again.',
    )
  })

  it('does not take the hint of the field for a refusal', async () => {
    await expect(play({ ':r1:-hint': 'The short name of the company, used in its web address.' })).rejects.toThrow(
      /expect_readable_refusal/,
    )
  })
})
