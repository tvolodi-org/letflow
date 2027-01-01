// @vitest-environment jsdom
/** L1–L3 — GH 3607 / REQ-671: the links screen. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import type { AccessState } from '@/auth/access/types'
import { fakeServer, queryBodies, rec, renderLocations, writeCalls } from './locationsTestKit'
import { choose, optionIds } from './locationsPickerDriver'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-loc' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const DATA = {
  org_unit: [
    rec('u-1', 'org_unit', { code: 'U1', name: 'Unit one' }),
    rec('u-2', 'org_unit', { code: 'U2', name: 'Unit two', parent: 'u-1' }),
  ],
  location_node: [
    rec('l-1', 'location_node', { code: 'L1', name: 'Loc one', address: 'A-1' }),
    rec('l-2', 'location_node', { code: 'L2', name: 'Loc two' }),
    rec('l-3', 'location_node', { code: 'L3', name: 'Loc three', active: false }),
  ],
  location_org_unit_link: [
    rec('k-1', 'location_org_unit_link', { org_unit_id: 'u-1', location_id: 'l-1' }),
    rec('k-2', 'location_org_unit_link', { org_unit_id: 'u-2', location_id: 'l-1' }),
  ],
}
const BASE = '/api/v1/modules/locations'

beforeEach(() => {
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
})
afterEach(() => cleanup())

/** The table row that holds a text (DataTable rows carry no test id). */
function rowWith(text: string): HTMLElement {
  const row = screen.getAllByText(text).map((e) => e.closest('tr')).find(Boolean)
  if (!row) throw new Error(`no row with ${text}`)
  return row
}

async function openPage() {
  fakeServer(clientMock, DATA)
  renderLocations('/admin/locations/links')
  await screen.findByText('Unit one')
}

/** The list row of an end (the left pane): a click selects it. */
function pick(text: string) {
  fireEvent.click(rowWith(text))
}

describe('L1 by unit', () => {
  it('lists the locations of the chosen unit, querying by org_unit_id', async () => {
    await openPage()
    expect(queryBodies(clientMock, 'location_org_unit_link')).toHaveLength(0)
    pick('Unit one')
    await screen.findAllByText('Loc one')
    const row = rowWith('Loc one')
    expect(within(row).getByText('Loc one')).toBeInTheDocument()
    expect(within(row).getByText('A-1')).toBeInTheDocument()
    const filters = queryBodies(clientMock, 'location_org_unit_link')[0]['filters'] as { field: string; value: unknown }[]
    expect(filters).toContainEqual({ field: 'org_unit_id', op: 'eq', value: 'u-1' })
  })
})

describe('L2 by location', () => {
  it('lists the units of the chosen location, querying by location_id', async () => {
    await openPage()
    fireEvent.click(screen.getByRole('tab', { name: 'By storage place' }))
    await screen.findByText('Loc two')
    pick('Loc one')
    await screen.findByTestId('links-panel')
    await waitFor(() => expect(queryBodies(clientMock, 'location_org_unit_link').length).toBeGreaterThan(0))
    expect(await within(screen.getByTestId('links-panel')).findByText('Unit two')).toBeInTheDocument()
    const filters = queryBodies(clientMock, 'location_org_unit_link')[0]['filters'] as { field: string; value: unknown }[]
    expect(filters).toContainEqual({ field: 'location_id', op: 'eq', value: 'l-1' })
  })
})

describe('L3 link and unlink', () => {
  it('posts both keys and the idempotency key and nothing else; offers only active, unlinked ends', async () => {
    await openPage()
    pick('Unit one')
    await screen.findAllByText('Loc one')
    // the end of the link is the shared search-and-choose picker: l-1 is linked already and l-3 is retired
    expect(await optionIds('add')).toEqual(['l-2'])
    await choose('add', 'l-2')
    expect(screen.getByLabelText('Storage place to link')).toHaveValue('Loc two – L2')
    fireEvent.click(screen.getByTestId('link-add'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(1))
    expect(writeCalls(clientMock)[0].path).toBe(`${BASE}/links`)
    expect(Object.keys(writeCalls(clientMock)[0].body).sort()).toEqual(['idempotency_key', 'location_id', 'org_unit_id'])
    expect(writeCalls(clientMock)[0].body).toMatchObject({ org_unit_id: 'u-1', location_id: 'l-2' })

    fireEvent.click(within(within(screen.getByTestId('links-panel')).getByText('Loc one').closest('tr') as HTMLElement).getByRole('button', { name: 'Unlink' }))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(2))
    expect(writeCalls(clientMock)[1].path).toBe(`${BASE}/links/retire`)
    expect(Object.keys(writeCalls(clientMock)[1].body).sort()).toEqual(['idempotency_key', 'location_id', 'org_unit_id'])
    expect(writeCalls(clientMock)[1].body).toMatchObject({ org_unit_id: 'u-1', location_id: 'l-1' })
  })
})

