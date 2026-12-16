// @vitest-environment node
/** T-1520 D1..D3 and M1: the design note docs/design/process-designer.md stays in step with the code and the
 *  shipped packs, and the diagram's message catalogue has the same ids in en, ru and kk. */
import { describe, expect, it } from 'vitest'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import fg from 'fast-glob'
import { FORMAT_KEYS } from '../diagramConfig'
import { processDiagramMessages } from '@/i18n/processDiagramMessages'

const REPO = join(__dirname, '..', '..', '..', '..', '..')
const NOTE = readFileSync(join(REPO, 'docs/design/process-designer.md'), 'utf8')

function section(heading: string): string {
  const i = NOTE.indexOf(`## ${heading}`)
  expect(i).toBeGreaterThanOrEqual(0)
  const j = NOTE.indexOf('\n## ', i + 3)
  return NOTE.slice(i, j < 0 ? undefined : j)
}

type Pack = { definitions?: { graph?: { nodes?: { attributes?: unknown }[] } }[] }

const BASE_KEYS = [...new Set<string>([...Object.values(FORMAT_KEYS).flat(), 'form_schema', 'module_writes', 'endpoint', 'service_id', 'distinct_from'])]

/** Per key without a decision: what to do, then a `failed-file:` line for each pack that ships it (the note itself
 *  for a key of the code), so the team's checks give the red to the change that brought the key (T-4641). */
function undecidedKeys(inventory: string, packs: Record<string, Pack>): string[] {
  const table = inventory.split('\n').filter((l) => l.startsWith('|'))
  const decided = (key: string) => table.some((l) => l.includes(`\`${key}\``) && /SHOWN|SUMMARISED|DOCUMENTED|IGNORED/.test(l))
  const sources = new Map<string, Set<string>>(BASE_KEYS.map((k) => [k, new Set<string>()]))
  for (const [rel, pack] of Object.entries(packs)) {
    for (const d of pack.definitions ?? []) {
      for (const n of d.graph?.nodes ?? []) {
        const a = typeof n.attributes === 'string' ? (JSON.parse(n.attributes) as object) : n.attributes
        if (a && typeof a === 'object') for (const k of Object.keys(a)) sources.set(k, (sources.get(k) ?? new Set<string>()).add(rel))
      }
    }
  }
  return [...sources]
    .filter(([key]) => !decided(key))
    .flatMap(([key, rels]) => [
      `\`${key}\` has no row with a decision (SHOWN, SUMMARISED, DOCUMENTED or IGNORED): add it to "What the definition holds" in docs/design/process-designer.md`,
      ...(rels.size > 0 ? [...rels] : ['docs/design/process-designer.md']).map((f) => `failed-file: ${f}`),
    ])
}

describe('process designer note', () => {
  it('D1 has the required sections and a licence on every library row', () => {
    for (const h of ['Library choice', 'What the definition holds', 'Instance path', 'Accessibility', 'Large definitions']) section(h)
    const rows = section('Library choice')
      .split('\n')
      .filter((l) => l.startsWith('|') && !l.startsWith('|---') && !l.startsWith('| option'))
    expect(rows.length).toBeGreaterThanOrEqual(3)
    for (const r of rows) expect(r).toMatch(/MIT|Apache|EPL|n\/a/)
  })

  it('D2 every known key and every shipped attribute key is in the inventory with a decision', () => {
    const packs = Object.fromEntries(
      fg.sync('priv/modules/*/pack.json', { cwd: REPO }).map((rel) => [rel, JSON.parse(readFileSync(join(REPO, rel), 'utf8')) as Pack]),
    )
    expect(Object.keys(packs).length).toBeGreaterThan(0)
    const problems = undecidedKeys(section('What the definition holds'), packs)
    expect(problems, ['attribute keys without a decision in the note', ...problems, ''].join('\n')).toEqual([])
  })

  it('D2 still fails on a real mismatch and names the file that brought the key', () => {
    const table = [...BASE_KEYS, 'decided_key'].map((k) => `| \`${k}\` | SHOWN |`).join('\n')
    const pack = (attributes: unknown): Pack => ({ definitions: [{ graph: { nodes: [{ attributes }] } }] })
    expect(undecidedKeys(table, { 'priv/modules/a/pack.json': pack({ decided_key: 1 }) })).toEqual([])
    expect(undecidedKeys(table, { 'priv/modules/b/pack.json': pack('{"new_key":1}') })).toEqual([
      '`new_key` has no row with a decision (SHOWN, SUMMARISED, DOCUMENTED or IGNORED): add it to "What the definition holds" in docs/design/process-designer.md',
      'failed-file: priv/modules/b/pack.json',
    ])
    expect(undecidedKeys('', {}).at(-1)).toBe('failed-file: docs/design/process-designer.md')
  })

  it('D3 the instance-path section names its evidence sources', () => {
    const s = section('Instance path')
    for (const term of ['affected.node_id', 'TASK_COMPLETED', 'next_cursor', 'a parallel join is shown done once anything after it has certainly run']) {
      expect(s).toContain(term)
    }
  })
})

describe('processDiagram messages', () => {
  it('M1 en, ru and kk have the same ids; the page switch and badge are translated', () => {
    const en = Object.keys(processDiagramMessages.en).sort()
    expect(Object.keys(processDiagramMessages.ru).sort()).toEqual(en)
    expect(Object.keys(processDiagramMessages.kk).sort()).toEqual(en)
    for (const id of en) {
      expect(id.startsWith('processDiagram.')).toBe(true)
      for (const l of ['en', 'ru', 'kk'] as const) expect(processDiagramMessages[l][id].trim()).not.toBe('')
    }
    for (const id of ['group', 'diagram', 'editor', 'unsavedBadge'].map((x) => `processDiagram.view.${x}`)) {
      expect(processDiagramMessages.ru[id]).not.toBe(processDiagramMessages.en[id])
      expect(processDiagramMessages.kk[id]).not.toBe(processDiagramMessages.en[id])
    }
  })
})
