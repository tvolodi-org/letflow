// @vitest-environment jsdom
/** BP-MAINTENANCE-29 (M-9) screen part: the next due dates of a card and the move of one date. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { API, READ_ONLY, bodiesOf, renderMaintenance, type ClientMock } from './maintenanceTestKit'
import type { AccessState } from '@/auth/access/types'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-m' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), getBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const client = clientMock as unknown as ClientMock

const PLANNER: AccessState = {
  status: 'ready',
  info: {
    roles: [],
    platform_tenant: false,
    permissions: ['MaintenanceRead', 'MaintenancePlanManage', 'MaintenanceOrderManage'],
  },
}

const PLAN = {
  card_id: 'c-1',
  class: { id: 'k-1', code: 'PRESS', name: 'Presses' },
  combine_mode: 'absorb',
  works: [
    { key: 'oil', name: 'Oil change' },
    { key: 'check', name: 'Check' },
  ],
  due: [{ date: '2027-01-15', work_key: 'oil', includes: ['check'] }],
}

function serve(plan: unknown = PLAN) {
  client.get.mockImplementation(async (path: string) => {
    if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
    if (path === `${API}/cards/c-1/plan`) return plan
    return { rows: [], next_cursor: null }
  })
  client.post.mockImplementation(async () => ({ planned_date: '2027-01-20', order_id: null, changed: true }))
}

describe('maintenance plan screen', () => {
  beforeEach(() => {
    vi.clearAllMocks()
  })
  afterEach(() => cleanup())

  it('shows the next due dates with the work names', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', READ_ONLY)
    const row = await screen.findByTestId('plan-row')
    expect(row).toHaveTextContent('2027-01-15')
    expect(row).toHaveTextContent('Oil change')
    expect(row).toHaveTextContent('Check')
    expect(screen.queryByTestId('plan-move')).toBeNull()
  })

  it('shows the empty state for a card with no plan', async () => {
    serve({ card_id: 'c-1', class: null, combine_mode: 'absorb', works: [], due: [] })
    renderMaintenance('/admin/maintenance/plan/c-1', READ_ONLY)
    expect(await screen.findByTestId('plan-empty')).toBeInTheDocument()
  })

  it('moves one date: the body carries exactly the route keys', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', PLANNER)
    fireEvent.click(await screen.findByTestId('plan-move'))
    const input = (await screen.findAllByLabelText(/New date/)).find((e) => e.tagName === 'INPUT') as HTMLElement
    fireEvent.change(input, { target: { value: '2027-01-20' } })
    fireEvent.click(within(screen.getByTestId('plan-move-dialog')).getByRole('button', { name: 'Move' }))
    await waitFor(() => expect(bodiesOf(client, `${API}/cards/c-1/plan/move`)).toHaveLength(1))
    expect(bodiesOf(client, `${API}/cards/c-1/plan/move`)[0]).toEqual({
      work_key: 'oil',
      due_date: '2027-01-15',
      new_date: '2027-01-20',
      scope: 'this_date',
    })
  })
})
