/** BP-PLATFORM-40 part 2D: the pure helpers of the Approval routes screen (a route of several stages). */
import { describe, expect, it } from 'vitest'
import type { ApprovalRoute } from '@/api/approvalRoutes'
import {
  MAX_STAGES,
  addStage,
  applyDraft,
  buildBody,
  draftFromRoute,
  emptyStage,
  isDirty,
  missingKey,
  moveStage,
  parseHowMany,
  removeStage,
  routeSummary,
  saveError,
  updateStage,
  type StageDraft,
} from '../approvalRoutesModel'
import { approvalRoutesMessages } from '../approvalRoutesMessages'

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
/** A stage of a draft, with the empty values of a new stage filled in. */
const sd = (s: Partial<StageDraft>): StageDraft => ({ ...emptyStage(), ...s })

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
    const stored = route()
    const d = applyDraft(draftFromRoute(stored), { enabled: true, stages: [{ role: 'storekeeper', howMany: '3', oneAction: true }], reason: '  why  ' })
    expect(buildBody(d)).toEqual({ stages: [stage({ role: 'storekeeper' }, 3, true)], reason: 'why' })
  })
  it('a person stage always sends how_many 1', () => {
    const d = applyDraft(draftFromRoute(route()), { enabled: true, stages: [{ kind: 'user', userId: 'u1', howMany: '7' }], reason: 'r' })
    expect(buildBody(d).stages[0]).toMatchObject({ who: { user_id: 'u1' }, how_many: 1 })
  })
  it('switch off clears the route', () => {
    const stored = route({ stages: [stage({ role: 'a' }, 1)] })
    const d = { ...draftFromRoute(stored), enabled: false, reason: 'r' }
    expect(buildBody(d)).toEqual({ stages: [], reason: 'r' })
  })
  it('keeps the stored distinct_from_earlier of every stage', () => {
    const stored = route({ stages: [stage({ role: 'a' }, 1, false, true), stage({ role: 'b' }, 1, false, true)] })
    const d = draftFromRoute(stored)
    expect(buildBody(d).stages.map((s) => s.distinct_from_earlier)).toEqual([true, true])
  })
})

describe('the stages of a route', () => {
  it('builds a body with three stages in the order shown', () => {
    const stored = route({ stages: [stage({ role: 'a' }, 1), stage({ role: 'b' }, 2), stage({ user_id: 'u1' }, 1)] })
    const d = draftFromRoute(stored)
    expect(d.stages).toHaveLength(3)
    expect(buildBody(d).stages).toEqual([
      { who: { role: 'a' }, how_many: 1, one_action: false, distinct_from_earlier: false },
      { who: { role: 'b' }, how_many: 2, one_action: false, distinct_from_earlier: false },
      { who: { user_id: 'u1' }, how_many: 1, one_action: false, distinct_from_earlier: false },
    ])
  })
  it('move down swaps two stages and marks the draft dirty', () => {
    const stored = route({ stages: [stage({ role: 'a' }, 1), stage({ role: 'b' }, 1)] })
    const d = draftFromRoute(stored)
    expect(isDirty(d, stored)).toBe(false)
    const moved = moveStage(d, 0, 1)
    expect(moved.stages.map((s) => s.role)).toEqual(['b', 'a'])
    expect(isDirty(moved, stored)).toBe(true)
    expect(buildBody(moved).stages.map((s) => s.who)).toEqual([{ role: 'b' }, { role: 'a' }])
  })
  it('move up swaps two stages and an end stage does not move', () => {
    const stored = route({ stages: [stage({ role: 'a' }, 1), stage({ role: 'b' }, 1)] })
    const d = draftFromRoute(stored)
    expect(moveStage(d, 1, -1).stages.map((s) => s.role)).toEqual(['b', 'a'])
    expect(moveStage(d, 1, 1)).toBe(d)
    expect(moveStage(d, 0, -1)).toBe(d)
  })
  it('add stage stops at the cap of the server', () => {
    let d = draftFromRoute(route())
    for (let i = 0; i < MAX_STAGES; i += 1) d = addStage(d)
    expect(d.stages).toHaveLength(MAX_STAGES)
    expect(addStage(d).stages).toHaveLength(MAX_STAGES)
  })
  it('remove stage keeps the last stage: the switch off clears the route', () => {
    const stored = route({ stages: [stage({ role: 'a' }, 1)] })
    const d = draftFromRoute(stored)
    expect(removeStage(d, 0)).toBe(d)
    const two = route({ stages: [stage({ role: 'a' }, 1), stage({ role: 'b' }, 1)] })
    const removed = removeStage(draftFromRoute(two), 0)
    expect(removed.stages.map((s) => s.role)).toEqual(['b'])
    expect(isDirty(removed, two)).toBe(true)
  })
  it('a stage is changed in place', () => {
    const stored = route({ stages: [stage({ role: 'a' }, 1), stage({ role: 'b' }, 1)] })
    const d = updateStage(draftFromRoute(stored), 1, { howMany: '4', oneAction: true })
    expect(d.stages[0].howMany).toBe('1')
    expect(d.stages[1].howMany).toBe('4')
    expect(d.stages[1].oneAction).toBe(true)
    expect(isDirty(d, stored)).toBe(true)
  })
})

