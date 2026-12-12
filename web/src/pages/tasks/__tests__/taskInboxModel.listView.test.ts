/**
 * SR-13 (T-4481) — the state of the task list: the narrowing and the order live in the URL and go to the
 * server, which owns the list (T-4480). These are the pure parts of that: what the URL says and what the
 * API is asked for. The direction a click on a column header applies is the rule of the shared table
 * (`DataTable`, proved by its own test TC-T1166-21) and the screen's test proves it end to end.
 */
import { describe, it, expect } from 'vitest'
import {
  parseSort,
  parseStatusFilter,
  shortInstanceId,
  sortParams,
  SORT_KEYS,
} from '@/pages/tasks/taskInboxModel'

describe('the sort state of the task list (T-4481)', () => {
  it('reads the column and the direction out of the URL', () => {
    expect(parseSort('created_at', 'desc')).toEqual({ key: 'created_at', dir: 'desc' })
    expect(parseSort('issuer', 'asc')).toEqual({ key: 'issuer', dir: 'asc' })
    expect(parseSort('process_code', null)).toEqual({ key: 'process_code', dir: 'asc' })
  })

  it('no sort in the URL is the server default (newest first)', () => {
    expect(parseSort(null, null)).toEqual({ key: null, dir: 'asc' })
  })

  it('an unknown column falls back to the server default', () => {
    expect(parseSort('node_name', 'desc')).toEqual({ key: null, dir: 'asc' })
    expect(parseSort('nonsense', 'nonsense')).toEqual({ key: null, dir: 'asc' })
  })

  it('the order the old client-side sort wrote into the URL maps onto the created_at column', () => {
    expect(parseSort('created', null)).toEqual({ key: 'created_at', dir: 'asc' })
    expect(parseSort('-created', null)).toEqual({ key: 'created_at', dir: 'desc' })
  })

  it('the query parameters carry the column and the direction; without a column they carry nothing', () => {
    expect(sortParams({ key: 'status', dir: 'desc' })).toEqual({ sort: 'status', dir: 'desc' })
    expect(sortParams({ key: null, dir: 'asc' })).toEqual({})
  })

  it('the columns the server can order by are the ones the task list shows', () => {
    expect([...SORT_KEYS]).toEqual(['created_at', 'status', 'issuer', 'assignee', 'process_code', 'instance_id'])
  })
})

describe('the status filter of the task list (T-4481)', () => {
  it('reads only the statuses the API accepts', () => {
    expect(parseStatusFilter('PENDING')).toBe('PENDING')
    expect(parseStatusFilter('COMPLETED')).toBe('COMPLETED')
    expect(parseStatusFilter('CANCELLED')).toBe('CANCELLED')
  })

  it('an absent or unknown status means every status', () => {
    expect(parseStatusFilter(null)).toBe('')
    expect(parseStatusFilter('')).toBe('')
    expect(parseStatusFilter('ESCALATED')).toBe('')
  })
})

describe('the instance column of the task list (T-4481)', () => {
  it('shows the short id of the instance, never a raw uuid (T-1378)', () => {
    expect(shortInstanceId('aaaaaaaa-bbbb-4ccc-8ddd-000000000001')).toBe('aaaaaaaa')
    // An id that is not a uuid keeps its first eight characters (the cut the product uses in a list).
    expect(shortInstanceId('i-replay-2026')).toBe('i-replay')
    expect(shortInstanceId(undefined)).toBe('')
  })
})
