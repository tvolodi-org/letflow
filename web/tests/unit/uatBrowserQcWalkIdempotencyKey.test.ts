/** T-5543 (BP-MES-16): the `Idempotency-Key` header of a write step of the QC walk.
 *
 *  The QC routes of the MES module read the key from the HEADER
 *  (lib/letflow/modules/mes_core/router.ex::idempotency_key/1) and refuse the write with 400
 *  `idempotency_key_required` without it, so a walk of such a route cannot carry the key in the
 *  body (the route refuses a body key outside its own list with 422 field_not_allowed). The
 *  scenario format carries the key on the step itself (`do.idempotency_key`), and the driver
 *  sends it as the `Idempotency-Key` header.
 *
 *  Three things are proved here, all of them without a browser and without QA:
 *  1. the driver sends the key as the header, with the variables of the run substituted;
 *  2. the format refuses a key that is empty, not a text or longer than the 200 bytes the route reads;
 *  3. the walk of the row carries a key on every write of a mes_core route, except on the steps that
 *     ask for the refusal of a write without one.
 */
import { mkdtempSync, readFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { describe, expect, it } from 'vitest'

import { ActorRegistry } from '../e2e/uat-browser/actors'
import { playScenario, type Session } from '../e2e/uat-browser/driver'
import { validateScenario, type ApiCall, type Scenario } from '../e2e/uat-browser/format'

const ROOT = resolve(__dirname, '..', '..', '..')

/** The scenario of one API step: the step under test and a cleanup that asks nothing of the product. */
function scenario(call: unknown): Scenario {
  return {
    id: 'T-5543-idempotency-key',
    bp_entry: 'BP-MES-16',
    mode: 'browser',
    language: 'en',
    viewport: '1440x900',
    inputs: [],
    steps: [{ id: 'S1', actor: 'admin', do: call as ApiCall, expect: { status: 200 } }],
    cleanup: [{ id: 'c1', actor: 'admin', do: { api: 'GET', path: '/api/v1/me' }, expect: { status: 200 } }],
  } as unknown as Scenario
}

/** The page of the fake session: the driver takes the picture of every step (it asks the page for
 *  the mask of the secret fields), so the fake needs the locator and the screenshot. */
const fakePage = { locator: () => ({}), screenshot: async () => undefined, waitForTimeout: async () => undefined } as never

/** The headers the driver sent, one list per call. */
async function sentHeaders(call: unknown, vars: Record<string, string> = {}): Promise<Record<string, string>[]> {
  const sent: Record<string, string>[] = []
  const request = {
    fetch: async (_url: string, o: { headers: Record<string, string> }) => {
      sent.push(o.headers)
      return { status: () => 200, text: async () => '{}' }
    },
  }
  const actors = new ActorRegistry<Session>(
    {},
    async () => ({
      session: { page: fakePage, context: {} as never, bearer: async () => 'Bearer admin' },
      secrets: [],
    }),
  )
  await playScenario(scenario(call), actors, vars, {
    outDir: mkdtempSync(join(tmpdir(), 'uat-browser-qc-idempotency-key-')),
    base: 'https://qa.example',
    request: request as never,
  })
  return sent
}

describe('the idempotency key of an API step', () => {
  it('is sent as the Idempotency-Key header, with the variables of the run substituted', async () => {
    const sent = await sentHeaders({ api: 'POST', path: '/api/v1/x', body: {}, idempotency_key: 'k-${run_id}' }, { run_id: 'r1' })
    expect(sent[0]).toEqual({ authorization: 'Bearer admin', 'idempotency-key': 'k-r1' })
  })

  it('adds no header to a step that names none', async () => {
    const sent = await sentHeaders({ api: 'GET', path: '/api/v1/x' })
    expect(sent[0]).toEqual({ authorization: 'Bearer admin' })
  })

  it('is refused by the format when it is empty, not a text or longer than 200 bytes', () => {
    for (const bad of ['', '  ', 7, 'x'.repeat(201)]) {
      const problems = validateScenario(scenario({ api: 'POST', path: '/api/v1/x', idempotency_key: bad }))
      expect(problems.join('\n')).toContain('idempotency_key')
    }
    expect(validateScenario(scenario({ api: 'POST', path: '/api/v1/x', idempotency_key: 'ok' })).join('\n')).not.toContain('idempotency_key')
  })

  it('every write of a mes_core route of the BP-MES-16 walk carries one, except the step that asks for that refusal', () => {
    const walk = JSON.parse(readFileSync(join(ROOT, 'test', 'uat', 'browser', 'BP-MES-16-qc-sample-result-decision.json'), 'utf8')) as {
      steps: { id: string; do?: ApiCall; expect?: { status?: number } }[]
    }
    const writes = walk.steps.filter((s) => s.do?.api === 'POST' && s.do.path.startsWith('/api/v1/modules/mes_core'))
    expect(writes.length).toBeGreaterThan(20)
    for (const step of writes) {
      // the one step that asks for the refusal of a write without the key is the only one without a key
      expect(`${step.id}: ${step.do?.idempotency_key === undefined}`).toBe(`${step.id}: ${step.expect?.status === 400}`)
    }
  })
})
