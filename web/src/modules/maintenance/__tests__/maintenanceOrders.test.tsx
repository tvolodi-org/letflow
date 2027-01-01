// @vitest-environment jsdom
/** GH 4801 / REQ-899 (CMMS slice 1 part 7): the order form, the order list and the order page.
 *
 *  AC1 — the form from a request (read-only, `request_id` only) and direct (card, description, urgency), the
 *  assignee picker lists the active users only, a 409 request_not_new is shown as a sentence.
 *  AC2 — the five statuses in words, the status filter, work done / done by / closed by, Assign only for a
 *  MaintenanceOrderManage holder and only for an open or in-work order.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import type { MaintenanceOrder } from '../maintenance.api'
import { API, CARDS, READ_ONLY, WITH_ALL, WITH_MANAGE, bodiesOf, request, renderMaintenance, type ClientMock } from './maintenanceTestKit'
import { choose, openPicker, pickerInput, shownRows } from './maintenancePickerDriver'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-m' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), getBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const client = clientMock as unknown as ClientMock

/** The reads of the list of the orders (the path of the route and its query). */
const orderReads = (): string[] =>
  clientMock.get.mock.calls.map(([p]) => String(p)).filter((p) => p.startsWith(`${API}/orders`))

function order(over: Partial<MaintenanceOrder> = {}): MaintenanceOrder {
  return {
    id: 'o-1',
    number: 'WO-2026-000001',
    status: 'open',
    assignee_user_id: null,
    asset: { id: 'c-1', inventory_number: 'FA-1', name: 'Press machine' },
    request: { id: 'r-1', number: 'WR-2026-000001' },
    description: 'The press does not start.',
    urgency: 'normal',
    work_done: null,
    done_by: null,
    done_at: null,
    closed_by: null,
    closed_at: null,
    created_at: '2026-11-21T09:00:00Z',
    ...over,
  }
}

const USERS = [
  { id: 'u-1', username: 'ann', display_name: 'Ann Planner', email: 'a@x', status: 'active' },
  { id: 'u-2', username: 'bob', display_name: 'Bob Gone', email: 'b@x', status: 'inactive' },
  { id: 'u-3', username: 'cy', display_name: 'Cy Tech', email: 'c@x', status: 'active' },
]

/** A person the list of the screen does not hold: the page of the list holds the first 200 active accounts,
 *  and this one is beyond the page. The read of one person answers them all the same. */
const FAR_PERSON = { id: 'u-9', username: 'dee', display_name: 'Dee Retired', email: 'd@x', status: 'active' }

const CLASSES = [
  {
    id: 'cl-1',
    code: 'EQ-PUMP',
    name: 'Press equipment',
    active: true,
    plan_status: 'active',
    plan_resumed_on: null,
    work_types: [],
    created_at: '2026-11-01T09:00:00Z',
  },
]

interface Options {
  orders?: MaintenanceOrder[]
  createRefusal?: unknown
  usersFail?: boolean
  /** The equipment classes the server knows (the plan of an order names one of them). */
  classes?: typeof CLASSES
}

