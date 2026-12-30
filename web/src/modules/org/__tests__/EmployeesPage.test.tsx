// @vitest-environment jsdom
/** L1, L2, W2-W6, E1-E3 — GH 3608 / REQ-670, style S2: the employees screen (record in the detail panel, transfer in a dialog). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { fakeServer, problem, queryBodies, rec, renderOrg, searchText, typeSearch, withAllAtoms, withBothAtoms, withEmployeesAtom, writeCalls } from './orgTestKit'
import { orgMessages } from '../orgMessages'
import { choose, openPicker, optionIds, pickerInput } from './orgPickerDriver'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-org' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const unit = (id: string, code: string) => rec(id, 'org_unit', { code, name: `Unit ${code}`, legal_entity_id: 'le-1', site_id: 's-1' })
const pos = (id: string, code: string, unitId: string, active = true) =>
  rec(id, 'org_position', { code, name: `Pos ${code}`, org_unit_id: unitId, active })
const emp = (id: string, code: string, unitId: string, extra: Record<string, unknown> = {}) =>
  rec(id, 'org_employee', { code, full_name: `Emp ${code}`, org_unit_id: unitId, ...extra })
const DATA = {
  org_unit: [unit('u-1', 'U1'), unit('u-2', 'U2')],
  org_position: [pos('p-1', 'P1', 'u-1'), pos('p-2', 'P2', 'u-2'), pos('p-3', 'P3', 'u-1', false)],
  org_employee: [
    emp('e-1', 'E1', 'u-1', { position_id: 'p-1', user_id: 'usr-1' }),
    emp('e-2', 'E2', 'u-2'),
    emp('e-3', 'E3', 'u-1', { active: false }),
  ],
}
const USERS = [
  { id: 'usr-1', display_name: 'Ann', email: 'ann@x.kz' },
  { id: 'usr-2', display_name: 'Bob', email: 'bob@x.kz' },
]
const PATH = '/admin/org/employees'
const pick = (name: string) => fireEvent.click(within(screen.getByRole('tree')).getByText(name))
const row = (code: string) => screen.getByText(`Emp ${code}`).closest('.lf-tree__row') as HTMLElement

/** The empty state whose text names the given words: the pickers draw them one by one, as their own
 *  lists come (a picker waits for its list before it says that a record is missing). */
const emptyWith = async (words: string): Promise<HTMLElement> => {
  await waitFor(() =>
    expect(screen.getAllByTestId(/^org-field-.*-empty$/).some((e) => e.textContent?.includes(words))).toBe(true),
  )
  return screen.getAllByTestId(/^org-field-.*-empty$/).find((e) => e.textContent?.includes(words)) as HTMLElement
}

/** Waits until the users list of the form has been asked for and has answered, then lets the query
 *  notify the screen: a list that is still pending draws no empty state, with or without a gate. */
const settledUsers = async (): Promise<void> => {
  await waitFor(() =>
    expect(clientMock.get).toHaveBeenCalledWith('/api/v1/identity/users', expect.anything()),
  )
  await act(async () => {
    await Promise.allSettled(clientMock.get.mock.results.map((r) => r.value))
    await new Promise((resolve) => setTimeout(resolve, 20))
  })
}

/** The hint of a field: the element the control names with aria-describedby. */
const hintOf = (control: HTMLElement): HTMLElement | null => {
  const id = control.getAttribute('aria-describedby')
  return id === null ? null : document.getElementById(id)
}

beforeEach(() => {
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  clientMock.get.mockReset()
  clientMock.get.mockResolvedValue({ items: USERS, next_cursor: null })
})
afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
})

describe('L1 L2 list and unit filter', () => {
  it('lists employees with unit and personnel number; the panel shows position and user link', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Emp E1')
    expect(queryBodies(clientMock, 'org_employee').length).toBeGreaterThan(0)
    expect(within(row('E1')).getByText('Unit U1')).toBeInTheDocument()
    expect(within(row('E1')).getByText('E1')).toBeInTheDocument()
    expect(screen.queryByText('Emp E3')).not.toBeInTheDocument()
    expect(clientMock.get).not.toHaveBeenCalled()
    pick('Emp E1')
    expect(screen.getByTestId('detail-header')).toHaveTextContent('Unit U1 / Pos P1')
    expect(screen.getByLabelText(/^Position/)).toHaveValue('Pos P1')
  })

  it('filters by unit on the server', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Emp E2')
    await choose('unit_filter', 'u-2')
    await waitFor(() => expect(screen.queryByText('Emp E1')).not.toBeInTheDocument())
    expect(await screen.findByText('Emp E2')).toBeInTheDocument()
    const last = queryBodies(clientMock, 'org_employee').at(-1) as { filters: unknown[] }
    expect(last.filters).toContainEqual({ field: 'org_unit_id', op: 'eq', value: 'u-2' })
  })
})

