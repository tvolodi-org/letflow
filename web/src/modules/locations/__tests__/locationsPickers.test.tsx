// @vitest-environment jsdom
/** REQ-969: what the pickers of the Locations screens show, search and store with the shared
 *  search-and-choose picker of REQ-964 (the parent of a new place, the target of a move and the end of
 *  a link, drawn through LocationsShell::LocationsPickerField). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { noUuidOnScreen } from '@/test-utils/noUuidInDom'
import { choose, openPicker, optionIds, parentsLines, pickerInput, shownRows } from './locationsPickerDriver'
import { fakeServer, rec, renderLocations, writeCalls } from './locationsTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-loc' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const id = (n: number) => `0f4c2a10-1111-4222-8333-${String(n).padStart(12, '0')}`
const WH = id(1)
const ZONE = id(2)
const BIN = id(3)
const OLD = id(4)
const HO = id(5)
const IT = id(6)

const DATA = {
  location_node: [
    rec(WH, 'location_node', { code: 'WH', name: 'Cold store' }),
    rec(ZONE, 'location_node', { code: 'Z-A', name: 'Zone A', parent_id: WH }),
    rec(BIN, 'location_node', { code: 'B-01', name: 'Rack 7', parent_id: ZONE }),
    rec(OLD, 'location_node', { code: 'OLD', name: 'Old yard', active: false }),
  ],
  org_unit: [
    rec(HO, 'org_unit', { code: 'HO', name: 'Head office' }),
    rec(IT, 'org_unit', { code: 'IT', name: 'IT department', parent: HO }),
  ],
  location_org_unit_link: [],
}

beforeEach(() => {
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
})
afterEach(() => cleanup())

/** The tree screen with the create form open (the parent picker is a field of it). */
async function openCreateForm() {
  fakeServer(clientMock, DATA)
  const result = renderLocations('/admin/locations')
  await screen.findByTitle('WH')
  fireEvent.click(screen.getByTestId('loc-create'))
  return result
}

describe('the display of each kind, and no id on the screen', () => {
  it('a place is shown with the name first and the code small, with its parents on the second line', async () => {
    const { container } = await openCreateForm()
    await openPicker('parent_id')
    // the empty choice stands first in the list; a place shows its name first and its code small
    expect(shownRows('parent_id')).toEqual(['No parent (root)', 'Cold store–WH', 'Zone A–Z-A', 'Rack 7–B-01'])
    // the parents of a place in a tree stand on the second line of its row, never inside its name
    expect(parentsLines('parent_id')).toEqual(['', '', 'Cold store', 'Cold store / Zone A'])
    expect(noUuidOnScreen(container)).toBe(true)
    await choose('parent_id', BIN)
    expect(pickerInput('parent_id')).toHaveValue('Rack 7 – B-01')
    expect(noUuidOnScreen(container)).toBe(true)
  })

  it('a department is shown CODE - Title, with its parents on the second line', async () => {
    fakeServer(clientMock, DATA)
    renderLocations('/admin/locations/links')
    await screen.findByText('Head office')
    // the mode by location: the other end of the link is a department
    fireEvent.click(screen.getByRole('tab', { name: 'By storage place' }))
    await screen.findByText('Cold store')
    const row = screen.getAllByText('Cold store').map((e) => e.closest('tr')).find(Boolean) as HTMLElement
    fireEvent.click(row)
    await screen.findByTestId('links-panel')
    await openPicker('add')
    expect(shownRows('add')).toEqual(['HO–Head office', 'IT–IT department'])
    expect(parentsLines('add')).toEqual(['', 'Head office'])
    await choose('add', IT)
    expect(pickerInput('add')).toHaveValue('IT – IT department')
  })
})

