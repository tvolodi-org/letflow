// @vitest-environment jsdom
/** REQ-970 slice D (BP-MAINTENANCE-09, -10, -24, -28, -30): the pickers of the maintenance screens are the
 *  shared search-and-choose field; the lists of fixed words (the urgency, the type, the status, the choice of a
 *  work type) stay plain lists. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { noUuidOnScreen } from '@/test-utils/noUuidInDom'
import { API, CARDS, WITH_ALL, renderMaintenance, type ClientMock } from './maintenanceTestKit'
import { choose, openPicker, pickerInput, shownRows } from './maintenancePickerDriver'
import { maintenanceMessages } from '../maintenanceMessages'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-slice-d' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), getBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const client = clientMock as unknown as ClientMock

const USERS = [
  { id: 'u-1', username: 'ann', display_name: 'Ann Planner', email: 'a@x', status: 'active' },
  { id: 'u-2', username: 'bob', display_name: 'Bob Gone', email: 'b@x', status: 'inactive' },
  { id: 'u-3', username: 'cy', display_name: 'Cy Tech', email: 'c@x', status: 'active' },
]

const CLASSES = [
  { id: 'k-1', code: 'EQ-PUMP', name: 'Press equipment', active: true, plan_status: 'active', plan_resumed_on: null, work_types: [], created_at: '2026-11-01T09:00:00Z' },
  { id: 'k-2', code: 'EQ-VAN', name: 'Vans', active: true, plan_status: 'active', plan_resumed_on: null, work_types: [], created_at: '2026-11-01T09:00:00Z' },
]

interface ServerOptions {
  /** The server answers a page that is not the last one: the list the picker shows is partial. */
  partial?: boolean
  /** The tenant has no equipment at all: the list of the picker holds nothing to choose. */
  noCards?: boolean
}

/** A card the page of the list does not hold: the read of one card by its id answers it. */
const FAR_CARD = {
  record_id: 'c-9',
  entity_type: 'assets_card',
  field_values: { active: true, inventory_number: 'FA-9', name: 'Other press' },
  deleted: false,
  entity_def_version: '1',
  last_event_global_seq: 1,
}

function server(options: ServerOptions = {}) {
  // The cursor of a page that is not the last one: the picker says that its list is partial.
  const cursor = options.partial === true ? 'more' : null
  client.get.mockImplementation(async (path: string, params?: Record<string, unknown>) => {
    if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
    if (path === '/api/v1/identity/users') {
      // the search of the picker narrows the list on the server (the field promises a search by name or login)
      const search = typeof params?.search === 'string' ? (params.search as string).toLowerCase() : ''
      const items =
        search === ''
          ? USERS
          : USERS.filter((u) => u.username.toLowerCase().includes(search) || u.display_name.toLowerCase().includes(search))
      return { items, next_cursor: cursor }
    }
    if (path.startsWith(`${API}/classes`)) return { rows: CLASSES, next_cursor: cursor }
    return { rows: [], next_cursor: null }
  })
  client.post.mockImplementation(async (path: string, body: unknown) => {
    if (path === '/api/v1/entities/query') {
      // the server matches the field the query names (the number of the card and its name are two searches)
      const b = body as { entity_type: string; filters?: { field: string; op: string; value?: unknown }[] }
      if (b.entity_type !== 'assets_card') return { items: [], next_cursor: null }
      if (options.noCards === true) return { items: [], next_cursor: null }
      // the read of ONE card by its id (the equipment of the field, which the page of the list does not hold)
      const inFilter = (b.filters ?? []).find((f) => f.op === 'in')
      if (inFilter !== undefined) {
        const ids = (inFilter.value ?? []) as string[]
        return { items: [...CARDS, FAR_CARD].filter((c) => ids.includes(c.record_id)), next_cursor: null }
      }
      const contains = (b.filters ?? []).find((f) => f.op === 'contains')
      if (contains === undefined) return { items: CARDS, next_cursor: cursor }
      const term = String(contains.value ?? '').toLowerCase()
      const items = CARDS.filter((c) => String(c.field_values[contains.field] ?? '').toLowerCase().includes(term))
      return { items, next_cursor: cursor }
    }
    return { rows: [], next_cursor: null }
  })
}

