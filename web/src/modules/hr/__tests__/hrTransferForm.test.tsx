// @vitest-environment jsdom
/** T-4835, the gap analysis P-10 (BP-HR-81): the form of the transfer order.
 *
 *  The transfer order is written by the Chief HR Officer in the order register: the form of the kind
 *  opens in the panel of the orders, and it names the new unit, the new position (which may be
 *  empty) and the date the move begins. The body of the order carries those three keys and nothing
 *  else: the server refuses a body with a key it does not know (`field_invalid`,
 *  `Letflow.Modules.Hr.Orders.check_transfer/2`).
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { hrRouteObjects } from '../hrRoutes'
import { choose, optionTexts, pickerInput } from './hrPickerDriver'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({
  get: vi.fn(),
  put: vi.fn(),
  post: vi.fn(),
  patch: vi.fn(),
  delete: vi.fn(),
  postFile: vi.fn(),
  getBlob: vi.fn(),
}))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
// The org structure of the company (the units and the positions of the pickers) is read through the
// generic entity query, the same read the employee card form uses.
const entitiesMock = vi.hoisted(() => ({ queryRecords: vi.fn() }))
vi.mock('@/api/entities', () => ({ entitiesApi: { queryRecords: entitiesMock.queryRecords } }))

const LIST = '/api/v1/modules/hr/orders'
const KINDS = '/api/v1/modules/hr/order-kinds'
const SETTINGS = '/api/v1/tenant/settings'

/** An invented draft of a transfer order (invented data only, D-261). */
const TRANSFER = {
  record_id: 'o-1',
  kind: 'transfer',
  series: 'k',
  state: 'draft',
  order_date: '2026-12-01',
  basis: 'Plan of the reorganisation',
  body: { new_unit_id: 'u-2', new_position_id: 'p-2', from_date: '2026-12-15' },
  employees: ['c-1'],
}

/** The units of the company: the retired one is in the list, the pickers do not offer it. */
const UNIT = { record_id: 'u-1', field_values: { name: 'Production', code: 'PRD', active: true } }
const UNIT2 = { record_id: 'u-2', field_values: { name: 'Sales', code: 'SLS', active: true } }
const RETIRED_UNIT = { record_id: 'u-3', field_values: { name: 'Retired unit', code: 'OLD', active: false } }
/** The positions of the company: each of them names its unit. */
const POSITION = { record_id: 'p-1', field_values: { name: 'Engineer', code: 'ENG', active: true, org_unit_id: 'u-1' } }
const POSITION2 = { record_id: 'p-2', field_values: { name: 'Manager', code: 'MGR', active: true, org_unit_id: 'u-2' } }

/** The fake server: the order, the register, the kinds of the register and the settings. */
function fakeServer(order: unknown = TRANSFER) {
  clientMock.get.mockImplementation(async (path: string) => {
    const p = String(path)
    if (p === `${LIST}/o-1`) return order
    if (p === LIST) return { items: [TRANSFER], truncated: false }
    if (p === KINDS) {
      return { items: [{ kind: 'transfer', available: true, start: 'draft', permission: 'HrAccess' }] }
    }
    if (p === SETTINGS) return { tenant_id: 'tid-hr', app_name: 'Steppe Supply LLP', timezone: 'Asia/Almaty' }
    return {}
  })
  entitiesMock.queryRecords.mockImplementation(async (type: string) => ({
    items: type === 'org_unit' ? [UNIT, UNIT2, RETIRED_UNIT] : [POSITION, POSITION2],
    next_cursor: null,
  }))
}

/** The refusal of the server, as the client keeps it: the code of the refusal is the detail. */
function problem(status: number, detail: string) {
  return { status, message: 'x', code: String(status), details: { type: 'about:blank', title: 'x', status, detail } }
}

function renderPage(at: string) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider
        state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] } }}
      >
        <MemoryRouter initialEntries={[at]}>
          <Routes />
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

function Routes() {
  return useRoutes(hrRouteObjects)
}

beforeEach(() => {
  clientMock.get.mockReset()
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  clientMock.delete.mockReset()
  entitiesMock.queryRecords.mockReset()
})
afterEach(() => cleanup())

