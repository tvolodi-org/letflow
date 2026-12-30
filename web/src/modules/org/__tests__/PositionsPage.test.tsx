// @vitest-environment jsdom
/** L1, L2, W1, E1, E3 — GH 3608 / REQ-670, style S2: the positions screen (list left, record in the detail panel). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { fakeServer, problem, queryBodies, rec, renderOrg, withBothAtoms, withEmployeesAtom, writeCalls } from './orgTestKit'
import { orgMessages } from '../orgMessages'
import { uiMessages } from '@/components/ui/uiMessages'
import { choose, optionIds, openPicker, pickerInput, shownRows } from './orgPickerDriver'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-org' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const unit = (id: string, code: string) => rec(id, 'org_unit', { code, name: `Unit ${code}`, legal_entity_id: 'le-1', site_id: 's-1' })
const pos = (id: string, code: string, unitId: string, active = true) =>
  rec(id, 'org_position', { code, name: `Pos ${code}`, org_unit_id: unitId, active })
const DATA = {
  org_unit: [unit('u-1', 'U1'), unit('u-2', 'U2')],
  org_position: [pos('p-1', 'P1', 'u-1'), pos('p-2', 'P2', 'u-2'), pos('p-3', 'P3', 'u-1', false)],
}
const PATH = '/admin/org/positions'
const pick = (name: string) => fireEvent.click(within(screen.getByRole('tree')).getByText(name))
const row = (code: string) => screen.getByText(`Pos ${code}`).closest('.lf-tree__row') as HTMLElement

/** The hint of a field: the element the control names with aria-describedby. */
const hintOf = (control: HTMLElement): HTMLElement | null => {
  const id = control.getAttribute('aria-describedby')
  return id === null ? null : document.getElementById(id)
}

beforeEach(() => {
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
})
afterEach(() => cleanup())

describe('L1 L2 list and unit filter', () => {
  it('lists active positions with the unit name; the switch adds retired ones', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Pos P1')
    expect(queryBodies(clientMock, 'org_position').length).toBeGreaterThan(0)
    expect(within(row('P1')).getByText('Unit U1')).toBeInTheDocument()
    expect(within(row('P1')).getByText('P1')).toBeInTheDocument()
    expect(screen.queryByText('Pos P3')).not.toBeInTheDocument()
    fireEvent.click(screen.getByLabelText('Show retired'))
    const retired = await screen.findByText('Pos P3')
    expect(within(retired.closest('.lf-tree__row') as HTMLElement).getByText('Retired')).toBeInTheDocument()
    pick('Pos P3')
    expect(screen.queryByTestId('org-retire')).not.toBeInTheDocument()
    expect(screen.queryByTestId('org-save')).not.toBeInTheDocument()
  })

  it('filters by unit on the server', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Pos P2')
    await choose('unit_filter', 'u-2')
    await waitFor(() => expect(screen.queryByText('Pos P1')).not.toBeInTheDocument())
    expect(await screen.findByText('Pos P2')).toBeInTheDocument()
    const last = queryBodies(clientMock, 'org_position').at(-1) as { filters: unknown[] }
    expect(last.filters).toContainEqual({ field: 'org_unit_id', op: 'eq', value: 'u-2' })
  })

  it('REQ-966: the unit filter narrows as the term is typed and the empty value means all units', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Pos P2')
    const input = await openPicker('unit_filter')
    // a code: the list of the filter narrows to the one department
    fireEvent.change(input, { target: { value: 'U1' } })
    expect(shownRows('unit_filter')).toEqual(['All departments', 'U1–Unit U1'])
    // a name: the same list narrows the other way
    fireEvent.change(input, { target: { value: 'Unit U2' } })
    expect(shownRows('unit_filter')).toEqual(['All departments', 'U2–Unit U2'])
    // the term is dropped: the list holds every department again
    fireEvent.change(input, { target: { value: '' } })
    // a chosen department filters the list of the positions
    await choose('unit_filter', 'u-1')
    await waitFor(() => expect(screen.queryByText('Pos P2')).not.toBeInTheDocument())
    expect(await screen.findByText('Pos P1')).toBeInTheDocument()
    // the empty value means all units: the list of the positions holds them all again
    await choose('unit_filter', '')
    expect(pickerInput('unit_filter')).toHaveValue('All departments')
    await waitFor(() => expect(screen.getByText('Pos P2')).toBeInTheDocument())
    const last = queryBodies(clientMock, 'org_position').at(-1) as { filters: unknown[] }
    expect(last.filters).not.toContainEqual(expect.objectContaining({ field: 'org_unit_id' }))
  })
})

