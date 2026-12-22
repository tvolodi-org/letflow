// @vitest-environment jsdom
/** BP-MAINTENANCE-24 (M-6) screen part: the class of one equipment card — the link, the exceptions of the
 *  work types and the unlink. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { API, READ_ONLY, renderMaintenance } from './maintenanceTestKit'
import type { AccessState } from '@/auth/access/types'
import { deriveExceptions } from '../maintenanceModel'
import type { PlanWork, WorkType } from '../maintenance.api'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-m' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), getBlob: vi.fn(), put: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const client = clientMock as unknown as { post: ReturnType<typeof vi.fn>; get: ReturnType<typeof vi.fn>; put: ReturnType<typeof vi.fn> }

const PLANNER: AccessState = {
  status: 'ready',
  info: {
    roles: [],
    platform_tenant: false,
    permissions: ['MaintenanceRead', 'MaintenancePlanManage', 'MaintenanceOrderManage'],
  },
}

const WORK_TYPES: WorkType[] = [
  { key: 'oil', name: 'Oil change', period_value: 30, period_unit: 'day', checklist: '' },
  { key: 'check', name: 'Technical check', period_value: 12, period_unit: 'month', checklist: '' },
]

const CLASS_ROW = {
  id: 'k-1',
  code: 'PRESS',
  name: 'Presses',
  active: true,
  plan_status: 'active',
  plan_resumed_on: null,
  work_types: WORK_TYPES,
  created_at: '2026-11-21T09:00:00Z',
}

const PLAN: { card_id: string; class: { id: string; code: string; name: string } | null; combine_mode: string; works: PlanWork[]; due: { date: string; work_key: string; includes: string[] }[] } = {
  card_id: 'c-1',
  class: { id: 'k-1', code: 'PRESS', name: 'Presses' },
  combine_mode: 'absorb',
  works: [
    { key: 'oil', name: 'Oil change', period_value: 30, period_unit: 'day' },
    { key: 'check', name: 'Technical check', period_value: 12, period_unit: 'month' },
  ],
  due: [{ date: '2027-01-15', work_key: 'oil', includes: [] }],
}

const UNLINKED = { card_id: 'c-1', class: null, combine_mode: 'absorb', works: [], due: [] }

/** A second class of the list: another class has work types of its own. */
const OTHER_CLASS = {
  ...CLASS_ROW,
  id: 'k-2',
  code: 'TRUCK',
  name: 'Trucks',
  work_types: [{ key: 'tyre', name: 'Tyre change', period_value: 6, period_unit: 'month', checklist: '' }],
}

/** The plan of a card whose class has exceptions: the oil change is excluded, the check has its own period. */
const PLAN_WITH_EXCEPTIONS: typeof PLAN = {
  ...PLAN,
  works: [{ key: 'check', name: 'Technical check', period_value: 45, period_unit: 'day' }],
}

/** The bodies of the PUT calls of the link. */
function linkBodies(): Record<string, unknown>[] {
  return client.put.mock.calls.map(([, body]) => body as Record<string, unknown>)
}

function serve(plan: unknown = PLAN, put?: () => unknown) {
  client.get.mockImplementation(async (path: string) => {
    if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
    if (path === `${API}/cards/c-1/plan`) return plan
    if (path === `${API}/classes/k-1`) return CLASS_ROW
    if (/^\/api\/v1\/modules\/maintenance\/classes(\?|$)/.test(path)) {
      return { rows: [CLASS_ROW, OTHER_CLASS], next_cursor: null }
    }
    return { rows: [], next_cursor: null }
  })
  client.post.mockImplementation(async () => ({}))
  client.put.mockImplementation(async () => {
    const answer = put?.()
    if (answer != null && typeof answer === 'object' && 'status' in answer) throw answer
    return answer ?? { card_id: 'c-1', class_id: 'k-1', exceptions: {}, linked_on: '2026-12-01', work_anchors: {} }
  })
}

/** The select of one row of the editor. */
const selectOf = (testId: string) => within(screen.getByTestId(testId)).getByRole('combobox')

