// @vitest-environment jsdom
/** BP-MAINTENANCE-30 (M-10) screen part: the read-only calendar of due work and the shared CalendarGrid. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useLocation, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { monthCells, shiftMonth, shiftWeek, weekCells } from '@/components/ui/CalendarGrid'
import { maintenanceRouteObjects } from '../maintenanceRoutes'
import { API, READ_ONLY, renderMaintenance, type ClientMock } from './maintenanceTestKit'
import { choose, pickerInput } from './maintenancePickerDriver'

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
/** The active classes of the tenant (the pick of the class filter). */
const CLASS_ROWS = [
  { id: 'k-1', code: 'VAN', name: 'Delivery vans', active: true, plan_status: 'active', work_types: [] },
  { id: 'k-2', code: 'PRS', name: 'Presses', active: true, plan_status: 'active', work_types: [] },
]

/** The fake server of the calendar. `classes` is the answer of GET /classes; the string 'fail' is a broken list.
 *  `oneClass` is the answer of the read of ONE class (the class of the filter in force): it can answer while
 *  the list is broken. */
function serve(
  due: unknown[] = [],
  orders: unknown[] = [],
  truncated = false,
  classes: unknown[] | 'fail' = CLASS_ROWS,
  oneClass: unknown[] | 'fail' = CLASS_ROWS,
) {
  client.get.mockImplementation(async (path: string) => {
    if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
    if (path.startsWith(`${API}/plans/due`)) return { today: day(10), truncated, rows: due }
    if (path.startsWith(`${API}/orders`)) return { rows: orders, next_cursor: null }
    if (path.startsWith(`${API}/classes`)) {
      // The read of one class (the class of the filter in force) is not the list.
      const one = /\/classes\/([^?]+)$/.exec(path)
      if (one) {
        if (oneClass === 'fail') throw { status: 500, details: { reason: 'unknown' } }
        const found = oneClass.find((c) => (c as { id: string }).id === one[1])
        return found ?? { status: 404, details: { reason: 'not_found' } }
      }
      if (classes === 'fail') throw { status: 500, details: { reason: 'unknown' } }
      return { rows: classes, next_cursor: null }
    }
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
  it('gives the seven days of the Monday-first week of a date', () => {
    expect(weekCells('2026-12-15').map((c) => c.iso)).toEqual([
      '2026-12-14',
      '2026-12-15',
      '2026-12-16',
      '2026-12-17',
      '2026-12-18',
      '2026-12-19',
      '2026-12-20',
    ])
    expect(weekCells('2026-12-15').every((c) => c.inMonth)).toBe(true)
  })
  it('gives the week that crosses a month and the week that crosses a year', () => {
    expect(weekCells('2026-11-30').map((c) => c.iso)).toEqual([
      '2026-11-30',
      '2026-12-01',
      '2026-12-02',
      '2026-12-03',
      '2026-12-04',
      '2026-12-05',
      '2026-12-06',
    ])
    expect(weekCells('2026-12-28').map((c) => c.iso)).toEqual([
      '2026-12-28',
      '2026-12-29',
      '2026-12-30',
      '2026-12-31',
      '2027-01-01',
      '2027-01-02',
      '2027-01-03',
    ])
  })
  it('keeps a Sunday in the week that starts on the Monday before it', () => {
    expect(weekCells('2026-12-27').map((c) => c.iso)).toEqual([
      '2026-12-21',
      '2026-12-22',
      '2026-12-23',
      '2026-12-24',
      '2026-12-25',
      '2026-12-26',
      '2026-12-27',
    ])
  })
  it('shifts a week by seven days across a year end', () => {
    expect(shiftWeek('2026-12-28', 1)).toBe('2027-01-04')
    expect(shiftWeek('2027-01-04', -1)).toBe('2026-12-28')
    expect(shiftWeek('2026-12-15', 2)).toBe('2026-12-29')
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

/** The address the screen is at, so a test can read what the screen wrote into it. */
function LocationProbe() {
  const location = useLocation()
  return <span data-testid="probe-url">{`${location.pathname}${location.search}`}</span>
}

const MaintenanceRoutes = () => useRoutes(maintenanceRouteObjects)

/** The calendar screen with the address of the screen next to it. */
function renderCalendarWithAddress(path: string) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider state={READ_ONLY}>
        <MemoryRouter initialEntries={[path]}>
          <MaintenanceRoutes />
          <LocationProbe />
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
  return qc
}

const paths = () => client.get.mock.calls.map((c) => String(c[0]))

describe('maintenance calendar week view', () => {
  beforeEach(() => vi.clearAllMocks())
  afterEach(() => cleanup())

  it('asks the server for exactly the week of the date in the URL and shows its days', async () => {
    serve(
      [{ date: '2026-12-16', overdue: true, asset, class: { id: 'k', code: 'V', name: 'Vans' }, work_key: 'oil', work_name: 'Oil change', includes: [] }],
      [{ id: 'o-9', number: 'WO-9', status: 'open', planned_date: '2026-12-16', asset }],
    )
    renderMaintenance('/admin/maintenance/calendar?view=week&date=2026-12-15', READ_ONLY)
    const order = await screen.findByTestId('calendar-order')
    expect(order.closest('[data-date]')).toHaveAttribute('data-date', '2026-12-16')
    expect(screen.getByTestId('calendar-due-overdue').closest('[data-date]')).toHaveAttribute('data-date', '2026-12-16')
    expect(paths().some((p) => p.startsWith(`${API}/orders?planned_from=2026-12-14&planned_until=2026-12-20`))).toBe(true)
    expect(paths().some((p) => p.startsWith(`${API}/plans/due?from=2026-12-14&until=2026-12-20`))).toBe(true)
    // The title names the range of the week.
    const heading = screen.getByTestId('calendar-month').textContent ?? ''
    expect(heading).toMatch(/(^|\D)14(\D|$)/)
    expect(heading).toMatch(/(^|\D)20(\D|$)/)
    // The seven days of the week are the cells of the grid.
    expect(document.querySelectorAll('[data-testid="calendar-day"]')).toHaveLength(7)
  })

  it('moves a week at a time and keeps the week in the address', async () => {
    serve([], [{ id: 'o-9', number: 'WO-9', status: 'open', planned_date: '2026-12-16', asset }])
    renderCalendarWithAddress('/admin/maintenance/calendar?view=week&date=2026-12-15')
    await screen.findByTestId('calendar-order')
    fireEvent.click(screen.getByTestId('calendar-next'))
    await waitFor(() => expect(paths().some((p) => p.includes('planned_from=2026-12-21&planned_until=2026-12-27'))).toBe(true))
    expect(screen.getByTestId('probe-url').textContent).toContain('view=week')
    expect(screen.getByTestId('probe-url').textContent).toContain('date=2026-12-22')
    fireEvent.click(screen.getByTestId('calendar-prev'))
    await waitFor(() => expect(screen.getByTestId('probe-url').textContent).toContain('date=2026-12-15'))
  })

  it('switches to the week view, asks for that week and keeps the view in the address', async () => {
    serve()
    renderCalendarWithAddress('/admin/maintenance/calendar')
    expect(await screen.findByTestId('calendar-empty')).toBeInTheDocument()
    fireEvent.click(screen.getByTestId('calendar-view-week'))
    const week = weekCells(`${MONTH}-01`)
    await waitFor(() => expect(paths().some((p) => p.includes(`planned_from=${week[0].iso}&planned_until=${week[6].iso}`))).toBe(true))
    expect(screen.getByTestId('probe-url').textContent).toContain('view=week')
    expect(screen.getByTestId('probe-url').textContent).toContain(`date=${MONTH}-01`)
    // The month view comes back on the same month and the address carries no view any more.
    fireEvent.click(screen.getByTestId('calendar-view-month'))
    await waitFor(() => expect(screen.getByTestId('probe-url').textContent).not.toContain('view=week'))
    expect(document.querySelectorAll('[data-testid="calendar-day"]').length).toBeGreaterThan(7)
  })
})

describe('maintenance calendar filters', () => {
  beforeEach(() => vi.clearAllMocks())
  afterEach(() => cleanup())

  it('sends the type and the class to the server in the exact query strings', async () => {
    serve()
    renderCalendarWithAddress('/admin/maintenance/calendar?type=preventive&class_id=k-1')
    expect(await screen.findByTestId('calendar-filtered-empty')).toBeInTheDocument()
    const orders = paths().find((p) => p.startsWith(`${API}/orders?`))
    expect(orders).toContain('type=preventive')
    expect(orders).toContain('plan_id=k-1')
    const due = paths().find((p) => p.startsWith(`${API}/plans/due?`))
    expect(due).toContain('class_id=k-1')
    // The list of the classes is read once for the pick.
    expect(paths().filter((p) => p.startsWith(`${API}/classes`))).toHaveLength(1)
  })

  it('asks for no due rows when the type is corrective: a due date is always preventive', async () => {
    serve()
    renderCalendarWithAddress('/admin/maintenance/calendar?type=corrective')
    expect(await screen.findByTestId('calendar-filtered-empty')).toBeInTheDocument()
    expect(paths().some((p) => p.startsWith(`${API}/plans/due`))).toBe(false)
    expect(paths().some((p) => p.includes('type=corrective'))).toBe(true)
  })

  it('puts the class of the pick into the address and into the request', async () => {
    serve()
    renderCalendarWithAddress('/admin/maintenance/calendar')
    expect(await screen.findByTestId('calendar-empty')).toBeInTheDocument()
    await choose('calendar-filter-class', 'k-2')
    await waitFor(() => expect(screen.getByTestId('probe-url').textContent).toContain('class_id=k-2'))
    await waitFor(() => expect(paths().some((p) => p.includes('plan_id=k-2'))).toBe(true))
  })

  it('keeps the filters in the address when the view changes', async () => {
    serve()
    renderCalendarWithAddress('/admin/maintenance/calendar?type=preventive&class_id=k-1')
    expect(await screen.findByTestId('calendar-filtered-empty')).toBeInTheDocument()
    fireEvent.click(screen.getByTestId('calendar-view-week'))
    await waitFor(() => expect(screen.getByTestId('probe-url').textContent).toContain('view=week'))
    expect(screen.getByTestId('probe-url').textContent).toContain('type=preventive')
    expect(screen.getByTestId('probe-url').textContent).toContain('class_id=k-1')
    // The week asks for the same filtered rows.
    await waitFor(() => expect(paths().some((p) => p.includes('type=preventive') && p.includes('plan_id=k-1'))).toBe(true))
  })

  it('clears the filters and asks the server without them', async () => {
    serve()
    renderCalendarWithAddress('/admin/maintenance/calendar?type=preventive&class_id=k-1')
    expect(await screen.findByTestId('calendar-filtered-empty')).toBeInTheDocument()
    fireEvent.click(screen.getByTestId('filter-bar-clear'))
    await waitFor(() => expect(screen.getByTestId('probe-url').textContent).not.toContain('type='))
    expect(screen.getByTestId('probe-url').textContent).not.toContain('class_id=')
    await waitFor(() => expect(paths().some((p) => !p.includes('type=') && !p.includes('plan_id='))).toBe(true))
    expect(await screen.findByTestId('calendar-empty')).toBeInTheDocument()
  })

  it('keeps the calendar working when the list of the classes does not come', async () => {
    serve(
      [{ date: day(3), overdue: true, asset, class: { id: 'k', code: 'V', name: 'Vans' }, work_key: 'oil', work_name: 'Oil change', includes: [] }],
      [{ id: 'o-1', number: 'WO-1', status: 'open', planned_date: day(12), asset }],
      false,
      'fail',
    )
    renderCalendarWithAddress('/admin/maintenance/calendar')
    expect(await screen.findByTestId('calendar-order')).toHaveTextContent('WO-1')
    // The pick of the class has no class to offer, and the calendar still works.
    expect(await screen.findByTestId('calendar-filter-class-error')).toBeInTheDocument()
    expect(screen.getByTestId('calendar-due-overdue')).toBeInTheDocument()
  })

  it('shows the class of the address in the pick even when the list does not offer it', async () => {
    serve()
    renderCalendarWithAddress('/admin/maintenance/calendar?class_id=k-9')
    expect(await screen.findByTestId('calendar-filtered-empty')).toBeInTheDocument()
    // The pick shows the filter that is in force, never an empty control.
    await waitFor(() => expect(pickerInput('calendar-filter-class').value).toBe('Class not in the list'))
  })

  it('names the class of the address even when the list of the classes does not come', async () => {
    serve([], [], false, 'fail', CLASS_ROWS)
    renderCalendarWithAddress('/admin/maintenance/calendar?class_id=k-1')
    // The pick names the filter that is in force, never an empty control: the class is read by its id.
    await waitFor(() => expect(pickerInput('calendar-filter-class').value).toBe('Delivery vans – VAN'))
    // and the chip of the filter names it the same way
    await waitFor(() => expect(screen.getByTestId('filter-bar-chip')).toHaveTextContent('Delivery vans – VAN'))
  })

  it('the chip of the class filter names the class the way the pick shows it', async () => {
    // the list of the classes does not hold the class of the address; the read of it by its id does
    serve([], [], false, CLASS_ROWS, [{ id: 'k-9', code: 'PRS', name: 'Presses' }])
    renderCalendarWithAddress('/admin/maintenance/calendar?class_id=k-9')
    await waitFor(() => expect(pickerInput('calendar-filter-class').value).toBe('Presses – PRS'))
    await waitFor(() => expect(screen.getByTestId('filter-bar-chip')).toHaveTextContent('Presses – PRS'))
  })

  it('keeps its class list out of the cache of the classes screen: one key, one shape', async () => {
    serve()
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    const calendar = renderMaintenance('/admin/maintenance/calendar', READ_ONLY, qc)
    expect(await screen.findByTestId('calendar-empty')).toBeInTheDocument()
    calendar.unmount()
    // The classes screen reads the same rows with a paged shape; it must not read the entry of the calendar.
    renderMaintenance('/admin/maintenance/classes?active=true', READ_ONLY, qc)
    expect(await screen.findByTestId('class-row-active-k-1')).toBeInTheDocument()
  })
})

// T-5634: the month the screen opens on is the month of the tenant day (the server's `today`); before
// the server has answered, the browser's own day stands in, never the UTC one.
describe('the month the screen opens on (T-5634)', () => {
  beforeEach(() => vi.clearAllMocks())
  afterEach(() => {
    cleanup()
    vi.useRealTimers()
    vi.unstubAllEnvs()
  })

  it('opens on the month of the server day, and a month the reader moved to stays', async () => {
    serve()
    const fake = client.get.getMockImplementation() as (path: string) => Promise<unknown>
    client.get.mockImplementation(async (path: string) =>
      path.startsWith(`${API}/plans/due`) ? { today: '2031-03-10', truncated: false, rows: [] } : fake(path),
    )
    renderMaintenance('/admin/maintenance/calendar', READ_ONLY)
    await waitFor(() => expect(screen.getByTestId('calendar-month')).toHaveTextContent('March 2031'))
    expect(client.get.mock.calls.some((c) => String(c[0]).startsWith(`${API}/plans/due?from=2031-03-01&until=2031-03-31`))).toBe(true)
    fireEvent.click(screen.getByTestId('calendar-next'))
    await waitFor(() => expect(screen.getByTestId('calendar-month')).toHaveTextContent('April 2031'))
  })

  it('asks first for the month of the local day at a year change, not the UTC month', async () => {
    vi.stubEnv('TZ', 'Pacific/Kiritimati')
    vi.useFakeTimers({ toFake: ['Date'] })
    vi.setSystemTime(new Date('2026-12-31T20:00:00Z'))
    serve()
    renderMaintenance('/admin/maintenance/calendar', READ_ONLY)
    await waitFor(() =>
      expect(client.get.mock.calls.some((c) => String(c[0]).startsWith(`${API}/orders?planned_from=2027-01-01&`))).toBe(true),
    )
  })
})