describe('F10 search over the loaded rows', () => {
  it('typing filters the list and the count', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Emp E1')
    expect(screen.getByTestId('org-count')).toHaveTextContent('2 records')
    typeSearch('E2')
    expect(screen.queryByText('Emp E1')).not.toBeInTheDocument()
    expect(screen.getByText('Emp E2')).toBeInTheDocument()
    expect(screen.getByTestId('org-count')).toHaveTextContent('1 record')
    // the search never calls the server: the rows are already in the browser
    expect(queryBodies(clientMock, 'org_employee').length).toBe(1)
  })

  it('the clear button of the field empties the text and restores the list', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Emp E1')
    // no clear button while the field is empty
    expect(screen.queryByTestId('org-search-clear')).not.toBeInTheDocument()
    typeSearch('E2')
    expect(screen.getByTestId('org-search-clear')).toBeInTheDocument()
    expect(screen.queryByText('Emp E1')).not.toBeInTheDocument()
    fireEvent.click(screen.getByTestId('org-search-clear'))
    expect(searchText()).toBe('')
    expect(await screen.findByText('Emp E1')).toBeInTheDocument()
    expect(screen.queryByTestId('org-search-clear')).not.toBeInTheDocument()
  })

  it('shows the no-match state and its action restores the list', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Emp E1')
    typeSearch('zzz')
    const noMatch = await screen.findByTestId('org-no-match')
    expect(noMatch).toHaveTextContent('No record matches "zzz".')
    expect(screen.queryByText('Emp E1')).not.toBeInTheDocument()
    expect(screen.queryByTestId('org-empty')).not.toBeInTheDocument()
    fireEvent.click(screen.getByTestId('org-clear-search'))
    expect(await screen.findByText('Emp E1')).toBeInTheDocument()
    expect(screen.queryByTestId('org-no-match')).not.toBeInTheDocument()
    expect(searchText()).toBe('')
  })

  it('Escape in the field clears the text and keeps the panel open', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Emp E1')
    pick('Emp E1')
    typeSearch('E2')
    expect(within(screen.getByRole('tree')).queryByText('Emp E1')).not.toBeInTheDocument()
    fireEvent.keyDown(screen.getByTestId('org-search'), { key: 'Escape' })
    expect(searchText()).toBe('')
    expect(screen.getByTestId('detail-header')).toHaveTextContent('Emp E1')
    expect(within(screen.getByRole('tree')).getByText('Emp E1')).toBeInTheDocument()
  })

  it('shows the label in Russian', async () => {
    vi.stubGlobal('navigator', { ...navigator, languages: ['ru'], language: 'ru' })
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Emp E1')
    expect(screen.getByLabelText('Поиск')).toBeInTheDocument()
  })

  it('does not keep the search when the screen is left and comes back', async () => {
    fakeServer(clientMock, DATA)
    // both permissions: the units screen is left and entered again
    const { navigate } = renderOrg(PATH, withBothAtoms)
    await screen.findByText('Emp E1')
    typeSearch('E2')
    expect(searchText()).toBe('E2')
    navigate('/admin/org/units')
    await screen.findByText('Unit U1')
    navigate(PATH)
    await screen.findByText('Emp E1')
    expect(searchText()).toBe('')
    expect(screen.getByText('Emp E1')).toBeInTheDocument()
  })
})