describe('REQ-959 empty picker of the unit', () => {
  it('says what is missing and links to the screen that creates it, and the Save is blocked', async () => {
    fakeServer(clientMock, { org_unit: [], org_position: [] })
    renderOrg(PATH, withBothAtoms)
    fireEvent.click(await screen.findByTestId('org-empty-create'))
    const empty = await screen.findByTestId(/^org-field-.*-empty$/)
    expect(empty).toHaveTextContent('There is no active department to choose.')
    expect(empty).toHaveTextContent('A position belongs to a department.')
    const link = within(empty).getByRole('link', { name: 'Create a department' })
    expect(link).toHaveAttribute('href', '/admin/org/units')
    // the Save is blocked and the field says why
    expect(screen.getByTestId('org-save')).toBeDisabled()
  })

  it('the link is drawn only for a person who may create a department', async () => {
    fakeServer(clientMock, { org_unit: [], org_position: [] })
    renderOrg(PATH, withEmployeesAtom)
    fireEvent.click(await screen.findByTestId('org-empty-create'))
    const empty = await screen.findByTestId(/^org-field-.*-empty$/)
    expect(empty).toHaveTextContent('There is no active department to choose.')
    expect(within(empty).queryByRole('link')).not.toBeInTheDocument()
    expect(screen.getByTestId('org-save')).toBeDisabled()
  })

  it('the Save is blocked while the unit is not picked, and the field names what is needed', async () => {
    fakeServer(clientMock, { org_unit: [unit('u-1', 'U1')], org_position: [] })
    renderOrg(PATH, withBothAtoms)
    fireEvent.click(await screen.findByTestId('org-empty-create'))
    await screen.findByLabelText(/^Department/)
    expect(screen.getByTestId('org-save')).toBeDisabled()
    expect(screen.getByLabelText(/^Department/)).toHaveAccessibleDescription(`Cannot be changed after saving ${orgMessages.en['org.positions.refMissing']}`)
    // a unit to pick: the empty picker is not drawn
    expect(screen.queryAllByTestId(/^org-field-.*-empty$/)).toHaveLength(0)
  })

  it('the picker does not say that a department is missing while its list loads', async () => {
    // the list of the departments never answers
    clientMock.post.mockImplementation(async (path: string, body: Record<string, unknown>) => {
      if (path !== '/api/v1/entities/query') return {}
      if (body['entity_type'] === 'org_unit') return new Promise(() => undefined)
      return { items: [], next_cursor: null }
    })
    renderOrg(PATH, withBothAtoms)
    fireEvent.click(await screen.findByTestId('org-create'))
    const picker = await screen.findByLabelText(/^Department/)
    // a list that loads is not an empty list: no empty state and no link
    expect(screen.queryAllByTestId(/^org-field-.*-empty$/)).toHaveLength(0)
    expect(hintOf(picker)).toHaveTextContent(orgMessages.en['org.common.loading'])
    expect(screen.getByTestId('org-save')).toBeDisabled()
  })

  it('the picker does not say that a department is missing after its list failed', async () => {
    // the list of the departments fails
    clientMock.post.mockImplementation(async (path: string, body: Record<string, unknown>) => {
      if (path !== '/api/v1/entities/query') return {}
      if (body['entity_type'] === 'org_unit') throw { status: 500, message: 'x', code: '500' }
      return { items: [], next_cursor: null }
    })
    renderOrg(PATH, withBothAtoms)
    fireEvent.click(await screen.findByTestId('org-create'))
    const picker = await screen.findByLabelText(/^Department/)
    // a list that failed is not an empty list: no empty state and no link
    expect(screen.queryAllByTestId(/^org-field-.*-empty$/)).toHaveLength(0)
    expect(hintOf(picker)).toHaveTextContent(orgMessages.en['org.common.loadError'])
    expect(screen.getByTestId('org-save')).toBeDisabled()
  })

  it('a retired department in the filter leaves the Save blocked and the field says why', async () => {
    const retired = { ...unit('u-9', 'U9'), field_values: { ...unit('u-9', 'U9').field_values, active: false } }
    fakeServer(clientMock, { org_unit: [unit('u-1', 'U1'), retired], org_position: [] })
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
    expect(screen.getByLabelText(/^Department/)).toHaveAccessibleDescription(`Cannot be changed after saving ${orgMessages.en['org.positions.refMissing']}`)
  })
})

