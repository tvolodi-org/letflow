// @vitest-environment jsdom
/** BP-MAINTENANCE-26 (M-7 B, REQ-916): the plans screen.
 *
 *  The list of the classes with the status of their plan, the three actions (pause, resume, end) for a holder of
 *  MaintenancePlanManage, the body of the write (exactly the key `status`), the confirmation of the end, the
 *  refusal of the server (409 plan_ended) and the reader, who sees the table and no action. The list is paged:
 *  the classes beyond the first page are shown by the Load more action, not hidden. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import type { AccessState } from '@/auth/access/types'
import type { MaintenanceClass } from '../maintenance.api'
import { API, READ_ONLY, renderMaintenance } from './maintenanceTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-m' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), put: vi.fn(), get: vi.fn(), getBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const WITH_PLAN_MANAGE: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['MaintenanceRead', 'MaintenancePlanManage'] },
}

function klass(over: Partial<MaintenanceClass> = {}): MaintenanceClass {
  return {
    id: 'k-1',
    code: 'VAN',
    name: 'Delivery vans',
    active: true,
    plan_status: 'active',
    plan_resumed_on: null,
    work_types: [{ key: 'oil', name: 'Oil change', period_value: 90, period_unit: 'day', checklist: '' }],
    created_at: '2026-06-01T09:00:00Z',
    ...over,
  }
}

let classes: MaintenanceClass[] = []
/** The classes of the second page; empty: every class fits on the first one. */
let nextPage: MaintenanceClass[] = []
/** The refusal the server answers the write with; null: the write succeeds. */
let refusal: unknown = null

function server() {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
    if (path.startsWith(`${API}/classes`)) {
      // The server pages the list: the next page is read with the cursor of the last code of the first one.
      if (path.includes('cursor=')) return { rows: nextPage, next_cursor: null }
      return { rows: classes, next_cursor: nextPage.length > 0 ? 'VAN' : null }
    }
    return { rows: [], next_cursor: null }
  })
  clientMock.put.mockImplementation(async (path: string, body: unknown) => {
    if (refusal != null) throw refusal
    const id = /\/classes\/([^/]+)\/plan$/.exec(path)?.[1]
    const found = [...classes, ...nextPage].find((c) => c.id === id)
    // the server answers the class with the new status of its plan
    const status = (body as { status?: string }).status
    return { ...found, plan_status: status ?? found?.plan_status }
  })
}

/** The bodies of the writes of one path (the plan status goes through PUT). */
function putBodies(path: string): Record<string, unknown>[] {
  return clientMock.put.mock.calls.filter(([p]) => p === path).map(([, b]) => b as Record<string, unknown>)
}

/** The paths of the reads of the class list, in order. */
function classReads(): string[] {
  return clientMock.get.mock.calls.map(([p]) => String(p)).filter((p) => p.startsWith(`${API}/classes`))
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  classes = [klass()]
  nextPage = []
  refusal = null
  server()
})
afterEach(() => cleanup())