describe('L4 selection, list and the dirty-form guard', () => {
  it('keeps the list mounted, keys the panel by the selection and guards a half-chosen link', async () => {
    await openPage()
    expect(screen.queryByTestId('links-panel')).toBeNull()
    pick('Unit one')
    await screen.findAllByText('Loc one')
    await choose('add', 'l-2')
    // a switch while the choice is unsaved asks first; Cancel keeps the record and the choice
    pick('Unit two')
    expect(await screen.findByTestId('links-discard')).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: 'Cancel' }))
    expect(screen.getByLabelText('Storage place to link')).toHaveValue('Loc two – L2')
    // Leave drops the choice and opens the next record with a fresh form
    pick('Unit two')
    fireEvent.click(await screen.findByRole('button', { name: 'Leave' }))
    await waitFor(() => expect(screen.getByLabelText('Storage place to link')).toHaveValue(''))
    expect(screen.getByText('Unit one')).toBeInTheDocument()
  })
})

describe('L5 the departments and the places come first (REQ-959)', () => {
  const both: AccessState = {
    status: 'ready',
    info: { roles: [], platform_tenant: false, permissions: ['LocationsWrite', 'OrgStructureWrite'] },
  }

  it('says so with two links when there is no org unit, for a person who may create both', async () => {
    fakeServer(clientMock, { org_unit: [], location_node: DATA.location_node, location_org_unit_link: [] })
    renderLocations('/admin/locations/links', both)
    const box = await screen.findByTestId('links-prerequisite')
    expect(within(box).getByText('The departments and the storage places come first.')).toBeInTheDocument()
    expect(within(box).getByRole('link', { name: 'Create a department' })).toHaveAttribute('href', '/admin/org/units')
    expect(within(box).getByRole('link', { name: 'Create a storage place' })).toHaveAttribute('href', '/admin/locations')
    // the tools row (the mode tabs) stays drawn
    expect(screen.getAllByRole('tab').length).toBe(2)
  })

  it('says so when there is no place, and draws only the link the person may follow', async () => {
    fakeServer(clientMock, { org_unit: DATA.org_unit, location_node: [], location_org_unit_link: [] })
    renderLocations('/admin/locations/links') // LocationsWrite only
    const box = await screen.findByTestId('links-prerequisite')
    expect(within(box).getByText('The departments and the storage places come first.')).toBeInTheDocument() // the text never changes with the role
    expect(within(box).queryByRole('link', { name: 'Create a department' })).toBeNull()
    expect(within(box).getByRole('link', { name: 'Create a storage place' })).toBeInTheDocument()
  })

  it('draws one empty state only: the right pane keeps its choose hint out of the prerequisite state', async () => {
    fakeServer(clientMock, { org_unit: [], location_node: DATA.location_node, location_org_unit_link: [] })
    renderLocations('/admin/locations/links', both)
    await screen.findByTestId('links-prerequisite')
    expect(screen.queryByText('Choose a location to see its org units.')).toBeNull()
    expect(screen.queryByText('Choose an org unit to see its locations.')).toBeNull()
  })

  it('keeps the list when the only places are retired: the pane lists them, so the list is not empty', async () => {
    fakeServer(clientMock, {
      org_unit: DATA.org_unit,
      location_node: [rec('l-3', 'location_node', { code: 'L3', name: 'Loc three', active: false })],
      location_org_unit_link: [],
    })
    renderLocations('/admin/locations/links', both)
    await screen.findByText('Unit one')
    expect(screen.queryByTestId('links-prerequisite')).toBeNull()
  })

  it('draws no prerequisite state when both lists hold a record', async () => {
    await openPage()
    expect(screen.queryByTestId('links-prerequisite')).toBeNull()
  })
})
