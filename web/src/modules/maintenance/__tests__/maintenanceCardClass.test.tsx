// @vitest-environment jsdom
/** BP-MAINTENANCE-24 (M-6) screen part: the class of one equipment card — the link, the exceptions of the
 *  work types and the unlink. The section reads the STORED link of the card
 *  (`GET /cards/:id/class`), never the plan of the card. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { API, READ_ONLY, renderMaintenance } from './maintenanceTestKit'
import type { AccessState } from '@/auth/access/types'
import type { ClassException, PlanWork, WorkType } from '../maintenance.api'
import { choose, openPicker, pickerInput, shownRows } from './maintenancePickerDriver'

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

/** The stored link of a card: what the route `GET /cards/:id/class` answers. */
interface StoredLink {
  card_id: string
  class_id: string | null
  exceptions: Record<string, ClassException>
  linked_on: string | null
  work_anchors: Record<string, string>
}

/** The card is linked to the class and has no exception of its own. */
const LINKED: StoredLink = {
  card_id: 'c-1',
  class_id: 'k-1',
  exceptions: {},
  linked_on: '2026-12-01',
  work_anchors: {},
}

/** The card is not linked: the route answers the empty link. */
const NOT_LINKED: StoredLink = {
  card_id: 'c-1',
  class_id: null,
  exceptions: {},
  linked_on: null,
  work_anchors: {},
}

/** The stored exceptions of the card: the oil change is excluded, the check has its own period of 45 days. */
const STORED_EXCEPTIONS: StoredLink = {
  ...LINKED,
  exceptions: { oil: { excluded: true }, check: { period_value: 45, period_unit: 'day' } },
}

/** The bodies of the PUT calls of the link. */
function linkBodies(): Record<string, unknown>[] {
  return client.put.mock.calls.map(([, body]) => body as Record<string, unknown>)
}

