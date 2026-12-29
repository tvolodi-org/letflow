import { afterEach, describe, expect, it, vi } from 'vitest'
import { loadPickerOptions } from './pickerOptions'
import { fetchAllRecords } from './fetchAllRecords'

vi.mock('./fetchAllRecords', () => ({ fetchAllRecords: vi.fn() }))

const row = (id: string, name: string, parent: Record<string, string> = {}) => ({ record_id: id, field_values: { code: id, name, ...parent } })
const answer = (rows: ReturnType<typeof row>[]) => vi.mocked(fetchAllRecords).mockResolvedValue(rows as never)

afterEach(() => vi.clearAllMocks())

describe('pickerOptions: the parents of a place or a unit (shared picker, point 12)', () => {
  it.each([
    ['location_node', 'parent_id'],
    ['org_unit', 'parent'],
  ] as const)('builds the path of %s from the rows of the list, root first', async (type, key) => {
    answer([row('w', 'Main warehouse'), row('z', 'Zone B', { [key]: 'w' }), row('b', 'Bin 4', { [key]: 'z' })])
    const out = await loadPickerOptions(type, [])
    expect(out.map((o) => o.parents)).toEqual([undefined, 'Main warehouse', 'Main warehouse / Zone B'])
  })

  it('gives what the loaded list gives: a parent that is not in the rows ends the path, a cycle stops', async () => {
    answer([row('z', 'Zone B', { parent_id: 'gone' }), row('b', 'Bin 4', { parent_id: 'z' }), row('a', 'A', { parent_id: 'c' }), row('c', 'C', { parent_id: 'a' })])
    const out = await loadPickerOptions('location_node', [])
    expect(out.map((o) => o.parents)).toEqual([undefined, 'Zone B', 'C', 'A'])
  })
})