describe('REQ-959 empty pickers of the unit, the position and the user', () => {
  it('each picker says what is missing and links to the screen that creates it', async () => {
    clientMock.get.mockResolvedValue({ items: [], next_cursor: null })
    fakeServer(clientMock, { org_unit: [], org_position: [], org_employee: [] })
    renderOrg(PATH, withAllAtoms)
    fireEvent.click(await screen.findByTestId('org-empty-create'))
    // the picker of the user waits for its own list: the empty states come one by one
    await waitFor(() => expect(screen.getAllByTestId(/^org-field-.*-empty$/)).toHaveLength(2))
    const empties = screen.getAllByTestId(/^org-field-.*-empty$/)
    const texts = empties.map((e) => e.textContent ?? '')
    expect(texts.join(' ')).toContain('There is no active department to choose.')
    expect(texts.join(' ')).toContain('An employee belongs to a department.')
    expect(texts.join(' ')).toContain('There is no user to link.')
    expect(texts.join(' ')).toContain('A user account is optional; the stock document names the employee.')
    const unit = empties.find((e) => e.textContent?.includes('An employee belongs to a department.'))
    expect(within(unit as HTMLElement).getByRole('link', { name: 'Create a department' })).toHaveAttribute(
      'href',
      '/admin/org/units',
    )
    const user = empties.find((e) => e.textContent?.includes('There is no user to link.'))
    expect(within(user as HTMLElement).getByRole('link', { name: 'Open Users' })).toHaveAttribute('href', '/admin/users')
  })

  it('the position picker says what is missing only about a chosen department', async () => {
    clientMock.get.mockResolvedValue({ items: [], next_cursor: null })
    // u-1 holds a position, u-2 holds none
    fakeServer(clientMock, {
      org_unit: [unit('u-1', 'U1'), unit('u-2', 'U2')],
      org_position: [pos('p-1', 'P1', 'u-1')],
      org_employee: [],
    })
    renderOrg(PATH, withAllAtoms)
    fireEvent.click(await screen.findByTestId('org-empty-create'))
    await screen.findByLabelText(/^Department/)
    // no unit is chosen: nothing is said about the positions of a unit nobody picked
    expect(screen.queryByText('There is no position in this department yet.')).not.toBeInTheDocument()
    // a chosen unit with no position: the picker says what is missing and links to the screen that creates it
    await choose('org_unit_id', 'u-2')
    const empty = await emptyWith('There is no position in this department yet.')
    expect(within(empty).getByRole('link', { name: 'Create a position' })).toHaveAttribute(
      'href',
      '/admin/org/positions',
    )
    // a chosen unit with a position: the picker offers it and says nothing
    await choose('org_unit_id', 'u-1')
    await waitFor(() => expect(screen.queryByText('There is no position in this department yet.')).not.toBeInTheDocument())
    expect(await optionIds('position_id')).toEqual(['', 'p-1'])
  })

  it('the Save is blocked while the unit is missing; the position blocks nothing', async () => {
    clientMock.get.mockResolvedValue({ items: [], next_cursor: null })
    fakeServer(clientMock, { org_unit: [unit('u-1', 'U1')], org_position: [], org_employee: [] })
    renderOrg(PATH, withBothAtoms)
    fireEvent.click(await screen.findByTestId('org-empty-create'))
    await screen.findByLabelText(/^Department/)
    expect(screen.getByLabelText(/^Personnel number/)).toHaveAccessibleDescription(/Cannot be changed after saving/)
    // the unit is not picked: the Save is blocked and the field says why
    expect(screen.getByTestId('org-save')).toBeDisabled()
    expect(screen.getByText(orgMessages.en['org.employees.refMissing'])).toBeInTheDocument()
    // the position is optional: a unit is enough to save
    await choose('org_unit_id', 'u-1')
    await waitFor(() => expect(screen.getByTestId('org-save')).not.toBeDisabled())
    // the unit has no position: the empty picker says it and links to the screen that creates it
    const empty = await emptyWith('There is no position in this department yet.')
    expect(within(empty).getByRole('link', { name: 'Create a position' })).toHaveAttribute(
      'href',
      '/admin/org/positions',
    )
  })

  it('the links are drawn only for a person who may create the missing record', async () => {
    clientMock.get.mockResolvedValue({ items: [], next_cursor: null })
    fakeServer(clientMock, { org_unit: [], org_position: [], org_employee: [] })
    // OrgEmployeesWrite only: no department, no users
    renderOrg(PATH, withEmployeesAtom)
    fireEvent.click(await screen.findByTestId('org-empty-create'))
    const unit = await emptyWith('An employee belongs to a department.')
    // the department needs OrgStructureWrite: without it the link is not drawn
    expect(within(unit).queryByRole('link')).not.toBeInTheDocument()
    // the users list is asked for and has answered (empty): only then can the gate be told from a pending list
    await settledUsers()
    // the user picker is drawn for that person, but its empty state and its link are not: they need UsersGroupsRolesManage
    expect(screen.queryByText('There is no user to link.')).not.toBeInTheDocument()
    expect(screen.queryByRole('link', { name: 'Open Users' })).not.toBeInTheDocument()
    expect(screen.getByTestId('org-save')).toBeDisabled()
  })

  it('the user link is drawn for a person who may manage the users (the other side of the gate)', async () => {
    clientMock.get.mockResolvedValue({ items: [], next_cursor: null })
    fakeServer(clientMock, { org_unit: [], org_position: [], org_employee: [] })
    renderOrg(PATH, withAllAtoms)
    fireEvent.click(await screen.findByTestId('org-empty-create'))
    await settledUsers()
    const user = await emptyWith('There is no user to link.')
    expect(within(user).getByRole('link', { name: 'Open Users' })).toHaveAttribute('href', '/admin/users')
  })

  it('a person without the users atom whose users call is refused sees the note and no link', async () => {
    clientMock.get.mockRejectedValue(problem(403, {}))
    fakeServer(clientMock, { org_unit: [], org_position: [], org_employee: [] })
    renderOrg(PATH, withEmployeesAtom)
    fireEvent.click(await screen.findByTestId('org-empty-create'))
    expect(await screen.findByText(orgMessages.en['org.employees.usersUnavailable'])).toBeInTheDocument()
    await settledUsers()
    expect(screen.queryByText('There is no user to link.')).not.toBeInTheDocument()
    expect(screen.queryByRole('link', { name: 'Open Users' })).not.toBeInTheDocument()
  })

  it('the position link is drawn for a person who may create a position', async () => {
    clientMock.get.mockResolvedValue({ items: [], next_cursor: null })
    // one unit to choose, and it holds no position
    fakeServer(clientMock, { org_unit: [unit('u-1', 'U1')], org_position: [], org_employee: [] })
    // OrgEmployeesWrite only: no OrgStructureWrite, no users
    renderOrg(PATH, withEmployeesAtom)
    fireEvent.click(await screen.findByTestId('org-empty-create'))
    // the position is created with OrgEmployeesWrite: the link is there once a unit is chosen
    await choose('org_unit_id', 'u-1')
    const position = await emptyWith('A position is optional.')
    expect(within(position).getByRole('link', { name: 'Create a position' })).toHaveAttribute(
      'href',
      '/admin/org/positions',
    )
  })

  it('a picker does not say that a record is missing while its list loads', async () => {
    clientMock.get.mockResolvedValue({ items: [], next_cursor: null })
    // the list of the positions never answers; the list of the units answers with one unit
    clientMock.post.mockImplementation(async (path: string, body: Record<string, unknown>) => {
      if (path !== '/api/v1/entities/query') return {}
      if (body['entity_type'] === 'org_position') return new Promise(() => undefined)
      if (body['entity_type'] === 'org_unit') return { items: [unit('u-1', 'U1')], next_cursor: null }
      return { items: [], next_cursor: null }
    })
    renderOrg(PATH, withAllAtoms)
    fireEvent.click(await screen.findByTestId('org-create'))
    await screen.findByLabelText(/^Department/)
    // the unit list is ready and holds a unit: the unit picker says nothing
    expect(screen.queryByText('There is no active department to choose.')).not.toBeInTheDocument()
    // the user list is ready and holds no user: its picker says what is missing
    await waitFor(() => expect(screen.getAllByTestId(/^org-field-.*-empty$/)).toHaveLength(1))
    expect(screen.getByText('There is no user to link.')).toBeInTheDocument()
    // the list of the positions is still in flight: it is not an empty list, not even for a chosen unit
    await choose('org_unit_id', 'u-1')
    await waitFor(() => expect(screen.getByLabelText(/^Position/)).toBeInTheDocument())
    expect(screen.queryByText('There is no position in this department yet.')).not.toBeInTheDocument()
  })

  it('a picker does not say that a record is missing after its list failed', async () => {
    clientMock.get.mockResolvedValue({ items: [], next_cursor: null })
    // the list of the departments fails
    clientMock.post.mockImplementation(async (path: string, body: Record<string, unknown>) => {
      if (path !== '/api/v1/entities/query') return {}
      if (body['entity_type'] === 'org_unit') throw { status: 500, message: 'x', code: '500' }
      return { items: [], next_cursor: null }
    })
    renderOrg(PATH, withAllAtoms)
    fireEvent.click(await screen.findByTestId('org-create'))
    const picker = await screen.findByLabelText(/^Department/)
    // a list that failed is not an empty list: no empty state and no link
    expect(screen.queryByText('There is no active department to choose.')).not.toBeInTheDocument()
    // the field says that the list is not ready
    expect(hintOf(picker)).toHaveTextContent(orgMessages.en['org.common.loadError'])
    // the Save is blocked and the field says why
    expect(screen.getByTestId('org-save')).toBeDisabled()
  })

  it('a retired department in the filter leaves the Save blocked and the field says why', async () => {
    clientMock.get.mockResolvedValue({ items: [], next_cursor: null })
    const retired = { ...unit('u-9', 'U9'), field_values: { ...unit('u-9', 'U9').field_values, active: false } }
    fakeServer(clientMock, { org_unit: [unit('u-1', 'U1'), retired], org_position: [], org_employee: [] })
    renderOrg(PATH, withBothAtoms)
    // the filter of the list holds the retired units too
    await choose('unit_filter', 'u-9')
    // the list of the unit is empty: the no-match state takes the place of the empty list, so the
    // form is opened with the action of the header
    fireEvent.click(await screen.findByTestId('org-create'))
    const picker = await screen.findByLabelText(/^Department/)
    // the retired unit is not among the options of the picker: it shows the placeholder
    expect(await optionIds('org_unit_id')).toEqual(['u-1'])
    expect(picker).toHaveValue('')
    // the Save is blocked and the field says why
    expect(screen.getByTestId('org-save')).toBeDisabled()
    expect(screen.getByText(orgMessages.en['org.employees.refMissing'])).toBeInTheDocument()
  })

  it('a search that matched no user does not say that there is no user to link', async () => {
    // the tenant has users; a search that matches none returns none
    clientMock.get.mockImplementation(async (_url: string, params?: { search?: string }) =>
      params?.search ? { items: [], next_cursor: null } : { items: USERS, next_cursor: null },
    )
    fakeServer(clientMock, { org_unit: [unit('u-1', 'U1')], org_position: [], org_employee: [] })
    renderOrg(PATH, withAllAtoms)
    fireEvent.click(await screen.findByTestId('org-create'))
    await screen.findByLabelText(/^Department/)
    // the tenant has users: the picker says nothing about them
    expect(screen.queryByText('There is no user to link.')).not.toBeInTheDocument()
    // a search that matched nothing says nothing about the users of the tenant
    fireEvent.change(await openPicker('user_id'), { target: { value: 'zzz' } })
    await waitFor(() =>
      expect(clientMock.get).toHaveBeenCalledWith('/api/v1/identity/users', expect.objectContaining({ search: 'zzz' })),
    )
    expect(screen.queryByText('There is no user to link.')).not.toBeInTheDocument()
  })
})

