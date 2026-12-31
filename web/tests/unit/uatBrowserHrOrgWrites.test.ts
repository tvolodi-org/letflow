/**
 * The HR files of the browser leg write the company's organisation through the module `org`
 * router. The router refuses a create body without `idempotency_key` and a body key outside the
 * write function's own list (`active` is one: the server sets it), both with 422, so such a step
 * is red on its first night (BP-HR-21-new-order-menu-ui, step O1). The format guard does not read
 * bodies; this file does.
 */
import { readFileSync, readdirSync } from 'node:fs'
import { resolve } from 'node:path'
import { describe, expect, it } from 'vitest'

const CORPUS = resolve(__dirname, '../../../test/uat/browser')

// The create lists: lib/letflow/modules/org/masters.ex::create_legal_entity and create_site,
// units.ex::create_unit, people.ex::create_position (the optional requisites are left out).
const ALLOWED: Record<string, string[]> = {
  'legal-entities': ['code', 'name', 'bin'],
  sites: ['code', 'name', 'legal_entity_id'],
  units: ['code', 'name', 'legal_entity_id', 'site_id', 'parent'],
  positions: ['code', 'name', 'org_unit_id'],
}

interface Call {
  api: string
  path: string
  body?: Record<string, unknown>
}
interface Step {
  id: string
  do?: Call
}

const writes = readdirSync(CORPUS)
  .filter((name) => name.startsWith('BP-HR-') && name.endsWith('.json'))
  .flatMap((name) => {
    const file = JSON.parse(readFileSync(resolve(CORPUS, name), 'utf8')) as {
      steps: Step[]
      cleanup?: Step[]
    }
    return [...file.steps, ...(file.cleanup ?? [])].flatMap((step) => {
      const route = /^\/api\/v1\/modules\/org\/([a-z-]+)$/.exec(step.do?.path ?? '')?.[1]
      if (step.do?.api !== 'POST' || route === undefined || !(route in ALLOWED)) return []
      return [{ where: `${name} ${step.id}`, route, body: step.do.body ?? {} }]
    })
  })

describe('the organisation writes of the HR browser files', () => {
  it('finds the writes of the BP-HR-21 new-order menu file', () => {
    const found = writes.filter((w) => w.where.startsWith('BP-HR-21-new-order-menu-ui.json'))
    expect(found.map((w) => w.route)).toEqual(['legal-entities', 'sites', 'units', 'positions'])
  })

  it('carries an idempotency key of the run on every write', () => {
    const bad = writes.filter(
      (w) => !/^\S*\$\{run_id\}\S*$/.test(String(w.body.idempotency_key ?? '')),
    )
    expect(bad.map((w) => w.where)).toEqual([])
  })

  it('never uses one idempotency key twice', () => {
    const keys = writes.map((w) => w.body.idempotency_key).filter((k) => k !== undefined)
    expect(keys.filter((k, i) => keys.indexOf(k) !== i)).toEqual([])
  })

  it('sends no body key the server refuses', () => {
    const bad = writes.flatMap((w) =>
      Object.keys(w.body)
        .filter((k) => k !== 'idempotency_key' && !ALLOWED[w.route].includes(k))
        .map((k) => `${w.where}: ${k}`),
    )
    expect(bad).toEqual([])
  })
})

// The driver reads `expect.json` raw and never substitutes a variable, so such a path can never
// hold (BP-HR-71-card-documents-ui, step U12). A `save` path is substituted.
describe('the expect.json of the HR browser files', () => {
  it('holds no variable', () => {
    const bad = readdirSync(CORPUS)
      .filter((name) => name.startsWith('BP-HR-') && name.endsWith('.json'))
      .flatMap((name) => {
        const file = JSON.parse(readFileSync(resolve(CORPUS, name), 'utf8')) as {
          steps: { id: string; expect?: { json?: unknown } }[]
          cleanup?: { id: string; expect?: { json?: unknown } }[]
        }
        return [...file.steps, ...(file.cleanup ?? [])]
          .filter((step) => JSON.stringify(step.expect?.json ?? {}).includes('${'))
          .map((step) => `${name} ${step.id}`)
      })
    expect(bad).toEqual([])
  })
})