function server(options: Options = {}) {
  const orders = options.orders ?? [order()]
  client.get.mockImplementation(async (path: string, params?: Record<string, unknown>) => {
    if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
    if (path === '/api/v1/identity/users') {
      if (options.usersFail) throw { status: 403, details: {} }
      // the search of the picker narrows the list on the server (the search reaches the whole tenant, the
      // page of the list holds the first 200)
      const search = typeof params?.search === 'string' ? (params.search as string).toLowerCase() : ''
      const items =
        search === ''
          ? USERS
          : [...USERS, FAR_PERSON].filter(
              (u) => u.username.toLowerCase().includes(search) || u.display_name.toLowerCase().includes(search),
            )
      return { items, next_cursor: null }
    }
    // the read of ONE person (the person of the field, which the list does not hold)
    if (path.startsWith('/api/v1/identity/users/')) {
      const id = path.slice('/api/v1/identity/users/'.length)
      return [...USERS, FAR_PERSON].find((u) => u.id === id) ?? { status: 404, details: { reason: 'not_found' } }
    }
    if (path === `${API}/classes`) return { rows: options.classes ?? CLASSES, next_cursor: null }
    if (path.startsWith(`${API}/orders?`) || path === `${API}/orders`) return { rows: orders, next_cursor: null }
    const one = /\/orders\/([^/?]+)$/.exec(path)
    if (one) return orders.find((o) => o.id === one[1]) ?? { status: 404, details: {} }
    const req = /\/requests\/([^/?]+)$/.exec(path)
    if (req) return request({ id: req[1] })
    return { rows: [], next_cursor: null }
  })
  client.post.mockImplementation(async (path: string, body: unknown) => {
    if (path === '/api/v1/entities/query') return { items: CARDS, next_cursor: null }
    if (path === `${API}/orders`) {
      if (options.createRefusal) throw options.createRefusal
      return order({ id: 'o-new', number: 'WO-2026-000002', description: (body as { description?: string }).description ?? 'x' })
    }
    if (/\/orders\/[^/]+\/assign$/.test(path)) {
      // the server STORES the assignment: the list of the orders shows the person after the refresh, so the
      // cell of the list names the person the toast names.
      const userId = (body as { user_id: string }).user_id
      const id = path.split('/').at(-2)
      const target = orders.find((o) => o.id === id)
      if (target) target.assignee_user_id = userId
      return order({ id, status: 'in_work', assignee_user_id: userId })
    }
    return {}
  })
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  server()
})
afterEach(() => cleanup())

describe('AC1 the order form', () => {
  it('from a request it shows the card, description and urgency read-only and sends request_id only', async () => {
    renderMaintenance('/admin/maintenance/orders/new?request=r-1', WITH_ALL)
    expect(await screen.findByTestId('order-card-readonly')).toBeInTheDocument()
    await waitFor(() => expect((screen.getByLabelText('Equipment of the request') as HTMLInputElement).value).toContain('FA-1'))
    expect(screen.getByLabelText('Description of the request')).toHaveValue('The press does not start.')
    expect(screen.getByLabelText('Description of the request')).toHaveAttribute('readonly')
    expect(screen.getByLabelText('Urgency of the request')).toHaveValue('Normal')
    fireEvent.click(screen.getByTestId('order-save'))
    await waitFor(() => expect(bodiesOf(client, `${API}/orders`)).toHaveLength(1))
    const body = bodiesOf(client, `${API}/orders`)[0]!
    expect(Object.keys(body).sort()).toEqual(['idempotency_key', 'request_id'])
    expect(body['request_id']).toBe('r-1')
  })

  it('direct it sends asset_card_id, description and urgency, with the chosen assignee', async () => {
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    // the option of the form, not the one of the filter of the list beside it
    await choose('order-equipment', 'c-1')
    fireEvent.change(screen.getByTestId('order-description'), { target: { value: 'Belt is torn' } })
    fireEvent.change(screen.getByLabelText('Urgency'), { target: { value: 'urgent' } })
    await choose('maintenance-assignee', 'u-3')
    fireEvent.click(screen.getByTestId('order-save'))
    await waitFor(() => expect(bodiesOf(client, `${API}/orders`)).toHaveLength(1))
    const body = bodiesOf(client, `${API}/orders`)[0]!
    expect(Object.keys(body).sort()).toEqual(['assignee_user_id', 'asset_card_id', 'description', 'idempotency_key', 'urgency'].sort())
    expect(body).toMatchObject({ asset_card_id: 'c-1', description: 'Belt is torn', urgency: 'urgent', assignee_user_id: 'u-3' })
  })

  it('direct without a description sends nothing', async () => {
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    // the option of the form, not the one of the filter of the list beside it
    await choose('order-equipment', 'c-1')
    fireEvent.click(screen.getByTestId('order-save'))
    await waitFor(() => expect(screen.getByText('Describe the fault.')).toBeInTheDocument())
    expect(bodiesOf(client, `${API}/orders`)).toHaveLength(0)
  })

  it('the assignee picker lists only active users', async () => {
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    await openPicker('maintenance-assignee')
    await waitFor(() => expect(shownRows('maintenance-assignee')).toEqual(['Ann Planner–ann', 'Cy Tech–cy']))
  })

  it('a refused list of users says so and Save still works without an assignee', async () => {
    server({ usersFail: true })
    renderMaintenance('/admin/maintenance/orders/new?request=r-1', WITH_ALL)
    expect(await screen.findByTestId('maintenance-assignee-error')).toBeInTheDocument()
    await waitFor(() => expect(screen.getByTestId('order-save')).not.toBeDisabled())
    fireEvent.click(screen.getByTestId('order-save'))
    await waitFor(() => expect(bodiesOf(client, `${API}/orders`)).toHaveLength(1))
    expect(bodiesOf(client, `${API}/orders`)[0]).not.toHaveProperty('assignee_user_id')
  })

  it('a 409 request_not_new answer is shown as a sentence', async () => {
    server({ createRefusal: { status: 409, details: { reason: 'request_not_new' } } })
    renderMaintenance('/admin/maintenance/orders/new?request=r-1', WITH_ALL)
    await waitFor(() => expect(screen.getByTestId('order-save')).not.toBeDisabled())
    fireEvent.click(screen.getByTestId('order-save'))
    expect(await screen.findByTestId('order-form-error')).toHaveTextContent('The request is no longer new.')
    expect(screen.getByTestId('order-form-error')).not.toHaveTextContent('request_not_new')
  })

  it('the form needs MaintenanceOrderManage', async () => {
    renderMaintenance('/admin/maintenance/orders/new', READ_ONLY)
    await waitFor(() => expect(screen.queryByTestId('order-save')).not.toBeInTheDocument())
  })
})