describe('W2 W3 W6 create', () => {
  it('offers only active positions of the chosen unit and clears the position on a unit change', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Emp E1')
    fireEvent.click(screen.getByTestId('org-create'))
    // no department yet: the position field is locked and says why
    expect(pickerInput('position_id')).toBeDisabled()
    expect(pickerInput('position_id')).toHaveAccessibleDescription(orgMessages.en['org.employees.chooseUnitFirst'])
    await choose('org_unit_id', 'u-1')
    expect(await optionIds('position_id')).toEqual(['', 'p-1'])
    await choose('position_id', 'p-1')
    expect(pickerInput('position_id')).toHaveValue('Pos P1 – P1')
    await choose('org_unit_id', 'u-2')
    expect(pickerInput('position_id')).toHaveValue('No position')
    expect(await optionIds('position_id')).toEqual(['', 'p-2'])
  })

  it('sends only the keys it has: all of them, or none of position and user', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Emp E1')
    fireEvent.click(screen.getByTestId('org-create'))
    fireEvent.change(screen.getByLabelText(/^Personnel number/), { target: { value: 'E9' } })
    fireEvent.change(screen.getByLabelText(/^Full name/), { target: { value: 'Nine' } })
    await choose('org_unit_id', 'u-1')
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(1))
    const bare = writeCalls(clientMock)[0]
    expect(bare.path).toBe('/api/v1/modules/org/employees')
    expect(Object.keys(bare.body).sort()).toEqual(['code', 'full_name', 'idempotency_key', 'org_unit_id'])

    await waitFor(() => expect(screen.queryByRole('form')).not.toBeInTheDocument())
    fireEvent.click(screen.getByTestId('org-create'))
    fireEvent.change(screen.getByLabelText(/^Personnel number/), { target: { value: 'E10' } })
    fireEvent.change(screen.getByLabelText(/^Full name/), { target: { value: 'Ten' } })
    await choose('org_unit_id', 'u-1')
    await choose('position_id', 'p-1')
    fireEvent.change(await openPicker('user_id'), { target: { value: 'bo' } })
    await waitFor(() =>
      expect(clientMock.get).toHaveBeenCalledWith('/api/v1/identity/users', expect.objectContaining({ search: 'bo' })),
    )
    fireEvent.click(await screen.findByTestId('org-field-user_id-option-usr-2'))
    expect(pickerInput('user_id')).toHaveValue('Bob – bob@x.kz')
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(2))
    const full = writeCalls(clientMock)[1]
    expect(Object.keys(full.body).sort()).toEqual(['code', 'full_name', 'idempotency_key', 'org_unit_id', 'position_id', 'user_id'])
    expect(full.body['user_id']).toBe('usr-2')
  })

  it('degrades the user picker when the users call is refused', async () => {
    clientMock.get.mockRejectedValue(problem(403, {}))
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Emp E1')
    expect(screen.queryByText(orgMessages.en['org.employees.usersUnavailable'])).not.toBeInTheDocument()
    fireEvent.click(screen.getByTestId('org-create'))
    expect(await screen.findByText(orgMessages.en['org.employees.usersUnavailable'])).toBeInTheDocument()
    expect(screen.getByText('Emp E1')).toBeInTheDocument()
  })
})