describe('isDirty / missingKey / parseHowMany', () => {
  it('an unchanged route is not dirty; a change is', () => {
    const stored = route({ stages: [stage({ role: 'a' }, 2, true)] })
    expect(isDirty(draftFromRoute(stored), stored)).toBe(false)
    expect(isDirty(updateStage(draftFromRoute(stored), 0, { howMany: '3' }), stored)).toBe(true)
    expect(isDirty(applyDraft(draftFromRoute(route()), { enabled: true, stages: [{ role: 'a' }] }), route())).toBe(true)
  })
  it('a stored route of two stages is editable: only its order or its stages make it dirty', () => {
    const stored = route({ stages: [stage({ role: 'a' }, 1), stage({ role: 'b' }, 1)] })
    expect(isDirty(draftFromRoute(stored), stored)).toBe(false)
    expect(isDirty(moveStage(draftFromRoute(stored), 0, 1), stored)).toBe(true)
    expect(isDirty({ ...draftFromRoute(stored), enabled: false }, stored)).toBe(true)
  })
  it('names what is missing', () => {
    const base = applyDraft(draftFromRoute(route()), { enabled: true, stages: [{ role: '' }] })
    expect(missingKey({ ...base, reason: 'r' })).toBe('approvalRoutes.missing.role')
    expect(missingKey({ ...base, stages: [sd({ kind: 'user', userId: '' })], reason: 'r' })).toBe('approvalRoutes.missing.user')
    expect(missingKey({ ...base, stages: [sd({ role: 'a', howMany: '21' })], reason: 'r' })).toBe('approvalRoutes.missing.howMany')
    expect(missingKey({ ...base, stages: [sd({ role: 'a', howMany: '0' })], reason: 'r' })).toBe('approvalRoutes.missing.howMany')
    expect(missingKey({ ...base, stages: [sd({ role: 'a' })], reason: ' ' })).toBe('approvalRoutes.missing.reason')
    expect(missingKey({ ...base, stages: [sd({ role: 'a' })], reason: 'r' })).toBeNull()
  })
  it('names the FIRST incomplete stage', () => {
    const d = applyDraft(draftFromRoute(route()), {
      enabled: true,
      stages: [sd({ role: 'a', howMany: '2' }), sd({ role: '' }), sd({ role: '' })],
      reason: 'r',
    })
    expect(missingKey(d)).toBe('approvalRoutes.missing.role')
  })
  it('a route without a stage cannot be saved', () => {
    expect(missingKey({ enabled: true, stages: [], reason: 'r' })).toBe('approvalRoutes.missing.stage')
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

describe('the message catalog of the screen', () => {
  it('ru and kk have every new key', () => {
    const en = approvalRoutesMessages.en
    const newKeys = [
      'approvalRoutes.stage',
      'approvalRoutes.addStage',
      'approvalRoutes.moveUp',
      'approvalRoutes.moveDown',
      'approvalRoutes.removeStage',
      'approvalRoutes.distinct.label',
      'approvalRoutes.distinct.hint',
      'approvalRoutes.missing.stage',
    ]
    for (const key of newKeys) {
      expect(en[key], `en.${key}`).toBeTruthy()
      expect(approvalRoutesMessages.ru[key], `ru.${key}`).toBeTruthy()
      expect(approvalRoutesMessages.kk[key], `kk.${key}`).toBeTruthy()
    }
    for (const key of Object.keys(en)) {
      expect(approvalRoutesMessages.ru[key], `ru.${key}`).toBeTruthy()
      expect(approvalRoutesMessages.kk[key], `kk.${key}`).toBeTruthy()
    }
  })
})