describe('the form of the transfer order (the gap analysis P-10, BP-HR-81)', () => {
  it('names the new unit, the new position and the date the move begins', async () => {
    fakeServer()
    renderPage('/admin/hr/orders/new?kind=transfer')
    expect(await screen.findByText('New department')).toBeInTheDocument()
    expect(screen.getByText('New position')).toBeInTheDocument()
    expect(screen.getByText('The date the move begins')).toBeInTheDocument()
    // the employee of the transfer is named in the order itself, not in the lines of a bonus
    expect(screen.getByText('Employee')).toBeInTheDocument()
  })

  it('offers the active units and the active positions only', async () => {
    fakeServer()
    renderPage('/admin/hr/orders/new?kind=transfer')
    const units = await optionTexts('hr-transfer-unit', 'PRD–Production')
    expect(units).toContain('SLS–Sales')
    // a retired unit is not offered: the server refuses it (`unit_inactive`)
    expect(units).not.toContain('OLD–Retired unit')
  })

  it('offers the positions of the chosen unit only', async () => {
    fakeServer()
    renderPage('/admin/hr/orders/o-1')
    // the draft moves the employee to the unit `u-2`: the position of the other unit is not offered
    const positions = await optionTexts('hr-transfer-position', 'Manager–MGR')
    expect(positions).not.toContain('Engineer–ENG')
    // the position may be empty: the empty choice stands first, with the word of the screen
    expect(positions[0]).toBe('No position')
  })

  it('picking the empty choice sends a transfer with no position', async () => {
    fakeServer()
    clientMock.patch.mockResolvedValue(TRANSFER)
    renderPage('/admin/hr/orders/o-1')
    await waitFor(() => expect(pickerInput('hr-transfer-position').value).toBe('Manager – MGR'))
    await choose('hr-transfer-position', '')
    expect(pickerInput('hr-transfer-position').value).toBe('No position')
    fireEvent.click(await screen.findByTestId('hr-order-save'))
    await waitFor(() => expect(clientMock.patch.mock.calls.length).toBeGreaterThan(0))
    const body = clientMock.patch.mock.calls[0][1] as { body: { new_position_id: string } }
    expect(body.body.new_position_id).toBe('')
  })

  it('a saved order that names a retired unit still shows its name', async () => {
    fakeServer({ ...TRANSFER, body: { new_unit_id: 'u-3', new_position_id: '', from_date: '2026-12-15' } })
    renderPage('/admin/hr/orders/o-1')
    await waitFor(() => expect(pickerInput('hr-transfer-unit').value).toBe('OLD – Retired unit'))
  })

  it('sends the body of the kind and nothing else', async () => {
    fakeServer()
    clientMock.patch.mockResolvedValue(TRANSFER)
    renderPage('/admin/hr/orders/o-1')
    const save = await screen.findByTestId('hr-order-save')
    fireEvent.click(save)
    await waitFor(() => expect(clientMock.patch.mock.calls.length).toBeGreaterThan(0))
    const body = clientMock.patch.mock.calls[0][1] as Record<string, unknown>
    expect(body['body']).toEqual({ new_unit_id: 'u-2', new_position_id: 'p-2', from_date: '2026-12-15' })
    expect(body['employees']).toEqual(['c-1'])
    // the transfer has no reason and no lines of its own: the server refuses a body with a key it
    // does not know (`field_invalid`)
    expect(body['body']).not.toHaveProperty('reason')
    expect(body['body']).not.toHaveProperty('lines')
  })

  it('names the empty date the move begins under its field and writes nothing', async () => {
    fakeServer({ ...TRANSFER, body: { new_unit_id: 'u-2', new_position_id: 'p-2', from_date: '' } })
    renderPage('/admin/hr/orders/o-1')
    const save = await screen.findByTestId('hr-order-save')
    fireEvent.click(save)
    expect(await screen.findByText('Write the date the move begins.')).toBeInTheDocument()
    expect(clientMock.patch.mock.calls.length).toBe(0)
  })

  it('shows the refusal of the server as a plain sentence', async () => {
    fakeServer()
    clientMock.patch.mockRejectedValue(problem(422, 'transfer_no_change'))
    renderPage('/admin/hr/orders/o-1')
    const save = await screen.findByTestId('hr-order-save')
    fireEvent.click(save)
    expect(
      await screen.findByText(
        'The transfer changes nothing: the employee is already in that department and in that position.',
      ),
    ).toBeInTheDocument()
  })
})

/** The load error of the pickers (the rule 3 of the design system): a danger banner with a retry. */
describe('the load error of the pickers of the transfer', () => {
  /** The read of the org structure fails: the units or the positions cannot be read. */
  function failingOrg(failing: 'unit' | 'position') {
    fakeServer()
    entitiesMock.queryRecords.mockImplementation(async (type: string) => {
      if ((failing === 'unit' && type === 'org_unit') || (failing === 'position' && type === 'org_position')) {
        throw new Error('the read failed')
      }
      return { items: [], next_cursor: null }
    })
  }

  it('shows the units that could not be read as a danger banner with a retry', async () => {
    failingOrg('unit')
    renderPage('/admin/hr/orders/o-1')
    const banner = await screen.findByText('The departments of the company could not be read.')
    // the banner of a load error is a banner, not a faint hint (the rule 3, the contrast rule)
    expect(banner.closest('[role="alert"]')).not.toBeNull()
    expect(banner.closest('.lf-hint')).toBeNull()
    expect(screen.getByRole('button', { name: 'Retry' })).toBeInTheDocument()
  })

  it('shows the positions that could not be read as a danger banner with a retry', async () => {
    failingOrg('position')
    renderPage('/admin/hr/orders/o-1')
    const banner = await screen.findByText('The positions of the company could not be read.')
    expect(banner.closest('[role="alert"]')).not.toBeNull()
    expect(banner.closest('.lf-hint')).toBeNull()
    expect(screen.getByRole('button', { name: 'Retry' })).toBeInTheDocument()
  })

  it('the retry reads the units again', async () => {
    failingOrg('unit')
    renderPage('/admin/hr/orders/o-1')
    await screen.findByText('The departments of the company could not be read.')
    const before = entitiesMock.queryRecords.mock.calls.length
    fireEvent.click(screen.getByRole('button', { name: 'Retry' }))
    await waitFor(() => expect(entitiesMock.queryRecords.mock.calls.length).toBeGreaterThan(before))
  })
})
