// @vitest-environment jsdom
/** BP-MAINTENANCE-28 (M-8) screen part (REQ-923 part 3): the meters of an equipment card and the entry of one
 *  reading. The tab shows to a holder of the narrow atom only; the server refuses a lower value with its own
 *  reason and the screen shows it in words. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { API, READ_ONLY, bodiesOf, renderMaintenance, type ClientMock } from './maintenanceTestKit'
import type { AccessState } from '@/auth/access/types'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-m' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), getBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const client = clientMock as unknown as ClientMock

const TECHNICIAN: AccessState = {
  status: 'ready',
  info: {
    roles: [],
    platform_tenant: false,
    permissions: ['MaintenanceRead', 'MaintenanceMeterReadingEnter'],
  },
}

const CARD = { id: 'c-1', inventory_number: 'FA-1', name: 'Press machine' }

const METERS = {
  card: CARD,
  meters: [
    {
      id: 'm-1',
      asset_card_id: 'c-1',
      code: 'HOURS',
      name: 'Run hours',
      unit: 'h',
      active: true,
      created_at: '2026-12-01T09:00:00Z',
      last: { value: '120', read_at: '2026-12-20T08:00:00Z', read_by: 'u-1', read_by_name: 'Aliya', correction: false },
    },
    {
      id: 'm-2',
      asset_card_id: 'c-1',
      code: 'KM',
      name: null,
      unit: 'km',
      active: true,
      created_at: '2026-12-01T09:00:00Z',
      last: null,
    },
  ],
}

const PLAN = { card_id: 'c-1', class: null, combine_mode: 'absorb', works: [], due: [] }

/** The refusal the server answers for a value below the last one (the reason travels in the problem body). */
const REFUSED_LOWER_VALUE = { status: 422, details: { reason: 'value_below_last' } }

function serve(meters: unknown = METERS, refusal?: unknown) {
  client.get.mockImplementation(async (path: string) => {
    if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
    if (path === `${API}/cards/c-1/plan`) return PLAN
    if (path === `${API}/cards/c-1/meters`) return meters
    return { rows: [], next_cursor: null }
  })
  client.post.mockImplementation(async (path: string) => {
    if (path === `${API}/meters/m-1/readings`) {
      if (refusal !== undefined) throw refusal
      return {
        id: 'rd-1',
        meter_id: 'm-1',
        value: '130',
        read_at: '2026-12-22T09:00:00Z',
        read_by: 'u-2',
        read_by_name: 'Aliya',
        note: null,
        correction: false,
        previous_value: '120',
        created_at: '2026-12-22T09:00:00Z',
      }
    }
    return {}
  })
}

/** Opens the tab with the meters and waits for the list. */
async function openMetersTab() {
  fireEvent.click(await screen.findByRole('tab', { name: 'Meters' }))
  return screen.findByTestId('meters-table')
}

describe('the meters of an equipment card', () => {
  beforeEach(() => {
    vi.clearAllMocks()
  })
  afterEach(() => cleanup())

  it('shows the tab with the meters to a holder of the reading atom only', async () => {
    serve()
    const { unmount } = renderMaintenance('/admin/maintenance/plan/c-1', READ_ONLY)
    await screen.findByTestId('plan-empty')
    expect(screen.queryByRole('tab', { name: 'Meters' })).toBeNull()
    unmount()

    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    expect(await screen.findByRole('tab', { name: 'Meters' })).toBeInTheDocument()
  })

  it('shows every meter with its unit, the last value, the date and the who', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    const table = await openMetersTab()
    const rows = table.querySelectorAll('[data-testid="meters-row"]')
    expect(rows).toHaveLength(2)
    expect(rows[0]).toHaveTextContent('HOURS')
    expect(rows[0]).toHaveTextContent('Run hours')
    expect(rows[0]).toHaveTextContent('h')
    expect(rows[0]).toHaveTextContent('120')
    expect(rows[0]).toHaveTextContent('Aliya')
    // a meter without a reading shows no value, no date and no name (never a raw id)
    expect(rows[1]).toHaveTextContent('No reading yet')
    expect(rows[1]).not.toHaveTextContent('u-')
  })

  it('shows the code of the meter in the mono style and the name of the counter in the normal one', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    const table = await openMetersTab()
    const row = table.querySelectorAll('[data-testid="meters-row"]')[0]
    const cell = row.querySelectorAll('td')[0]
    const code = cell.querySelector('span.mono')
    expect(code).not.toBeNull()
    expect(code).toHaveTextContent('HOURS')
    // the name of the counter is not in the mono style: only the code is
    expect(code?.textContent).not.toContain('Run hours')
    expect(cell).toHaveTextContent('Run hours')
  })

  it('shows the placeholder of a meter without a reading in the normal style', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    const table = await openMetersTab()
    const rows = table.querySelectorAll('[data-testid="meters-row"]')
    const cells = rows[1].querySelectorAll('td')
    expect(cells[2]).toHaveTextContent('No reading yet')
    expect(cells[2]).not.toHaveClass('mono')
    expect(cells[3]).not.toHaveClass('mono')
    // a meter that HAS a reading keeps the mono style of the value and of the date
    const read = rows[0].querySelectorAll('td')
    expect(read[2]).toHaveClass('mono')
    expect(read[3]).toHaveClass('mono')
  })

  it('shows the date of the reading in the mono style of a table (never wrapped)', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    const table = await openMetersTab()
    const row = table.querySelectorAll('[data-testid="meters-row"]')[0]
    const dateCell = Array.from(row.querySelectorAll('td')).find((cell) =>
      /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$/.test(cell.textContent ?? ''),
    )
    expect(dateCell).toBeDefined()
    expect(dateCell).toHaveClass('mono')
  })

  it('shows the empty state when the equipment has no meter yet', async () => {
    serve({ card: CARD, meters: [] })
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    fireEvent.click(await screen.findByRole('tab', { name: 'Meters' }))
    expect(await screen.findByTestId('meters-empty')).toBeInTheDocument()
  })

  it('enters ONE reading: the body carries exactly the keys of the route', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '130' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    await waitFor(() => expect(bodiesOf(client, `${API}/meters/m-1/readings`)).toHaveLength(1))
    const body = bodiesOf(client, `${API}/meters/m-1/readings`)[0]
    expect(Object.keys(body).sort()).toEqual(['idempotency_key', 'read_at', 'value'])
    expect(body['value']).toBe('130')
    expect(String(body['read_at'])).toMatch(/^\d{4}-\d{2}-\d{2}T/)
    expect(String(body['idempotency_key'])).not.toBe('')
  })

  it('refuses a lower value with the plain message of the server', async () => {
    serve(METERS, REFUSED_LOWER_VALUE)
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: '90' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    const error = await screen.findByTestId('meters-error')
    expect(error).toHaveTextContent('lower than the last reading')
    // the raw reason never reaches the screen
    expect(error).not.toHaveTextContent('value_below_last')
  })

  it('refuses a value that is not a number before the call', async () => {
    serve()
    renderMaintenance('/admin/maintenance/plan/c-1', TECHNICIAN)
    await openMetersTab()
    fireEvent.change(screen.getByTestId('meters-value'), { target: { value: 'abc' } })
    fireEvent.click(screen.getByTestId('meters-submit'))
    expect(await screen.findByText('The value must be a number with at most three decimals.')).toBeInTheDocument()
    expect(bodiesOf(client, `${API}/meters/m-1/readings`)).toHaveLength(0)
  })
})
