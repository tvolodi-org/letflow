// @vitest-environment jsdom
/** BP-MAINTENANCE-30 (M-10) screen part: the read-only calendar of due work and the shared CalendarGrid. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { monthCells, shiftMonth } from '@/components/ui/CalendarGrid'
import { API, READ_ONLY, renderMaintenance, type ClientMock } from './maintenanceTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-m' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), getBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const client = clientMock as unknown as ClientMock

const MONTH = new Date().toISOString().slice(0, 7)
const day = (n: number) => `${MONTH}-${String(n).padStart(2, '0')}`
const asset = { id: 'c-1', inventory_number: 'INV-1', name: 'Van' }

function serve(due: unknown[] = [], orders: unknown[] = [], truncated = false) {
  client.get.mockImplementation(async (path: string) => {
    if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
    if (path.startsWith(`${API}/plans/due`)) return { today: day(10), truncated, rows: due }
    if (path.startsWith(`${API}/orders`)) return { rows: orders, next_cursor: null }
    return { rows: [], next_cursor: null }
  })
}

describe('CalendarGrid helpers', () => {
  it('starts weeks on Monday and covers whole weeks', () => {
    const cells = monthCells('2026-12')
    expect(cells).toHaveLength(35)
    expect(cells[0]).toEqual({ iso: '2026-11-30', inMonth: false })
    expect(cells.filter((c) => c.inMonth)).toHaveLength(31)
  })
  it('shifts across a year end', () => {
    expect(shiftMonth('2026-12', 1)).toBe('2027-01')
    expect(shiftMonth('2027-01', -1)).toBe('2026-12')
  })
})

describe('maintenance calendar screen', () => {
  beforeEach(() => vi.clearAllMocks())
  afterEach(() => cleanup())

  it('puts an order and a due date on their days and marks overdue with a word', async () => {
    serve(
      [{ date: day(3), overdue: true, asset, class: { id: 'k', code: 'V', name: 'Vans' }, work_key: 'oil', work_name: 'Oil change', includes: [] }],
      [{ id: 'o-1', number: 'WO-1', status: 'open', planned_date: day(12), asset }],
    )
    renderMaintenance('/admin/maintenance/calendar', READ_ONLY)
    const order = await screen.findByTestId('calendar-order')
    expect(order).toHaveTextContent('WO-1')
    expect(order).toHaveAttribute('href', '/admin/maintenance/orders/o-1')
    expect(order.closest('[data-date]')).toHaveAttribute('data-date', day(12))
    const due = screen.getByTestId('calendar-due-overdue')
    expect(due).toHaveTextContent('Overdue: Oil change')
    expect(due).toHaveAttribute('href', '/admin/maintenance/plan/c-1')
    expect(due.closest('[data-date]')).toHaveAttribute('data-date', day(3))
  })

  it('reads only: the range goes in the query and no write is called', async () => {
    serve()
    renderMaintenance('/admin/maintenance/calendar', READ_ONLY)
    expect(await screen.findByTestId('calendar-empty')).toBeInTheDocument()
    const paths = client.get.mock.calls.map((c) => String(c[0]))
    expect(paths.some((p) => p.startsWith(`${API}/orders?planned_from=${day(1)}&planned_until=`))).toBe(true)
    expect(paths.some((p) => p.startsWith(`${API}/plans/due?from=${day(1)}&until=`))).toBe(true)
    expect(client.post).not.toHaveBeenCalled()
    expect(client.patch).not.toHaveBeenCalled()
  })

  it('shows the truncated notice and loads the next month on click', async () => {
    serve([], [], true)
    renderMaintenance('/admin/maintenance/calendar', READ_ONLY)
    expect(await screen.findByTestId('calendar-truncated')).toBeInTheDocument()
    const before = client.get.mock.calls.length
    const headingBefore = screen.getByTestId('calendar-month').textContent
    expect(headingBefore).not.toMatch(/^\d{4}-\d{2}$/)
    fireEvent.click(screen.getByTestId('calendar-next'))
    await waitFor(() => expect(client.get.mock.calls.length).toBeGreaterThan(before))
    expect(screen.getByTestId('calendar-month').textContent).not.toBe(headingBefore)
  })
})