describe('the form of a new order is the pane of the list of the orders', () => {
  it('the list stays on the screen while the form is open in its pane', async () => {
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    // the pane of the form is open beside the list of the orders
    expect(await screen.findByTestId('order-description')).toBeInTheDocument()
    expect(screen.getByTestId('registry')).toHaveAttribute('data-detail', 'open')
    // the list of the orders is on the screen and is not a page of its own
    expect(await screen.findByText('WO-2026-000001')).toBeInTheDocument()
  })

  it('the list stays mounted: the same list is on the screen when the form opens', async () => {
    renderMaintenance('/admin/maintenance/orders', WITH_ALL)
    const row = await screen.findByTestId('order-row-asset-o-1')
    fireEvent.click(screen.getByTestId('order-create'))
    expect(await screen.findByTestId('order-description')).toBeInTheDocument()
    // the same DOM node of a row of the list: the address of the form did not remount the list
    expect(screen.getByTestId('order-row-asset-o-1')).toBe(row)
  })

  it('an unsaved form keeps the Escape key: the pane does not close', async () => {
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    await screen.findByTestId('order-description')
    fireEvent.change(screen.getByTestId('order-description'), { target: { value: 'Belt is torn' } })
    fireEvent.keyDown(screen.getByTestId('registry'), { key: 'Escape' })
    // nothing the user wrote is dropped by a key he pressed to leave a field
    expect(screen.getByTestId('order-description')).toBeInTheDocument()
    expect((screen.getByTestId('order-description') as HTMLTextAreaElement).value).toBe('Belt is torn')
  })

  it('a form without an unsaved change closes its pane with the Escape key', async () => {
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    await screen.findByTestId('order-description')
    fireEvent.keyDown(screen.getByTestId('registry'), { key: 'Escape' })
    await waitFor(() => expect(screen.queryByTestId('order-description')).not.toBeInTheDocument())
  })

  it('a chosen equipment keeps the Escape key: the pane does not close', async () => {
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    await screen.findByTestId('order-description')
    await choose('order-equipment', 'c-1')
    fireEvent.keyDown(screen.getByTestId('registry'), { key: 'Escape' })
    // the equipment is a required field: the choice is not dropped by a key pressed to leave the field
    expect(pickerInput('order-equipment').value).toBe('FA-1 – Press machine')
  })

  it('a changed urgency keeps the Escape key: the pane does not close', async () => {
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    await screen.findByTestId('order-description')
    fireEvent.change(screen.getByLabelText('Urgency'), { target: { value: 'urgent' } })
    fireEvent.keyDown(screen.getByTestId('registry'), { key: 'Escape' })
    expect((screen.getByLabelText('Urgency') as HTMLSelectElement).value).toBe('urgent')
  })

  it('a form from a request holds nothing to change: the Escape key closes its pane', async () => {
    renderMaintenance('/admin/maintenance/orders/new?request=r-1', WITH_ALL)
    await screen.findByTestId('order-card-readonly')
    fireEvent.keyDown(screen.getByTestId('registry'), { key: 'Escape' })
    await waitFor(() => expect(screen.queryByTestId('order-card-readonly')).not.toBeInTheDocument())
  })

  it('the parameter of the form does not outlive it: the next new order is the direct one', async () => {
    renderMaintenance('/admin/maintenance/orders/new?request=r-1', WITH_ALL)
    await screen.findByTestId('order-card-readonly')
    // Cancel closes the pane of the list
    fireEvent.click(screen.getByTestId('order-cancel'))
    await waitFor(() => expect(screen.queryByTestId('order-card-readonly')).not.toBeInTheDocument())
    // the header of the list opens the DIRECT form: the request of the other form is not bound any more
    fireEvent.click(screen.getByTestId('order-create'))
    await screen.findByTestId('order-description')
    expect(screen.queryByTestId('order-card-readonly')).toBeNull()
  })
})