describe('maintenance card class section', () => {
  beforeEach(() => {
    vi.clearAllMocks()
  })
  afterEach(() => cleanup())

  it('links the card: the body carries exactly the keys of the route', async () => {
    serve(UNLINKED)
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    await screen.findByTestId('card-class-select')
    await screen.findByRole('option', { name: 'PRESS · Presses' })
    fireEvent.change(selectOf('card-class-select'), { target: { value: 'k-1' } })
    fireEvent.click(screen.getByTestId('card-class-save'))
    await waitFor(() => expect(linkBodies()).toHaveLength(1))
    expect(linkBodies()[0]).toEqual({ class_id: 'k-1', exceptions: {} })
  })

  it('sends an excluded work and an own period in the shape the route accepts', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    await screen.findByTestId('card-class-work-oil')
    fireEvent.change(selectOf('card-class-work-oil'), { target: { value: 'excluded' } })
    fireEvent.change(selectOf('card-class-work-check'), { target: { value: 'own' } })
    fireEvent.change(screen.getByTestId('card-class-value-check'), { target: { value: '45' } })
    fireEvent.change(selectOf('card-class-unit-check'), { target: { value: 'day' } })
    fireEvent.click(screen.getByTestId('card-class-save'))
    await waitFor(() => expect(linkBodies()).toHaveLength(1))
    expect(linkBodies()[0]).toEqual({
      class_id: 'k-1',
      exceptions: { oil: { excluded: true }, check: { period_value: 45, period_unit: 'day' } },
    })
  })

  it('unlinks the card: the body carries a null class', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    fireEvent.click(await screen.findByTestId('card-class-unlink'))
    const dialog = await screen.findByTestId('card-class-unlink-dialog')
    fireEvent.click(within(dialog).getByRole('button', { name: 'Unlink' }))
    await waitFor(() => expect(linkBodies()).toHaveLength(1))
    expect(linkBodies()[0]).toEqual({ class_id: null, exceptions: {} })
  })

  it('shows the message of the conflict when the card already has another class', async () => {
    serve(UNLINKED, () => ({ status: 409, details: { reason: 'card_has_class' } }))
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    await screen.findByTestId('card-class-select')
    await screen.findByRole('option', { name: 'PRESS · Presses' })
    fireEvent.change(selectOf('card-class-select'), { target: { value: 'k-1' } })
    fireEvent.click(screen.getByTestId('card-class-save'))
    const error = await screen.findByTestId('card-class-error')
    expect(error).toHaveTextContent('This equipment already has another class.')
  })

  it('shows a reader the class and the exceptions, and no controls', async () => {
    serve(PLAN_WITH_EXCEPTIONS)
    renderMaintenance('/admin/maintenance/plan/c-1', READ_ONLY)
    const code = await screen.findByTestId('card-class-code')
    expect(code).toHaveTextContent('PRESS')
    expect(screen.getByTestId('card-class-work-oil')).toHaveTextContent('Not for this item')
    expect(screen.getByTestId('card-class-work-check')).toHaveTextContent('Own period')
    expect(screen.queryByTestId('card-class-save')).toBeNull()
    expect(screen.queryByTestId('card-class-select')).toBeNull()
    expect(screen.queryByTestId('card-class-unlink')).toBeNull()
  })

  it('starts the editor from the exceptions the plan shows', async () => {
    serve(PLAN_WITH_EXCEPTIONS)
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    await screen.findByTestId('card-class-work-oil')
    expect(selectOf('card-class-work-oil')).toHaveValue('excluded')
    expect(selectOf('card-class-work-check')).toHaveValue('own')
    expect(screen.getByTestId('card-class-value-check')).toHaveValue(45)
  })

  it('sends no exception of another class when the linked class is picked again', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    await screen.findByTestId('card-class-work-oil')
    fireEvent.change(selectOf('card-class-select'), { target: { value: 'k-2' } })
    await screen.findByTestId('card-class-work-tyre')
    fireEvent.change(selectOf('card-class-work-tyre'), { target: { value: 'excluded' } })
    fireEvent.change(selectOf('card-class-select'), { target: { value: 'k-1' } })
    fireEvent.click(screen.getByTestId('card-class-save'))
    await waitFor(() => expect(linkBodies()).toHaveLength(1))
    expect(linkBodies()[0]).toEqual({ class_id: 'k-1', exceptions: {} })
  })

  it('derives the exceptions from the work types of the class and the works of the plan', () => {
    expect(deriveExceptions(WORK_TYPES, PLAN.works)).toEqual({})
    expect(deriveExceptions(WORK_TYPES, [PLAN.works[0]!])).toEqual({ check: { excluded: true } })
    expect(
      deriveExceptions(WORK_TYPES, [{ ...PLAN.works[0]!, period_value: 45 }, PLAN.works[1]!]),
    ).toEqual({ oil: { period_value: 45, period_unit: 'day' } })
  })
})