describe('BP-MAINTENANCE-26 the plans screen', () => {
  it('lists the active classes with the status of their plan', async () => {
    classes = [klass(), klass({ id: 'k-2', code: 'PRESS', name: 'Presses', plan_status: 'paused' })]
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    expect(await screen.findByTestId('plans-row-status-k-1')).toHaveTextContent('Active')
    expect(screen.getByTestId('plans-row-status-k-2')).toHaveTextContent('Paused')
    expect(screen.getByTestId('plans-row-class-k-1')).toHaveTextContent('VAN')
    expect(screen.getByTestId('plans-row-class-k-1')).toHaveTextContent('Delivery vans')
    // the screen reads the ACTIVE classes only
    expect(classReads().some((p) => p === `${API}/classes?active=true`)).toBe(true)
  })

  it('says that a pause and a resume make no catch-up burst', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    expect(await screen.findByTestId('plans-note')).toHaveTextContent('Pause, resume (no catch-up burst), end.')
  })

  it('Pause sends exactly the status to the plan of the class', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    fireEvent.click(await screen.findByTestId('plans-pause-k-1'))
    await waitFor(() => expect(putBodies(`${API}/classes/k-1/plan`)).toHaveLength(1))
    const body = putBodies(`${API}/classes/k-1/plan`)[0]!
    expect(Object.keys(body)).toEqual(['status'])
    expect(body['status']).toBe('paused')
    // the list is read again and the change is announced
    expect(await screen.findByText('The plan of VAN is Paused.')).toBeInTheDocument()
  })

  it('Resume sends the active status of a paused plan', async () => {
    classes = [klass({ plan_status: 'paused' })]
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    fireEvent.click(await screen.findByTestId('plans-resume-k-1'))
    await waitFor(() => expect(putBodies(`${API}/classes/k-1/plan`)).toHaveLength(1))
    expect(putBodies(`${API}/classes/k-1/plan`)[0]).toEqual({ status: 'active' })
  })

  it('End asks first: nothing is sent until the dialog is confirmed', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    fireEvent.click(await screen.findByTestId('plans-end-k-1'))
    const dialog = await screen.findByTestId('confirm-dialog')
    // the dialog says that the end is final, and names the class it ends
    expect(
      within(dialog).getByText('The plan of VAN is ended for good: it never makes orders again.'),
    ).toBeInTheDocument()
    expect(putBodies(`${API}/classes/k-1/plan`)).toHaveLength(0)
    fireEvent.click(within(dialog).getByRole('button', { name: 'End the plan' }))
    await waitFor(() => expect(putBodies(`${API}/classes/k-1/plan`)).toHaveLength(1))
    expect(putBodies(`${API}/classes/k-1/plan`)[0]).toEqual({ status: 'ended' })
  })

  it('an ended plan has no action left', async () => {
    classes = [klass({ plan_status: 'ended' })]
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    expect(await screen.findByTestId('plans-row-status-k-1')).toHaveTextContent('Ended')
    expect(screen.queryByTestId('plans-pause-k-1')).not.toBeInTheDocument()
    expect(screen.queryByTestId('plans-resume-k-1')).not.toBeInTheDocument()
    expect(screen.queryByTestId('plans-end-k-1')).not.toBeInTheDocument()
  })

  it('a 409 plan_ended is shown as a sentence', async () => {
    refusal = { status: 409, details: { reason: 'plan_ended' } }
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    fireEvent.click(await screen.findByTestId('plans-end-k-1'))
    const dialog = await screen.findByTestId('confirm-dialog')
    fireEvent.click(within(dialog).getByRole('button', { name: 'End the plan' }))
    expect(await within(dialog).findByText('The plan is already ended.')).toBeInTheDocument()
    expect(dialog).not.toHaveTextContent('plan_ended')
  })

  it('a reader sees the table and no action', async () => {
    renderMaintenance('/admin/maintenance/plans', READ_ONLY)
    expect(await screen.findByTestId('plans-row-status-k-1')).toBeInTheDocument()
    expect(screen.queryByTestId('plans-pause-k-1')).not.toBeInTheDocument()
    expect(screen.queryByTestId('plans-resume-k-1')).not.toBeInTheDocument()
    expect(screen.queryByTestId('plans-end-k-1')).not.toBeInTheDocument()
    expect(screen.getByTestId('plans-no-manage')).toHaveTextContent('You can read the plans, but not change them.')
  })

  it('names the class in the accessible name of a row action', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    expect(await screen.findByTestId('plans-pause-k-1')).toHaveAccessibleName('Pause VAN')
    expect(screen.getByTestId('plans-end-k-1')).toHaveAccessibleName('End VAN')
  })

  it('shows the classes of the next page instead of hiding them', async () => {
    nextPage = [klass({ id: 'k-2', code: 'PRESS', name: 'Presses', plan_status: 'paused' })]
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    // the server says that there is another page: the screen says so too
    fireEvent.click(await screen.findByTestId('plans-load-more'))
    expect(await screen.findByTestId('plans-row-status-k-2')).toHaveTextContent('Paused')
    // the next page is read with the cursor the server named (the last code of the first page)
    expect(classReads()).toContain(`${API}/classes?active=true&cursor=VAN`)
  })

  it('shows no Load more when every class fits on one page', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_PLAN_MANAGE)
    expect(await screen.findByTestId('plans-row-status-k-1')).toBeInTheDocument()
    expect(screen.queryByTestId('plans-load-more')).not.toBeInTheDocument()
  })
})