describe('AC2 the list and the page', () => {
  it('the list shows the five statuses in words', async () => {
    const statuses = ['open', 'in_work', 'done', 'closed', 'cancelled']
    server({ orders: statuses.map((s, i) => order({ id: `o-${i}`, number: `WO-${i}`, status: s })) })
    renderMaintenance('/admin/maintenance/orders', WITH_ALL)
    for (const [i, word] of ['Open', 'In work', 'Done', 'Closed', 'Cancelled'].entries()) {
      expect(await screen.findByTestId(`order-row-status-o-${i}`)).toHaveTextContent(word)
    }
  })

  it('the status filter sends status=in_work', async () => {
    renderMaintenance('/admin/maintenance/orders', WITH_ALL)
    await screen.findByText('WO-2026-000001')
    fireEvent.change(screen.getByLabelText('Status'), { target: { value: 'in_work' } })
    await waitFor(() =>
      expect(clientMock.get.mock.calls.some(([p]) => String(p).includes(`${API}/orders?status=in_work`))).toBe(true),
    )
  })

  it('the equipment filter of the list names the chosen card and sends it to the server', async () => {
    renderMaintenance('/admin/maintenance/orders', WITH_ALL)
    await screen.findByText('WO-2026-000001')
    await openPicker('orders-filter-equipment')
    // the empty choice stands first, then the equipment as the picker shows it: the number first
    await waitFor(() =>
      expect(shownRows('orders-filter-equipment')).toEqual(['All', 'FA-1–Press machine', 'FA-2–Lathe']),
    )
    await choose('orders-filter-equipment', 'c-1')
    expect(pickerInput('orders-filter-equipment').value).toBe('FA-1 – Press machine')
    await waitFor(() => expect(orderReads().some((p) => p.includes('asset_card_id=c-1'))).toBe(true))
    // the empty choice takes the filter away: the list is asked for without it
    await choose('orders-filter-equipment', '')
    expect(pickerInput('orders-filter-equipment').value).toBe('All')
    await waitFor(() => expect(orderReads()[orderReads().length - 1]).toBe(`${API}/orders`))
  })

  it('the page shows work done, done by and closed by when the server sends them', async () => {
    server({
      orders: [
        order({
          status: 'closed',
          assignee_user_id: 'u-3',
          work_done: 'Replaced the belt.',
          done_by: 'u-3',
          done_at: '2026-11-22T10:00:00Z',
          closed_by: 'u-1',
          closed_at: '2026-11-23T10:00:00Z',
        }),
      ],
    })
    renderMaintenance('/admin/maintenance/orders/o-1', WITH_ALL)
    const detail = await screen.findByTestId('maintenance-order-detail')
    expect(within(detail).getByTestId('order-work-done')).toHaveTextContent('Replaced the belt.')
    await waitFor(() => expect(within(detail).getByTestId('order-done-by')).toHaveTextContent('Cy Tech'))
    expect(within(detail).getByTestId('order-closed-by')).toHaveTextContent('Ann Planner')
    expect(within(detail).getByTestId('order-request')).toHaveTextContent('WR-2026-000001')
  })

  it('an open order has no work done block', async () => {
    renderMaintenance('/admin/maintenance/orders/o-1', WITH_ALL)
    const detail = await screen.findByTestId('maintenance-order-detail')
    expect(within(detail).queryByTestId('order-work-done')).not.toBeInTheDocument()
    expect(within(detail).queryByTestId('order-closed-by')).not.toBeInTheDocument()
  })

  it('Assign shows for a manager on an open order and Reassign on an assigned one in work', async () => {
    renderMaintenance('/admin/maintenance/orders/o-1', WITH_MANAGE)
    expect(await screen.findByTestId('order-assign')).toHaveTextContent('Assign')
    cleanup()
    server({ orders: [order({ status: 'in_work', assignee_user_id: 'u-3' })] })
    renderMaintenance('/admin/maintenance/orders/o-1', WITH_MANAGE)
    expect(await screen.findByTestId('order-assign')).toHaveTextContent('Reassign')
  })

  it.each(['done', 'closed', 'cancelled'])('no Assign on a %s order', async (status) => {
    server({ orders: [order({ status })] })
    renderMaintenance('/admin/maintenance/orders/o-1', WITH_MANAGE)
    await screen.findByTestId('maintenance-order-detail')
    expect(screen.queryByTestId('order-assign')).not.toBeInTheDocument()
  })

  it('no Assign for a reader without MaintenanceOrderManage', async () => {
    renderMaintenance('/admin/maintenance/orders/o-1', READ_ONLY)
    await screen.findByTestId('maintenance-order-detail')
    expect(screen.queryByTestId('order-assign')).not.toBeInTheDocument()
    expect(screen.queryByTestId('order-create')).not.toBeInTheDocument()
  })

  it('Assign sends POST /orders/:id/assign with the chosen user', async () => {
    renderMaintenance('/admin/maintenance/orders/o-1', WITH_MANAGE)
    fireEvent.click(await screen.findByTestId('order-assign'))
    const dialog = await screen.findByTestId('assign-dialog')
    await choose('maintenance-assignee', 'u-3')
    fireEvent.click(within(dialog).getByRole('button', { name: 'Assign' }))
    await waitFor(() => expect(bodiesOf(client, `${API}/orders/o-1/assign`)).toEqual([{ user_id: 'u-3' }]))
  })

  it('the person of the assign dialog is named even when the list of the screen does not hold them', async () => {
    server({ orders: [order({ assignee_user_id: 'u-9' })] })
    renderMaintenance('/admin/maintenance/orders/o-1', WITH_MANAGE)
    fireEvent.click(await screen.findByTestId('order-assign'))
    const dialog = await screen.findByTestId('assign-dialog')
    // The person of the order is not in the list of the screen (the page of the list holds the first 200):
    // the field reads them by their id and names them, never shows an id. The field has the focus, so the
    // value stays visible in grey until the person types (the design of the pick).
    const field = within(dialog).getByTestId('maintenance-assignee-input')
    await waitFor(() => expect(field).toHaveAttribute('placeholder', 'Dee Retired – dee'))
    // and the value of the field is the name of the person
    fireEvent.blur(field)
    expect(field).toHaveValue('Dee Retired – dee')
    // the cell of the list names the same person
    await waitFor(() => expect(screen.getByTestId('order-row-asset-o-1').closest('tr')).toHaveTextContent('Dee Retired'))
  })

  it('a person found by a search is named in the cell and in the toast of the assignment', async () => {
    renderMaintenance('/admin/maintenance/orders/o-1', WITH_MANAGE)
    fireEvent.click(await screen.findByTestId('order-assign'))
    const dialog = await screen.findByTestId('assign-dialog')
    // the search of the picker asks the server, and the person it finds is not in the list of the screen
    const input = await openPicker('maintenance-assignee')
    fireEvent.change(input, { target: { value: 'dee' } })
    await choose('maintenance-assignee', 'u-9')
    fireEvent.click(within(dialog).getByRole('button', { name: 'Assign' }))
    // the toast names the person, not the word of an unknown one. The store of the toasts is module-level (it
    // survives between the cases of the file), so the assertion waits for the text of the container.
    await waitFor(() => expect(screen.getByTestId('toast-container')).toHaveTextContent('Dee Retired'))
    // and the cell of the list names the same person
    await waitFor(() => expect(screen.getByTestId('order-row-asset-o-1').closest('tr')).toHaveTextContent('Dee Retired'))
  })

  it('the person of the assign dialog is required: the field has no cross and carries the mark', async () => {
    renderMaintenance('/admin/maintenance/orders/o-1', WITH_MANAGE)
    fireEvent.click(await screen.findByTestId('order-assign'))
    const dialog = await screen.findByTestId('assign-dialog')
    await choose('maintenance-assignee', 'u-3')
    // a required field has no cross: another value replaces the old one
    expect(within(dialog).queryByTestId('maintenance-assignee-clear')).toBeNull()
    // the mark of a required field stands on the label and in the tree of the screen reader
    expect(within(dialog).getByTestId('maintenance-assignee-input')).toHaveAttribute('aria-required', 'true')
  })

  it('the person of the form of a new order is optional: the field carries a cross', async () => {
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    await choose('maintenance-assignee', 'u-3')
    expect(screen.getByTestId('maintenance-assignee-clear')).toBeInTheDocument()
    expect(screen.getByTestId('maintenance-assignee-input')).not.toHaveAttribute('aria-required')
  })

  it('Assign without a person sends nothing', async () => {
    renderMaintenance('/admin/maintenance/orders/o-1', WITH_MANAGE)
    fireEvent.click(await screen.findByTestId('order-assign'))
    const dialog = await screen.findByTestId('assign-dialog')
    fireEvent.click(within(dialog).getByRole('button', { name: 'Assign' }))
    expect(await within(dialog).findByText('Choose a person.')).toBeInTheDocument()
    expect(bodiesOf(client, `${API}/orders/o-1/assign`)).toHaveLength(0)
  })

  it('Make work order of a request opens the form of the order for that request', async () => {
    renderMaintenance('/admin/maintenance/requests/r-1', WITH_MANAGE)
    fireEvent.click(await screen.findByTestId('request-make-order'))
    expect(await screen.findByTestId('order-card-readonly')).toBeInTheDocument()
  })
})

