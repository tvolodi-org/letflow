// @vitest-environment jsdom
/** REQ-966: what the pickers of the Organization screens (EmployeesPage, UnitsPage, SitesPage, PositionsPage,
 *  through OrgListShell::OrgSelectField) show and store with the shared picker. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { noUuidOnScreen } from '@/test-utils/noUuidInDom'
import { choose, openPicker, optionIds, optionTexts, pickerInput, shownRows } from './orgPickerDriver'
import { fakeServer, problem, rec, renderOrg, withAllAtoms, withBothAtoms, writeCalls } from './orgTestKit'
import { orgMessages } from '../orgMessages'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-org' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const id = (n: number) => `0f4c2a10-1111-4222-8333-${String(n).padStart(12, '0')}`
const LE = id(1)
const LE2 = id(2)
const OLD_LE = id(3)
const SITE = id(4)
const ROOT = id(5)
const CHILD = id(6)
const POS = id(7)
const EMP = id(8)
const ANN = id(9)
const FAR = id(10)

const retired = (record: ReturnType<typeof rec>) => ({ ...record, field_values: { ...record.field_values, active: false } })
const DATA = {
  org_legal_entity: [
    rec(LE, 'org_legal_entity', { code: 'LE1', name: 'Alpha LLP' }),
    rec(LE2, 'org_legal_entity', { code: 'LE2', name: 'Учёт LLP' }),
    retired(rec(OLD_LE, 'org_legal_entity', { code: 'LE0', name: 'Old LLP' })),
  ],
  org_site: [rec(SITE, 'org_site', { code: 'S1', name: 'Main site', legal_entity_id: OLD_LE })],
  org_unit: [
    rec(ROOT, 'org_unit', { code: 'HO', name: 'Head office', legal_entity_id: LE, site_id: SITE }),
    rec(CHILD, 'org_unit', { code: 'FIN', name: 'Finance', legal_entity_id: LE, site_id: SITE, parent: ROOT }),
  ],
  org_position: [rec(POS, 'org_position', { code: 'ACC', name: 'Accountant', org_unit_id: CHILD })],
  org_employee: [rec(EMP, 'org_employee', { code: 'E1', full_name: 'Emp One', org_unit_id: CHILD, user_id: FAR })],
}
const ann = { id: ANN, display_name: 'Ann', email: 'ann@x.kz' }
const far = { id: FAR, display_name: 'Farida', email: 'farida@x.kz' }

beforeEach(() => {
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  clientMock.get.mockReset()
  // the list of the users does not hold the linked one: it is read by its id
  clientMock.get.mockImplementation(async (url: string) =>
    url === `/api/v1/identity/users/${FAR}` ? far : { items: [ann], next_cursor: null },
  )
})
afterEach(() => cleanup())

const type = async (name: string, term: string) => {
  const input = await openPicker(name)
  fireEvent.change(input, { target: { value: term } })
  return input
}

async function newSite() {
  fakeServer(clientMock, DATA)
  const result = renderOrg('/admin/org/sites')
  await screen.findByText('Main site')
  fireEvent.click(screen.getByTestId('org-create'))
  return result
}

async function newEmployee() {
  fakeServer(clientMock, DATA)
  const result = renderOrg('/admin/org/employees', withAllAtoms)
  await screen.findByText('Emp One')
  fireEvent.click(screen.getByTestId('org-create'))
  return result
}

describe('the display of each kind, and no id on the screen', () => {
  it('a department reads CODE - Title with its parents on the second line; a position name then code; a user name then e-mail', async () => {
    const { container } = await newEmployee()
    expect(await optionTexts('org_unit_id')).toEqual(['HO–Head office', 'FIN–Finance'])
    await openPicker('org_unit_id')
    const child = screen.getByTestId(`org-field-org_unit_id-option-${CHILD}`)
    expect(child.querySelector('.lf-refpicker__parents')).toHaveTextContent('Head office')
    expect(noUuidOnScreen(container)).toBe(true)
    fireEvent.click(child)
    expect(pickerInput('org_unit_id')).toHaveValue('FIN – Finance')
    await choose('position_id', POS)
    expect(pickerInput('position_id')).toHaveValue('Accountant – ACC')
    await choose('user_id', ANN)
    expect(pickerInput('user_id')).toHaveValue('Ann – ann@x.kz')
    expect(noUuidOnScreen(container)).toBe(true)
  })

  it('the linked user the list does not hold is read by its id and shown by name', async () => {
    fakeServer(clientMock, DATA)
    const { container } = renderOrg('/admin/org/employees', withAllAtoms)
    fireEvent.click(await screen.findByText('Emp One'))
    await waitFor(() => expect(pickerInput('user_id')).toHaveValue('Farida – farida@x.kz'))
    expect(clientMock.get).toHaveBeenCalledWith(`/api/v1/identity/users/${FAR}`)
    expect(noUuidOnScreen(container)).toBe(true)
  })

  it('a refused list of users draws the note, no load error and no search', async () => {
    clientMock.get.mockRejectedValue(problem(403, {}))
    fakeServer(clientMock, DATA)
    renderOrg('/admin/org/employees', withBothAtoms)
    fireEvent.click(await screen.findByText('Emp One'))
    expect(await screen.findByText(orgMessages.en['org.employees.usersUnavailable'])).toBeInTheDocument()
    expect(screen.queryByTestId('org-field-user_id-error')).not.toBeInTheDocument()
    expect(await optionIds('user_id')).toEqual([''])
  })

  it('a failed list of users is the load error of the picker, with a Retry', async () => {
    clientMock.get.mockRejectedValue(problem(500, {}))
    await newEmployee()
    expect(await screen.findByTestId('org-field-user_id-retry')).toBeInTheDocument()
    expect(screen.queryByText(orgMessages.en['org.employees.usersUnavailable'])).not.toBeInTheDocument()
  })

  it('a retired company of a saved site stays visible by its name', async () => {
    fakeServer(clientMock, DATA)
    renderOrg('/admin/org/sites')
    fireEvent.click(await screen.findByText('Main site'))
    expect(pickerInput('legal_entity_id')).toHaveValue('Old LLP – LE0')
  })
})

describe('search and keyboard of the legal company', () => {
  it('narrows by name and by code, the case, the spaces and ё ignored', async () => {
    await newSite()
    await type('legal_entity_id', '  учет ')
    expect(shownRows('legal_entity_id')).toEqual(['Учёт LLP–LE2'])
    fireEvent.change(pickerInput('legal_entity_id'), { target: { value: 'le1' } })
    expect(shownRows('legal_entity_id')).toEqual(['Alpha LLP–LE1'])
  })

  it('ArrowDown opens, Enter picks, Escape closes before it resets, Tab leaves', async () => {
    await newSite()
    const input = await screen.findByTestId<HTMLInputElement>('org-field-legal_entity_id-input')
    const list = () => screen.queryByTestId('org-field-legal_entity_id-list')
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    expect(list()).toBeInTheDocument()
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    fireEvent.keyDown(input, { key: 'Enter' })
    expect(input).toHaveValue('Alpha LLP – LE1')
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    fireEvent.keyDown(input, { key: 'Escape' })
    expect(list()).not.toBeInTheDocument()
    // the panel stays: the Escape was the picker's own
    expect(screen.getByRole('form')).toBeInTheDocument()
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    fireEvent.keyDown(input, { key: 'Tab' })
    expect(list()).not.toBeInTheDocument()
  })

  it('Escape with the list closed clears the typed field', async () => {
    await newSite()
    const input = await screen.findByTestId<HTMLInputElement>('org-field-legal_entity_id-input')
    const list = () => screen.queryByTestId('org-field-legal_entity_id-list')
    // the typed term opens the list
    fireEvent.change(input, { target: { value: 'alp' } })
    expect(list()).toBeInTheDocument()
    // the first Escape closes the list and keeps the term
    fireEvent.keyDown(input, { key: 'Escape' })
    expect(list()).not.toBeInTheDocument()
    expect(input).toHaveValue('alp')
    // the list is closed now: the Escape clears the field
    fireEvent.keyDown(input, { key: 'Escape' })
    expect(input).toHaveValue('')
  })
})

describe('the filter of the list', () => {
  it('stands in the filter area, with the side space of the search above it', async () => {
    fakeServer(clientMock, DATA)
    renderOrg('/admin/org/employees', withBothAtoms)
    await screen.findByText('Emp One')
    // The hook of the side space (base.css, the rule `lf-org__filter`): without it the label and the frame
    // of the filter touched the edge of the card (the one look of the chief designer, 30 Dec 2026).
    const filter = screen.getByTestId('org-field-unit_filter-input')
    expect(filter.closest('.lf-org__filter')).not.toBeNull()
  })
})

describe('the empty choice', () => {
  it('All departments empties the unit filter', async () => {
    fakeServer(clientMock, DATA)
    renderOrg('/admin/org/positions', withBothAtoms)
    await screen.findByText('Accountant')
    await choose('unit_filter', ROOT)
    await waitFor(() => expect(screen.queryByText('Accountant')).not.toBeInTheDocument())
    await choose('unit_filter', '')
    expect(await screen.findByText('Accountant')).toBeInTheDocument()
    expect(pickerInput('unit_filter')).toHaveValue('All departments')
  })

  it('No parent (root) is in the parent list and sends no parent', async () => {
    fakeServer(clientMock, DATA)
    renderOrg('/admin/org/units')
    await screen.findByText('Head office')
    fireEvent.click(screen.getByTestId('org-create'))
    expect(await optionIds('parent')).toEqual(['', ROOT, CHILD])
    await choose('parent', ROOT)
    await choose('parent', '')
    expect(pickerInput('parent')).toHaveValue('No parent (root)')
    fireEvent.change(screen.getByLabelText(/^Code/), { target: { value: 'N' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'New' } })
    await choose('legal_entity_id', LE)
    await choose('site_id', SITE)
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(1))
    expect(writeCalls(clientMock)[0].body).not.toHaveProperty('parent')
  })

  it('the department of a transfer is required: the field has no cross', async () => {
    fakeServer(clientMock, DATA)
    renderOrg('/admin/org/employees', withAllAtoms)
    fireEvent.click(await screen.findByText('Emp One'))
    fireEvent.click(screen.getByTestId('org-transfer-open'))
    const dialog = within(screen.getByTestId('org-transfer'))
    expect(dialog.queryByTestId('org-field-transfer_unit-clear')).not.toBeInTheDocument()
  })
})