describe('the search of the field itself', () => {
  it('narrows by the name, by the code and by the name of a parent', async () => {
    await openCreateForm()
    const input = await openPicker('parent_id')
    // the empty choice stays in the list; the rows that match the term stand after it
    fireEvent.change(input, { target: { value: 'rack' } })
    expect(shownRows('parent_id')).toEqual(['No parent (root)', 'Rack 7–B-01'])
    fireEvent.change(input, { target: { value: 'z-a' } })
    expect(shownRows('parent_id')).toEqual(['No parent (root)', 'Zone A–Z-A'])
    // the name of a parent is searched too: the rack stays when its parent is named
    fireEvent.change(input, { target: { value: 'cold store' } })
    expect(shownRows('parent_id')).toEqual(['No parent (root)', 'Cold store–WH', 'Zone A–Z-A', 'Rack 7–B-01'])
  })
})

describe('the empty choice keeps its meaning and its word', () => {
  it('the parent of a new place offers "No parent (root)" and a create without a parent sends no parent_id', async () => {
    await openCreateForm()
    expect(await optionIds('parent_id')).toEqual(['', WH, ZONE, BIN])
    await choose('parent_id', WH)
    expect(pickerInput('parent_id')).toHaveValue('Cold store – WH')
    await choose('parent_id', '')
    expect(pickerInput('parent_id')).toHaveValue('No parent (root)')
    fireEvent.change(screen.getByLabelText(/^Code/), { target: { value: 'N1' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'New' } })
    fireEvent.change(screen.getByLabelText(/^Kind/), { target: { value: 'zone' } })
    fireEvent.click(screen.getByTestId('loc-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(1))
    expect(writeCalls(clientMock)[0].body).not.toHaveProperty('parent_id')
  })

  it('the target of a move offers the top, and the top sends parent_id: null', async () => {
    fakeServer(clientMock, DATA)
    renderLocations('/admin/locations')
    await screen.findByTitle('WH')
    fireEvent.click(screen.getByTitle('Z-A'))
    fireEvent.click(screen.getByRole('button', { name: 'Move' }))
    await screen.findByTestId('loc-move')
    // the place itself and its descendants are not offered; the list stays flat (no parents line)
    expect((await optionIds('move_to')).sort()).toEqual(['', WH])
    await openPicker('move_to')
    expect(parentsLines('move_to')).toEqual(['', ''])
    await choose('move_to', '')
    fireEvent.click(screen.getByTestId('loc-move-confirm'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(1))
    expect(writeCalls(clientMock)[0].body['parent_id']).toBeNull()
  })
})

describe('the empty list says so', () => {
  it('the parent picker of a tenant without places says that there is nothing to choose', async () => {
    fakeServer(clientMock, { ...DATA, location_node: [] })
    renderLocations('/admin/locations')
    const create = await screen.findByTestId('loc-create')
    fireEvent.click(create)
    const state = await screen.findByTestId('loc-field-parent_id-empty')
    expect(state).toHaveTextContent('No storage places yet')
  })
})

describe('the keyboard of the shared picker', () => {
  it('ArrowDown opens the list, Enter picks the match, Escape closes the list first', async () => {
    await openCreateForm()
    const input = await screen.findByTestId<HTMLInputElement>('loc-field-parent_id-input')
    const list = () => screen.queryByTestId('loc-field-parent_id-list')
    expect(list()).not.toBeInTheDocument()
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    expect(list()).toBeInTheDocument()
    fireEvent.change(input, { target: { value: 'rack' } })
    fireEvent.keyDown(input, { key: 'Enter' })
    expect(input).toHaveValue('Rack 7 – B-01')
    expect(list()).not.toBeInTheDocument()
    // the list opens again and the Escape closes it; the chosen value stays visible in grey
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    expect(list()).toBeInTheDocument()
    fireEvent.keyDown(input, { key: 'Escape' })
    expect(list()).not.toBeInTheDocument()
    expect(input).toHaveAttribute('placeholder', 'Rack 7 – B-01')
    // the second Escape (the list is closed) leaves the field, and the value stands
    fireEvent.keyDown(input, { key: 'Escape' })
    expect(input).toHaveValue('Rack 7 – B-01')
  })
})