describe('W4 W5 edit transfer retire', () => {
  it('edits the name, keeps the link, and removes it with null', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Emp E1')
    pick('Emp E1')
    expect(screen.getByLabelText(/^Personnel number/)).toHaveAttribute('readonly')
    expect(screen.getByLabelText(/^Personnel number/)).toHaveAccessibleDescription(/Cannot be changed after saving/)
    fireEvent.change(screen.getByLabelText(/^Full name/), { target: { value: 'Ann Smith' } })
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(1))
    const edit = writeCalls(clientMock)[0]
    expect([edit.method, edit.path]).toEqual(['PATCH', '/api/v1/modules/org/employees/e-1'])
    expect(edit.body).toMatchObject({ full_name: 'Ann Smith', user_id: 'usr-1' })
    expect(Object.keys(edit.body).sort()).toEqual(['full_name', 'idempotency_key', 'user_id'])

    pick('Emp E1')
    fireEvent.click(screen.getByTestId('org-remove-user'))
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(2))
    expect(writeCalls(clientMock)[1].body['user_id']).toBeNull()
  })

  it('REQ-966: the empty choice of the user picker is "No user account" and it empties the value', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Emp E1')
    pick('Emp E1')
    // the linked user is shown by its name (the list of the users holds it)
    await waitFor(() => expect(pickerInput('user_id')).toHaveValue('Ann – ann@x.kz'))
    // the empty choice stands first in the list of the picker, with the word of the screen
    await openPicker('user_id')
    const empty = await screen.findByTestId('org-field-user_id-option-')
    expect(empty.textContent).toContain(orgMessages.en['org.employees.noUser'])
    fireEvent.click(empty)
    // the value is empty now: the field shows the word of the choice
    expect(pickerInput('user_id')).toHaveValue(orgMessages.en['org.employees.noUser'])
    fireEvent.change(screen.getByLabelText(/^Full name/), { target: { value: 'Ann Smith' } })
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(1))
    expect(writeCalls(clientMock)[0].body['user_id']).toBeNull()
  })

  it('transfers with a position, then without one (null), and retires', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Emp E1')
    pick('Emp E2')
    fireEvent.click(screen.getByTestId('org-transfer-open'))
    await choose('transfer_unit', 'u-1')
    expect(await optionIds('transfer_position')).toEqual(['', 'p-1'])
    await choose('transfer_position', 'p-1')
    fireEvent.click(screen.getByTestId('org-transfer-confirm'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(1))
    const first = writeCalls(clientMock)[0]
    expect(first.path).toBe('/api/v1/modules/org/employees/e-2/transfer')
    expect(first.body).toMatchObject({ org_unit_id: 'u-1', position_id: 'p-1' })
    expect(Object.keys(first.body).sort()).toEqual(['idempotency_key', 'org_unit_id', 'position_id'])

    await waitFor(() => expect(screen.queryByTestId('org-transfer')).not.toBeInTheDocument())
    pick('Emp E1')
    fireEvent.click(screen.getByTestId('org-transfer-open'))
    await choose('transfer_position', '')
    fireEvent.click(screen.getByTestId('org-transfer-confirm'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(2))
    expect(writeCalls(clientMock)[1].body['position_id']).toBeNull()

    await waitFor(() => expect(screen.queryByTestId('org-transfer')).not.toBeInTheDocument())
    pick('Emp E2')
    fireEvent.click(screen.getByTestId('org-retire'))
    fireEvent.click(await screen.findByTestId('confirm-dialog-confirm'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(3))
    expect(writeCalls(clientMock)[2].path).toBe('/api/v1/modules/org/employees/e-2/retire')
    expect(Object.keys(writeCalls(clientMock)[2].body)).toEqual(['idempotency_key'])
  })
})