function serve(
  plan: unknown = PLAN,
  options: {
    link?: StoredLink
    put?: () => unknown
    /** The read of the class fails with this error. */
    error?: unknown
    /** The read of the class never answers. */
    pending?: boolean
  } = {},
) {
  const link = options.link ?? LINKED
  client.get.mockImplementation(async (path: string) => {
    if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
    if (path === `${API}/cards/c-1/plan`) return plan
    if (path === `${API}/cards/c-1/class`) {
      if (options.error != null) throw options.error
      if (options.pending === true) return new Promise(() => {})
      return link
    }
    if (path === `${API}/classes/k-1`) return CLASS_ROW
    if (/^\/api\/v1\/modules\/maintenance\/classes(\?|$)/.test(path)) {
      return { rows: [CLASS_ROW, OTHER_CLASS], next_cursor: null }
    }
    return { rows: [], next_cursor: null }
  })
  client.post.mockImplementation(async () => ({}))
  client.put.mockImplementation(async () => {
    const answer = options.put?.()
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

  it('the class picker shows the empty choice of the screen and the name of the class with its code small', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    await screen.findByTestId('card-class-select')
    await openPicker('card-class-select')
    // the empty choice of the screen stands first: the card is not linked to a class
    await waitFor(() =>
      expect(shownRows('card-class-select')).toEqual(['Not linked', 'Presses–PRESS', 'Trucks–TRUCK']),
    )
  })

  it('the empty choice of the class empties the value of the field', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    await screen.findByTestId('card-class-select')
    await choose('card-class-select', 'k-1')
    expect(pickerInput('card-class-select').value).toBe('Presses – PRESS')
    // the empty choice stands in the list and empties the value of the field
    await choose('card-class-select', '')
    expect(pickerInput('card-class-select').value).toBe('Not linked')
    // and the Save waits: a card without a class is not saved
    expect(screen.getByTestId('card-class-save')).toBeDisabled()
  })

  it('links the card: the body carries exactly the keys of the route', async () => {
    serve(UNLINKED, { link: NOT_LINKED })
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    await screen.findByTestId('card-class-select')
    await choose('card-class-select', 'k-1')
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
    serve(UNLINKED, { link: NOT_LINKED, put: () => ({ status: 409, details: { reason: 'card_has_class' } }) })
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    await screen.findByTestId('card-class-select')
    await choose('card-class-select', 'k-1')
    fireEvent.click(screen.getByTestId('card-class-save'))
    const error = await screen.findByTestId('card-class-error')
    expect(error).toHaveTextContent('This equipment already has another class.')
  })

  it('shows a reader the class and the stored exceptions, and no controls', async () => {
    serve(PLAN_WITH_EXCEPTIONS, { link: STORED_EXCEPTIONS })
    renderMaintenance('/admin/maintenance/plan/c-1', READ_ONLY)
    const code = await screen.findByTestId('card-class-code')
    expect(code).toHaveTextContent('PRESS')
    expect(screen.getByTestId('card-class-work-oil')).toHaveTextContent('Not for this item')
    expect(screen.getByTestId('card-class-work-check')).toHaveTextContent('Own period: 45 days')
    expect(screen.queryByTestId('card-class-save')).toBeNull()
    expect(screen.queryByTestId('card-class-select')).toBeNull()
    expect(screen.queryByTestId('card-class-unlink')).toBeNull()
  })

  it('shows a reader the own period of one month in the singular', async () => {
    serve(PLAN, { link: { ...LINKED, exceptions: { check: { period_value: 1, period_unit: 'month' } } } })
    renderMaintenance('/admin/maintenance/plan/c-1', READ_ONLY)
    expect(await screen.findByTestId('card-class-work-check')).toHaveTextContent('Own period: 1 month')
  })

  it('starts the editor from the stored exceptions of the card, not from the plan', async () => {
    // The plan carries the works AFTER the exceptions are applied (45 days); the stored answer says 18 months.
    serve(PLAN_WITH_EXCEPTIONS, {
      link: { ...LINKED, exceptions: { oil: { excluded: true }, check: { period_value: 18, period_unit: 'month' } } },
    })
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    await screen.findByTestId('card-class-work-oil')
    expect(selectOf('card-class-work-oil')).toHaveValue('excluded')
    expect(selectOf('card-class-work-check')).toHaveValue('own')
    expect(screen.getByTestId('card-class-value-check')).toHaveValue(18)
    expect(selectOf('card-class-unit-check')).toHaveValue('month')
  })

  it('shows no work and no Save while the stored answer has not arrived', async () => {
    serve(PLAN, { pending: true })
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    await waitFor(() => expect(client.get).toHaveBeenCalledWith(`${API}/cards/c-1/class`))
    expect(screen.queryByTestId('card-class-work-oil')).toBeNull()
    expect(screen.queryByTestId('card-class-save')).toBeNull()
    expect(screen.queryByTestId('card-class-unlink')).toBeNull()
  })

  it('shows the error with a retry when the read of the class fails', async () => {
    serve(PLAN, { error: { status: 500 } })
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    expect(await screen.findByRole('button', { name: 'Retry' })).toBeInTheDocument()
    expect(screen.queryByTestId('card-class-work-oil')).toBeNull()
    expect(screen.queryByTestId('card-class-save')).toBeNull()
    expect(screen.queryByTestId('card-class-unlink')).toBeNull()
  })

  it('sends no exception of another class when the linked class is picked again', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    await screen.findByTestId('card-class-work-oil')
    await choose('card-class-select', 'k-2')
    await screen.findByTestId('card-class-work-tyre')
    fireEvent.change(selectOf('card-class-work-tyre'), { target: { value: 'excluded' } })
    await choose('card-class-select', 'k-1')
    fireEvent.click(screen.getByTestId('card-class-save'))
    await waitFor(() => expect(linkBodies()).toHaveLength(1))
    expect(linkBodies()[0]).toEqual({ class_id: 'k-1', exceptions: {} })
  })

  // BP-MAINTENANCE-24: the chief designer, 31 Dec 2026 (the layout of the section at 390 px and at 1440 px).
  it('holds the period and its unit in one group, so the row never separates them', async () => {
    serve(PLAN_WITH_EXCEPTIONS, {
      link: { ...LINKED, exceptions: { oil: { excluded: true }, check: { period_value: 18, period_unit: 'month' } } },
    })
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    await screen.findByTestId('card-class-work-oil')
    const group = await screen.findByTestId('card-class-period-check')
    // The period and the unit that names it are children of the same group: the row may put the group under
    // the choice, but it never sends the unit to the next line away from the period.
    expect(within(group).getByTestId('card-class-value-check')).toBeInTheDocument()
    expect(within(group).getByTestId('card-class-unit-check')).toBeInTheDocument()
    // The group stands in the section of the class, the one that keeps its fields inside the screen.
    expect(group.closest('.lf-cardclass')).not.toBeNull()
    expect(group.closest('.lf-form__row')).not.toBeNull()
  })

  it('puts the section of the class inside the body of the plan, so the page never grows', async () => {
    serve(UNLINKED, { link: NOT_LINKED })
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    await screen.findByTestId('card-class-select')
    const empty = screen.getByTestId('plan-empty')
    expect(empty.className).toContain('lf-plan__body')
    expect(within(empty).getByText('This equipment has no plan. Link it to a class first.')).toBeInTheDocument()
  })
})
