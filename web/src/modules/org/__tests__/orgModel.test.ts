/** P1 — GH 3609 / REQ-669: the pure helpers. */
import { describe, expect, it } from 'vitest'
import type { TreeNode } from '@/components/ui/TreeView'
import { ORG_REASONS, binValid, branchIds, buildUnitTree, countNodes, descendantIds, errorMessageId, filterNodes, moveTargets, positionsOfUnit, reasonOf, unitOptions, withCurrent, unitPath, unitTreeNodes } from '../orgModel'
import { rec } from './orgTestKit'

const u = (id: string, code: string, parent?: string, active = true) =>
  ({ ...rec(id, 'org_unit', { code, ...(parent ? { parent } : {}) }), field_values: { code, active, ...(parent ? { parent } : {}) } })

const rows = [u('c', 'A1.1', 'b'), u('b', 'A1', 'a'), u('a', 'A'), u('z', 'B'), u('orphan', 'C', 'gone')]

describe('P1 orgModel', () => {
  it('buildUnitTree orders parents before children and sorts siblings by code', () => {
    const tree = buildUnitTree(rows)
    expect(tree.map((r) => [r.record.record_id, r.depth])).toEqual([
      ['a', 0], ['b', 1], ['c', 2], ['z', 0], ['orphan', 0],
    ])
  })

  it('descendantIds and moveTargets exclude the unit and its subtree and retired rows', () => {
    expect([...descendantIds(rows, 'a')].sort()).toEqual(['b', 'c'])
    const withRetired = [...rows, u('r', 'R', undefined, false)]
    expect(moveTargets(withRetired, 'a').map((r) => r.record_id).sort()).toEqual(['orphan', 'z'])
  })

  it('does not loop on a cycle in loaded data', () => {
    expect(buildUnitTree([u('x', 'X', 'y'), u('y', 'Y', 'x')])).toEqual([])
  })

  it('binValid wants exactly 12 digits', () => {
    expect(binValid('123456789012')).toBe(true)
    expect(binValid('12345678901')).toBe(false)
    expect(binValid('12345678901a')).toBe(false)
  })

  it('errorMessageId maps status and reason', () => {
    const e = (status: number, details?: Record<string, unknown>) => ({ status, details })
    expect(errorMessageId(e(403))).toBe('org.error.forbidden')
    expect(errorMessageId(e(404))).toBe('org.error.notFound')
    expect(errorMessageId(e(409, { reason: 'idempotency_key_reuse' }))).toBe('org.error.idempotency_key_reuse')
    expect(errorMessageId(e(409))).toBe('org.error.idempotency_key_reuse')
    for (const reason of ORG_REASONS) expect(errorMessageId(e(422, { reason }))).toBe(`org.error.${reason}`)
    expect(errorMessageId(e(422, { reason: 'something_new' }))).toBe('org.error.unknown')
    expect(errorMessageId(new Error('network'))).toBe('org.error.generic')
    expect(errorMessageId(e(404), { userLinked: true })).toBe('org.error.user_not_found')
    expect(errorMessageId(e(404), { userLinked: false })).toBe('org.error.notFound')
    expect(errorMessageId(e(403), { userLinked: true })).toBe('org.error.forbidden')
    expect(reasonOf(e(422, { reason: 'record_payload_invalid', fields: ['code', 3] })).fields).toEqual(['code'])
  })

  it('positionsOfUnit keeps the active positions of one unit', () => {
    const p = (id: string, unit: string, active = true) => ({ ...u(id, id), field_values: { org_unit_id: unit, active } })
    const ps = [p('p1', 'a'), p('p2', 'a', false), p('p3', 'b')]
    expect(positionsOfUnit(ps, 'a').map((r) => r.record_id)).toEqual(['p1'])
    expect(positionsOfUnit(ps, '')).toEqual([])
  })

  it('unitOptions keeps the tree order, with name and code apart and the parents as the second line', () => {
    const opts = unitOptions([u('a', 'A'), u('b', 'B', 'a'), u('c', 'C', 'b')])
    expect(opts.map((o) => o.value)).toEqual(['a', 'b', 'c'])
    expect(opts.map((o) => [o.name, o.code, o.parents])).toEqual([
      ['A', 'A', undefined],
      ['B', 'B', 'A'],
      ['C', 'C', 'A / B'],
    ])
  })

  it('the parents of a part of the rows are read from all of them', () => {
    const all = [u('a', 'A'), u('b', 'B', 'a')]
    expect(unitOptions([all[1]], all)[0].parents).toBe('A')
  })

  it('withCurrent adds the row the field holds when it is not offered', () => {
    const all = [u('a', 'A'), u('b', 'B')]
    expect(withCurrent([all[0]], all, 'b').map((r) => r.record_id)).toEqual(['a', 'b'])
    expect(withCurrent([all[0]], all, 'a').map((r) => r.record_id)).toEqual(['a'])
    expect(withCurrent([all[0]], all, '').map((r) => r.record_id)).toEqual(['a'])
  })
})