describe('E1 E2 E3 refusals', () => {
  for (const reason of ['position_not_in_unit', 'position_inactive', 'unit_inactive', 'employee_inactive', 'user_not_found']) {
    it(`shows ${reason} on transfer`, async () => {
      fakeServer(clientMock, DATA, () => {
        throw problem(422, { reason })
      })
      renderOrg(PATH, withEmployeesAtom)
      await screen.findByText('Emp E1')
      pick('Emp E2')
    fireEvent.click(screen.getByTestId('org-transfer-open'))
      await choose('transfer_unit', 'u-1')
      fireEvent.click(screen.getByTestId('org-transfer-confirm'))
      expect(await screen.findByRole('alert')).toHaveTextContent(orgMessages.en[`org.error.${reason}`])
    })
  }

  it('names the fields of a duplicate personnel number or user', async () => {
    fakeServer(clientMock, DATA, () => {
      throw problem(422, { reason: 'record_payload_invalid', fields: ['code', 'user_id'] })
    })
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Emp E1')
    pick('Emp E1')
    fireEvent.click(screen.getByTestId('org-save'))
    expect(await screen.findByRole('alert')).toHaveTextContent('Fields: code, user_id')
  })

  it('a 404 on a save with a user link names the user; without one it is the plain text; lists reload', async () => {
    fakeServer(clientMock, DATA, () => {
      throw problem(404, {})
    })
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Emp E1')
    const before = queryBodies(clientMock, 'org_employee').length
    pick('Emp E1')
    fireEvent.click(screen.getByTestId('org-save'))
    expect(await screen.findByRole('alert')).toHaveTextContent(orgMessages.en['org.error.user_not_found'])
    await waitFor(() => expect(queryBodies(clientMock, 'org_employee').length).toBeGreaterThan(before))

    pick('Emp E2')
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent(orgMessages.en['org.error.notFound']))
  })

  it('shows the forbidden text on a 403', async () => {
    fakeServer(clientMock, DATA, () => {
      throw problem(403, {})
    })
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Emp E1')
    pick('Emp E2')
    fireEvent.click(screen.getByTestId('org-retire'))
    fireEvent.click(await screen.findByTestId('confirm-dialog-confirm'))
    expect(await screen.findByRole('alert')).toHaveTextContent(orgMessages.en['org.error.forbidden'])
  })
})


describe('REQ-961 required fields', () => {
  it('marks the three required fields and names the two optional ones', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withAllAtoms)
    await screen.findByText('Emp E1')
    fireEvent.click(screen.getByTestId('org-create'))
    const form = screen.getByRole('form')
    // the server refuses an employee without a code, a full name and a department
    expect(within(form).getByLabelText(/^Personnel number/)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^Full name/)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^Department/)).toHaveAttribute('aria-required', 'true')
    // the position and the user account are optional, and the form holds more required than optional
    // fields, so they say it
    expect(within(form).getByLabelText(/^Position/)).not.toHaveAttribute('aria-required')
    expect(within(form).getByLabelText(/^User account/)).not.toHaveAttribute('aria-required')
    expect(within(form).getAllByText('optional')).toHaveLength(2)
  })
})