describe('W1 writes', () => {
  it('the create form says before saving that the code cannot be changed (OrgListShell.tsx, PositionsPage.tsx)', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Pos P1')
    fireEvent.click(screen.getByTestId('org-create'))
    expect(screen.getAllByText('Cannot be changed after saving', { exact: false }).length).toBeGreaterThanOrEqual(2)
  })

  it('creates, edits the name and retires with exactly the route keys', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Pos P1')

    fireEvent.click(screen.getByTestId('org-create'))
    fireEvent.change(screen.getByLabelText(/^Code/), { target: { value: 'P9' } })
    fireEvent.change(screen.getByLabelText(/^Name(?! in)/i), { target: { value: 'Nine' } })
    await choose('org_unit_id', 'u-2')
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(1))
    const create = writeCalls(clientMock)[0]
    expect(create.path).toBe('/api/v1/modules/org/positions')
    expect(Object.keys(create.body).sort()).toEqual(['code', 'idempotency_key', 'name', 'org_unit_id'])
    expect(create.body['org_unit_id']).toBe('u-2')

    await waitFor(() => expect(screen.queryByRole('form')).not.toBeInTheDocument())
    pick('Pos P1')
    expect(screen.getByLabelText(/^Code/)).toHaveAttribute('readonly')
    expect(screen.getByLabelText(/^Code/)).toHaveAccessibleDescription(/Cannot be changed after saving/)
    expect(screen.getByLabelText(/^Department/)).toHaveAccessibleDescription(/Cannot be changed after saving/)
    fireEvent.change(screen.getByLabelText(/^Name(?! in)/i), { target: { value: 'Renamed' } })
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(2))
    const edit = writeCalls(clientMock)[1]
    expect([edit.method, edit.path]).toEqual(['PATCH', '/api/v1/modules/org/positions/p-1'])
    expect(Object.keys(edit.body).sort()).toEqual(['idempotency_key', 'name'])

    pick('Pos P2')
    fireEvent.click(screen.getByTestId('org-retire'))
    fireEvent.click(await screen.findByTestId('confirm-dialog-confirm'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(3))
    expect(writeCalls(clientMock)[2].path).toBe('/api/v1/modules/org/positions/p-2/retire')
    expect(Object.keys(writeCalls(clientMock)[2].body)).toEqual(['idempotency_key'])
  })
})