describe('AC3 the columns of the list of the orders (M-6)', () => {
  it('the type filter sends type=preventive and the URL keeps it', async () => {
    renderMaintenance('/admin/maintenance/orders', WITH_ALL)
    await screen.findByText('WO-2026-000001')
    fireEvent.change(screen.getByLabelText('Type'), { target: { value: 'preventive' } })
    await waitFor(() =>
      expect(clientMock.get.mock.calls.some(([p]) => String(p).includes(`${API}/orders?type=preventive`))).toBe(true),
    )
    // the filter stays in the URL: the select still shows it after the list was read again
    expect((screen.getByLabelText('Type') as HTMLSelectElement).value).toBe('preventive')
  })

  it('a preventive row shows its planned date and the word Preventive', async () => {
    server({
      orders: [order({ id: 'o-9', type: 'preventive', planned_date: '2026-12-05', plan_id: 'cl-1' })],
    })
    renderMaintenance('/admin/maintenance/orders', WITH_ALL)
    expect(await screen.findByTestId('order-row-type-o-9')).toHaveTextContent('Preventive')
    expect(screen.getByTestId('order-row-planned-o-9')).toHaveTextContent('2026-12-05')
  })

  it('an order with no planned date shows a dash', async () => {
    server({ orders: [order({ id: 'o-8', type: 'corrective' })] })
    renderMaintenance('/admin/maintenance/orders', WITH_ALL)
    const planned = await screen.findByTestId('order-row-planned-o-8')
    expect(planned.textContent).toBe('-')
    expect(screen.getByTestId('order-row-type-o-8')).toHaveTextContent('Corrective')
  })

  it('the class column names the class whose plan made the order', async () => {
    server({
      orders: [order({ id: 'o-9', type: 'preventive', planned_date: '2026-12-05', plan_id: 'cl-1' })],
    })
    renderMaintenance('/admin/maintenance/orders', WITH_ALL)
    expect(await screen.findByTestId('order-row-class-o-9')).toHaveTextContent('EQ-PUMP')
  })

  it('an order no plan made shows a dash in the class column', async () => {
    server({ orders: [order({ id: 'o-8', type: 'corrective' })] })
    renderMaintenance('/admin/maintenance/orders', WITH_ALL)
    const cell = await screen.findByTestId('order-row-class-o-8')
    expect(cell.textContent).toBe('-')
  })
})
