/** BP-PLATFORM-39 part C W-M1: the pure helpers of the Approval routes screen. */
import { describe, expect, it } from 'vitest'
import type { ApprovalRoute } from '@/api/approvalRoutes'
import {
  buildBody,
  draftFromRoute,
  isDirty,
  missingKey,
  parseHowMany,
  routeSummary,
  saveError,
} from '../approvalRoutesModel'

const route = (over: Partial<ApprovalRoute> = {}): ApprovalRoute => ({
  module_id: 'stock',
  installed: true,
  stages: [],
  changed_by: null,
  changed_by_name: null,
  changed_at: null,
  reason: null,
  ...over,
})
const stage = (who: { role: string } | { user_id: string }, n: number, oneAction = false, distinct = false) => ({
  who,
  how_many: n,
  one_action: oneAction,
  distinct_from_earlier: distinct,
})
const t = (id: string, v?: Record<string, string | number>) => `${id}${v ? JSON.stringify(v) : ''}`
const err = (status: number, detail?: string) => ({ status, details: detail ? { detail } : undefined })

describe('saveError', () => {
  it.each([
    ['not_enough_holders', 'howMany'],
    ['unknown_role', 'role'],
    ['unknown_user', 'user'],
    ['invalid_how_many', 'howMany'],
    ['invalid_reason', 'reason'],
    ['unknown_module', 'banner'],
    ['too_many_stages', 'banner'],
    ['stage_conflict', 'banner'],
    ['invalid_stage', 'banner'],
    ['invalid_body', 'banner'],
  ])('%s -> %s', (code, field) => {
    const e = saveError(err(422, code))
    expect(e.field).toBe(field)
    expect(e.key.startsWith('approvalRoutes.error.')).toBe(true)
  })
  it('403, 409 and other', () => {
    expect(saveError(err(403)).key).toBe('approvalRoutes.error.forbidden')
    expect(saveError(err(409, 'concurrent_change')).key).toBe('approvalRoutes.error.concurrent_change')
    expect(saveError(err(409)).key).toBe('approvalRoutes.error.concurrent_change')
    expect(saveError(err(500)).key).toBe('approvalRoutes.error.generic')
  })
})

describe('buildBody', () => {
  it('role stage sends all four keys and trims the reason', () => {
    const d = { ...draftFromRoute(route()), enabled: true, role: 'storekeeper', howMany: '3', oneAction: true, reason: '  why  ' }
    expect(buildBody(d, route())).toEqual({ stages: [stage({ role: 'storekeeper' }, 3, true)], reason: 'why' })
  })
  it('a person stage always sends how_many 1', () => {
    const d = { ...draftFromRoute(route()), enabled: true, kind: 'user' as const, userId: 'u1', howMany: '7', reason: 'r' }
    expect(buildBody(d, route()).stages[0]).toMatchObject({ who: { user_id: 'u1' }, how_many: 1 })
  })
  it('switch off clears the route', () => {
    const d = { ...draftFromRoute(route({ stages: [stage({ role: 'a' }, 1)] })), enabled: false, reason: 'r' }
    expect(buildBody(d, route())).toEqual({ stages: [], reason: 'r' })
  })
  it('keeps the stored distinct_from_earlier', () => {
    const stored = route({ stages: [stage({ role: 'a' }, 1, false, true)] })
    const d = { ...draftFromRoute(stored), howMany: '2' }
    expect(buildBody(d, stored).stages[0].distinct_from_earlier).toBe(true)
  })
})

describe('isDirty / missingKey / parseHowMany', () => {
  it('an unchanged route is not dirty; a change is', () => {
    const stored = route({ stages: [stage({ role: 'a' }, 2, true)] })
    expect(isDirty(draftFromRoute(stored), stored)).toBe(false)
    expect(isDirty({ ...draftFromRoute(stored), howMany: '3' }, stored)).toBe(true)
    expect(isDirty({ ...draftFromRoute(route()), enabled: true, role: 'a' }, route())).toBe(true)
  })
  it('an unchanged multi-stage route is not dirty; only switching it off is', () => {
    const stored = route({ stages: [stage({ role: 'a' }, 1), stage({ role: 'b' }, 1)] })
    expect(isDirty(draftFromRoute(stored), stored)).toBe(false)
    expect(isDirty({ ...draftFromRoute(stored), enabled: false }, stored)).toBe(true)
  })
  it('names what is missing', () => {
    const base = { ...draftFromRoute(route()), enabled: true }
    expect(missingKey({ ...base, reason: 'r' })).toBe('approvalRoutes.missing.role')
    expect(missingKey({ ...base, kind: 'user', reason: 'r' })).toBe('approvalRoutes.missing.user')
    expect(missingKey({ ...base, role: 'a', howMany: '21', reason: 'r' })).toBe('approvalRoutes.missing.howMany')
    expect(missingKey({ ...base, role: 'a', howMany: '0', reason: 'r' })).toBe('approvalRoutes.missing.howMany')
    expect(missingKey({ ...base, role: 'a', reason: ' ' })).toBe('approvalRoutes.missing.reason')
    expect(missingKey({ ...base, role: 'a', reason: 'r' })).toBeNull()
  })
  it('parses whole numbers 1..20 only', () => {
    expect(parseHowMany('20')).toBe(20)
    expect(parseHowMany('2.5')).toBeNull()
    expect(parseHowMany('abc')).toBeNull()
    expect(parseHowMany('')).toBeNull()
  })
})

describe('routeSummary', () => {
  it('covers none, role, person, stages, not installed', () => {
    expect(routeSummary(route(), t)).toBe('approvalRoutes.summary.none')
    expect(routeSummary(route({ stages: [stage({ role: 'a' }, 3)] }), t)).toBe('approvalRoutes.summary.role{"role":"a","n":3}')
    expect(routeSummary(route({ stages: [stage({ user_id: 'u' }, 1)] }), t)).toBe('approvalRoutes.summary.user')
    expect(routeSummary(route({ stages: [stage({ role: 'a' }, 1), stage({ role: 'b' }, 1), stage({ role: 'c' }, 1)] }), t)).toBe('approvalRoutes.summary.stages{"n":3}')
    expect(routeSummary(route({ installed: false }), t)).toContain('approvalRoutes.summary.notInstalled')
  })
})