describe('P1 tree nodes', () => {
  it('unitTreeNodes nests children under parents; branchIds lists the nodes with children; unitPath names the ancestors', () => {
    const nodes = unitTreeNodes(rows)
    expect(nodes.map((n) => n.id)).toEqual(['a', 'z', 'orphan'])
    expect(nodes[0].children?.map((n) => n.id)).toEqual(['b'])
    expect(nodes[0].children?.[0].children?.map((n) => n.id)).toEqual(['c'])
    expect(branchIds(nodes)).toEqual(['a', 'b'])
    expect(unitPath(rows, 'c')).toBe('A / A1')
    expect(unitPath(rows, 'a')).toBe('')
    expect(unitPath(rows, 'orphan')).toBe('')
  })
})

describe('P1 filterNodes', () => {
  const flat: TreeNode[] = [
    { id: 'n1', name: 'Alpha LLP', code: 'LE1' },
    { id: 'n2', name: 'Beta LLP', code: 'LE2' },
  ]

  it('keeps the nodes whose name matches, whatever the case and the spaces around the query', () => {
    expect(filterNodes(flat, 'alpha').map((n) => n.id)).toEqual(['n1'])
    expect(filterNodes(flat, '  ALPHA  ').map((n) => n.id)).toEqual(['n1'])
  })

  it('keeps the nodes whose code matches', () => {
    expect(filterNodes(flat, 'LE2').map((n) => n.id)).toEqual(['n2'])
  })

  it('keeps nothing when no node matches', () => {
    expect(filterNodes(flat, 'gamma')).toEqual([])
  })

  it('reads ё as е', () => {
    const nodes: TreeNode[] = [{ id: 'n1', name: 'Ёлки', code: 'EL' }]
    expect(filterNodes(nodes, 'елки').map((n) => n.id)).toEqual(['n1'])
    expect(filterNodes(nodes, 'ёлки').map((n) => n.id)).toEqual(['n1'])
  })

  it('keeps the two ancestors of a match three levels down and drops their other children', () => {
    const nodes: TreeNode[] = [
      {
        id: 'a',
        name: 'A',
        children: [
          { id: 'b', name: 'B', children: [{ id: 'c', name: 'C' }] },
          { id: 'd', name: 'D' },
        ],
      },
      { id: 'e', name: 'E' },
    ]
    const kept = filterNodes(nodes, 'c')
    expect(kept.map((n) => n.id)).toEqual(['a'])
    expect(kept[0].children?.map((n) => n.id)).toEqual(['b'])
    expect(kept[0].children?.[0].children?.map((n) => n.id)).toEqual(['c'])
    expect(countNodes(kept)).toBe(3)
  })

  it('returns the list itself for an empty query', () => {
    expect(filterNodes(flat, '   ')).toBe(flat)
  })
})