describe('names per language and material liability (T-5367)', () => {
  it('sends the new fields only when set, and clears a name with an empty value', async () => {
    const marked = rec('p-1', 'org_position', {
      code: 'P1',
      name: 'Pos P1',
      name_kk: 'Кассир',
      materially_liable: true,
      org_unit_id: 'u-1',
      active: true,
    })
    fakeServer(clientMock, { ...DATA, org_position: [marked] })
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Pos P1')

    pick('Pos P1')
    expect(screen.getByLabelText('Name in Kazakh')).toHaveValue('Кассир')
    expect(screen.getByLabelText('Materially liable')).toBeChecked()
    fireEvent.change(screen.getByLabelText('Name in Kazakh'), { target: { value: '' } })
    fireEvent.change(screen.getByLabelText('Name in Russian'), { target: { value: 'Кассир' } })
    fireEvent.click(screen.getByLabelText('Materially liable'))
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(1))
    expect(writeCalls(clientMock)[0].body).toMatchObject({ name_kk: '', name_ru: 'Кассир', materially_liable: false })

    fireEvent.click(screen.getByTestId('org-create'))
    fireEvent.change(screen.getByLabelText(/^Code/), { target: { value: 'P9' } })
    fireEvent.change(screen.getByLabelText(/^Name(?! in)/i), { target: { value: 'Nine' } })
    await choose('org_unit_id', 'u-2')
    fireEvent.click(screen.getByLabelText('Materially liable'))
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(2))
    const create = writeCalls(clientMock)[1].body
    expect(create['materially_liable']).toBe(true)
    expect(create).not.toHaveProperty('name_kk')
    expect(create).not.toHaveProperty('name_ru')
  })
})

describe('E1 E3 refusals', () => {
  it('shows position_in_use on retire', async () => {
    fakeServer(clientMock, DATA, () => {
      throw problem(422, { reason: 'position_in_use' })
    })
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Pos P1')
    pick('Pos P1')
    fireEvent.click(screen.getByTestId('org-retire'))
    fireEvent.click(await screen.findByTestId('confirm-dialog-confirm'))
    expect(await screen.findByRole('alert')).toHaveTextContent(orgMessages.en['org.error.position_in_use'])
  })

  it('names the fields of a duplicate code, 403 and 404', async () => {
    let err: unknown = problem(422, { reason: 'record_payload_invalid', fields: ['code'] })
    fakeServer(clientMock, DATA, () => {
      throw err
    })
    renderOrg(PATH, withEmployeesAtom)
    await screen.findByText('Pos P1')
    fireEvent.click(screen.getByTestId('org-create'))
    fireEvent.change(screen.getByLabelText(/^Code/), { target: { value: 'P1' } })
    fireEvent.change(screen.getByLabelText(/^Name(?! in)/i), { target: { value: 'Dup' } })
    await choose('org_unit_id', 'u-1')
    fireEvent.click(screen.getByTestId('org-save'))
    expect(await screen.findByRole('alert')).toHaveTextContent('Fields: code')
    err = problem(403, {})
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent(orgMessages.en['org.error.forbidden']))
    err = problem(404, {})
    const before = queryBodies(clientMock, 'org_position').length
    fireEvent.click(screen.getByTestId('org-save'))
    // T-4553: a create has no record to be gone, so its 404 is the module route
    const notInstalled = uiMessages.en.moduleNotInstalled.replace('{module}', 'org')
    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent(notInstalled))
    await waitFor(() => expect(queryBodies(clientMock, 'org_position').length).toBeGreaterThan(before))
  })
})

describe('REQ-961 required fields', () => {
  it('marks the three required fields and names no optional field', async () => {
    fakeServer(clientMock, DATA)
    renderOrg(PATH, withBothAtoms)
    fireEvent.click(await screen.findByTestId('org-create'))
    const form = screen.getByRole('form')
    // the server refuses a position without a code, a name and a department
    expect(within(form).getByLabelText(/^Code/)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^Name(?! in)/i)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^Department/)).toHaveAttribute('aria-required', 'true')
    // the form holds three required fields and no optional one, so no field says it
    expect(within(form).queryByText('optional')).toBeNull()
  })
})