/** The reads of the calendar: the orders of the period and the due dates of the plans. */
const plannedReads = (): string[] =>
  clientMock.get.mock.calls.map(([p]) => String(p)).filter((p) => p.startsWith(`${API}/orders?`))
const dueReads = (): string[] =>
  clientMock.get.mock.calls.map(([p]) => String(p)).filter((p) => p.startsWith(`${API}/plans/due`))

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  server()
})
afterEach(() => cleanup())

describe('the pickers of the maintenance screens (REQ-970 slice D)', () => {
  it('the equipment of the order form is the shared picker: it narrows by the number and by the name', async () => {
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    const input = await openPicker('order-equipment')
    await waitFor(() => expect(shownRows('order-equipment')).toEqual(['FA-1–Press machine', 'FA-2–Lathe']))
    // the search of the picker is in the field itself (the name)
    fireEvent.change(input, { target: { value: 'lathe' } })
    await waitFor(() => expect(shownRows('order-equipment')).toEqual(['FA-2–Lathe']))
    // and the number (the equipment is shown CODE - Title, the number is what people type)
    fireEvent.change(input, { target: { value: 'fa-1' } })
    await waitFor(() => expect(shownRows('order-equipment')).toEqual(['FA-1–Press machine']))
    // the term that matches nothing says so
    fireEvent.change(input, { target: { value: 'zzz' } })
    expect(await screen.findByTestId('order-equipment-no-match')).toBeInTheDocument()
  })

  it('the keyboard of the picker is the keyboard of the shared picker', async () => {
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    const input = await openPicker('order-equipment')
    await waitFor(() => expect(shownRows('order-equipment')).toHaveLength(2))
    // without a typed text and without a value no row is active: Enter changes nothing
    fireEvent.keyDown(input, { key: 'Enter' })
    expect(pickerInput('order-equipment').value).toBe('')
    // Escape closes the list first; the value is not dropped
    fireEvent.keyDown(input, { key: 'Escape' })
    expect(screen.queryByTestId('order-equipment-list')).toBeNull()
    // ArrowDown opens the list again, and once more it moves to the first row
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    await waitFor(() => expect(screen.getByTestId('order-equipment-list')).toBeInTheDocument())
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    // Enter picks the active row
    fireEvent.keyDown(input, { key: 'Enter' })
    await waitFor(() => expect(pickerInput('order-equipment').value).toBe('FA-1 – Press machine'))
  })

  it('the equipment of the request form shows the number and the name, never the id', async () => {
    const view = renderMaintenance('/admin/maintenance/requests/new', WITH_ALL)
    await choose('request-equipment', 'c-1')
    expect(pickerInput('request-equipment').value).toBe('FA-1 – Press machine')
    expect(noUuidOnScreen(view.container)).toBe(true)
  })

  it('the class of the calendar is the shared picker: the empty choice takes the filter away', async () => {
    renderMaintenance('/admin/maintenance/calendar', WITH_ALL)
    await openPicker('calendar-filter-class')
    await waitFor(() => expect(shownRows('calendar-filter-class')).toEqual(['All classes', 'Press equipment–EQ-PUMP', 'Vans–EQ-VAN']))
    // a class is chosen FIRST: the filter stands in the request of the calendar and the field names it
    await choose('calendar-filter-class', 'k-2')
    expect(pickerInput('calendar-filter-class').value).toBe('Vans – EQ-VAN')
    await waitFor(() => expect(plannedReads()[plannedReads().length - 1]).toContain('plan_id=k-2'))
    await waitFor(() => expect(dueReads()[dueReads().length - 1]).toContain('class_id=k-2'))
    // the empty choice empties the filter: the class leaves the request of the calendar and the field
    // reads the word of the empty choice
    await choose('calendar-filter-class', '')
    expect(pickerInput('calendar-filter-class').value).toBe('All classes')
    await waitFor(() => expect(plannedReads()[plannedReads().length - 1]).not.toContain('plan_id='))
    await waitFor(() => expect(dueReads()[dueReads().length - 1]).not.toContain('class_id='))
  })

  it('a list the server cut short is partial: the screen says so (the equipment)', async () => {
    server({ partial: true })
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    await openPicker('order-equipment')
    // the notice stands in the list of the picker, and the rows are still there
    expect(await screen.findByTestId('order-equipment-partial')).toBeInTheDocument()
    expect(shownRows('order-equipment')).toEqual(['FA-1–Press machine', 'FA-2–Lathe'])
  })

  it('a list the server cut short is partial: the screen says so (the classes)', async () => {
    server({ partial: true })
    renderMaintenance('/admin/maintenance/calendar', WITH_ALL)
    await openPicker('calendar-filter-class')
    expect(await screen.findByTestId('calendar-filter-class-partial')).toBeInTheDocument()
    expect(shownRows('calendar-filter-class')).toEqual(['All classes', 'Press equipment–EQ-PUMP', 'Vans–EQ-VAN'])
  })

  it('a list the server cut short is partial: the screen says so (the people)', async () => {
    server({ partial: true })
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    await openPicker('maintenance-assignee')
    expect(await screen.findByTestId('maintenance-assignee-partial')).toBeInTheDocument()
    expect(shownRows('maintenance-assignee')).toEqual(['Ann Planner–ann', 'Cy Tech–cy'])
  })

  it('a list that holds nothing to choose says so (the empty list, not the empty search)', async () => {
    server({ noCards: true })
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    await openPicker('order-equipment')
    // the line of the empty list stands under the field; it is not the line of a search that matched nothing
    expect(await screen.findByTestId('order-equipment-empty')).toHaveTextContent('There is nothing to choose yet.')
    expect(screen.queryByTestId('order-equipment-no-match')).toBeNull()
  })

  it('the person of the order form shows the display name first and the user name small', async () => {
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    await openPicker('maintenance-assignee')
    await waitFor(() => expect(shownRows('maintenance-assignee')).toEqual(['Ann Planner–ann', 'Cy Tech–cy']))
    // the inactive account is not offered
    expect(shownRows('maintenance-assignee')).not.toContain('Bob Gone–bob')
  })

  it('the equipment of the filter of the orders is named even when the page of the list does not hold it', async () => {
    renderMaintenance('/admin/maintenance/orders?card=c-9', WITH_ALL)
    // The card is not in the page of the list: the picker reads it by its id and names it (never an id).
    await waitFor(() => expect(pickerInput('orders-filter-equipment').value).toBe('FA-9 – Other press'))
  })

  it('the class list narrows by the name and by the code', async () => {
    renderMaintenance('/admin/maintenance/calendar', WITH_ALL)
    const input = await openPicker('calendar-filter-class')
    await waitFor(() =>
      expect(shownRows('calendar-filter-class')).toEqual(['All classes', 'Press equipment–EQ-PUMP', 'Vans–EQ-VAN']),
    )
    // the name of the class
    fireEvent.change(input, { target: { value: 'van' } })
    await waitFor(() => expect(shownRows('calendar-filter-class')).toEqual(['All classes', 'Vans–EQ-VAN']))
    // and its code
    fireEvent.change(input, { target: { value: 'eq-pump' } })
    await waitFor(() => expect(shownRows('calendar-filter-class')).toEqual(['All classes', 'Press equipment–EQ-PUMP']))
  })

  it('the search of the person is asked of the server, and the list it answers narrows', async () => {
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    const input = await openPicker('maintenance-assignee')
    await waitFor(() => expect(shownRows('maintenance-assignee')).toEqual(['Ann Planner–ann', 'Cy Tech–cy']))
    fireEvent.change(input, { target: { value: 'cy' } })
    await waitFor(() => expect(shownRows('maintenance-assignee')).toEqual(['Cy Tech–cy']))
    const asked = clientMock.get.mock.calls
      .filter(([p]) => String(p) === '/api/v1/identity/users')
      .map(([, params]) => (params as { search?: string } | undefined)?.search)
    expect(asked).toContain('cy')
  })

  it('the field of the person says what it searches: a name or a login (the person is an account)', async () => {
    renderMaintenance('/admin/maintenance/orders/new', WITH_ALL)
    // the word of the empty field is the screen's own (maintenanceMessages.ts::maintenance.orders.assigneeSearch)
    expect(pickerInput('maintenance-assignee').placeholder).toBe('Search by name or login')
    expect(maintenanceMessages.ru['maintenance.orders.assigneeSearch']).toBe('Поиск по имени или логину')
    expect(maintenanceMessages.kk['maintenance.orders.assigneeSearch']).toBe('Аты немесе логині бойынша іздеу')
  })
})
