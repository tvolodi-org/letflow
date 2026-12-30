// @vitest-environment jsdom
/** T-4553 (SR-14): a create that answers 404 keeps the form open with its values and names the module cause in a
 *  banner that stays; an edit that answers 404 (record gone) keeps the form and the banner too. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { fakeServer, problem, rec, renderOrg, withEmployeesAtom } from './orgTestKit'
import { orgMessages } from '../orgMessages'
import { choose } from './orgPickerDriver'
import { uiMessages } from '@/components/ui/uiMessages'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-org' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const DATA = {
  org_legal_entity: [rec('le-1', 'org_legal_entity', { code: 'LE1', name: 'Alpha LLP', bin: '123456789012' })],
  org_unit: [rec('u-1', 'org_unit', { code: 'U1', name: 'Unit U1', legal_entity_id: 'le-1', site_id: 's-1' })],
  org_site: [rec('s-1', 'org_site', { code: 'S1', name: 'Main', legal_entity_id: 'le-1' })],
  org_position: [rec('p-1', 'org_position', { code: 'P1', name: 'Pos P1', org_unit_id: 'u-1' })],
  org_employee: [rec('e-1', 'org_employee', { code: 'E1', full_name: 'Emp E1', org_unit_id: 'u-1' })],
}

beforeEach(() => {
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  clientMock.get.mockReset()
  clientMock.get.mockResolvedValue({ items: [], next_cursor: null })
})
afterEach(() => cleanup())

const notFound = () => {
  throw problem(404, { reason: 'not_found' })
}
// The trunk added the two language names of a position ("Name in Kazakh", "Name in Russian"),
// so the matcher of the plain name must not reach them.
const set = (label: string, value: string) =>
  fireEvent.change(screen.getByLabelText(new RegExp(`^${label}(?! in)`)), { target: { value } })

async function expectModuleBanner() {
  const alert = await screen.findByRole('alert')
  expect(alert).toHaveTextContent(uiMessages.en.moduleNotInstalled.replace('{module}', 'org'))
  expect(screen.getByRole('link', { name: uiMessages.en.moduleNotInstalledLink })).toHaveAttribute(
    'href',
    '/admin/module-lifecycle',
  )
  expect(screen.getByTestId('org-save')).toBeInTheDocument()
}

describe('create answered 404 (module not installed)', () => {
  it('legal entities', async () => {
    fakeServer(clientMock, DATA, notFound)
    renderOrg('/admin/org/legal-entities')
    await screen.findByText('Alpha LLP')
    fireEvent.click(screen.getByTestId('org-create'))
    set('Code', 'LE9')
    set('Name', 'New LLP')
    set('BIN', '111111111111')
    fireEvent.click(screen.getByTestId('org-save'))
    await expectModuleBanner()
    expect(screen.getByLabelText(/^Name(?! in)/i)).toHaveValue('New LLP')
    expect(screen.getByLabelText(/^Code/)).toHaveValue('LE9')
  })

  it('sites', async () => {
    fakeServer(clientMock, DATA, notFound)
    renderOrg('/admin/org/sites')
    await screen.findByText('Main')
    fireEvent.click(screen.getByTestId('org-create'))
    set('Code', 'S9')
    set('Name', 'North')
    await choose('legal_entity_id', 'le-1')
    fireEvent.click(screen.getByTestId('org-save'))
    await expectModuleBanner()
    expect(screen.getByLabelText(/^Name(?! in)/i)).toHaveValue('North')
  })

  // T-4554 settled the create 404 of a unit: it has one banner of its own, the missing-reference text
  it('units keep the missing-reference banner of T-4554', async () => {
    fakeServer(clientMock, DATA, notFound)
    renderOrg('/admin/org/units')
    await screen.findByText('Unit U1')
    fireEvent.click(screen.getByTestId('org-create'))
    set('Code', 'R')
    set('Name', 'Root')
    await choose('legal_entity_id', 'le-1')
    await choose('site_id', 's-1')
    fireEvent.click(screen.getByTestId('org-save'))
    expect(await screen.findByRole('alert')).toHaveTextContent(orgMessages.en['org.units.refMissingError'])
    expect(screen.getAllByRole('alert')).toHaveLength(1)
    expect(screen.getByTestId('org-save')).toBeInTheDocument()
    expect(screen.getByLabelText(/^Name(?! in)/i)).toHaveValue('Root')
  })

  it('positions', async () => {
    fakeServer(clientMock, DATA, notFound)
    renderOrg('/admin/org/positions', withEmployeesAtom)
    await screen.findByText('Pos P1')
    fireEvent.click(screen.getByTestId('org-create'))
    set('Code', 'P9')
    set('Name', 'Nine')
    await choose('org_unit_id', 'u-1')
    fireEvent.click(screen.getByTestId('org-save'))
    await expectModuleBanner()
    expect(screen.getByLabelText(/^Name(?! in)/i)).toHaveValue('Nine')
  })

  it('employees', async () => {
    fakeServer(clientMock, DATA, notFound)
    renderOrg('/admin/org/employees', withEmployeesAtom)
    await screen.findByText('Emp E1')
    fireEvent.click(screen.getByTestId('org-create'))
    set('Personnel number', 'E9')
    set('Full name', 'Nine Nines')
    await choose('org_unit_id', 'u-1')
    fireEvent.click(screen.getByTestId('org-save'))
    await expectModuleBanner()
    expect(screen.getByLabelText(/^Full name/)).toHaveValue('Nine Nines')
  })
})

describe('edit answered 404 (record gone)', () => {
  it('keeps the form open with the not-found text until the user closes it', async () => {
    fakeServer(clientMock, DATA, notFound)
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByText('Alpha LLP'))
    set('Name', 'Alpha 2')
    fireEvent.click(screen.getByTestId('org-save'))
    expect(await screen.findByRole('alert')).toHaveTextContent(orgMessages.en['org.error.notFound'])
    await waitFor(() => expect(screen.getByTestId('org-save')).toBeInTheDocument())
    expect(screen.getByLabelText(/^Name(?! in)/i)).toHaveValue('Alpha 2')
  })

  it('keeps the panel and the typed values when the reload no longer lists the record, also on a second save', async () => {
    const data = { ...DATA, org_legal_entity: [...DATA.org_legal_entity, rec('le-2', 'org_legal_entity', { code: 'LE2', name: 'Beta LLP', bin: '123456789012' })] }
    fakeServer(clientMock, data, () => {
      data.org_legal_entity = data.org_legal_entity.filter((r) => r.record_id !== 'le-2')
      return notFound()
    })
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByText('Beta LLP'))
    set('Name', 'Beta 2')
    fireEvent.click(screen.getByTestId('org-save'))
    expect(await screen.findByRole('alert')).toHaveTextContent(orgMessages.en['org.error.notFound'])
    await waitFor(() => expect(screen.queryByText('Beta LLP', { selector: '.lf-tree__row *' })).not.toBeInTheDocument())
    expect(screen.getByLabelText(/^Name(?! in)/i)).toHaveValue('Beta 2')
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(clientMock.patch).toHaveBeenCalledTimes(2))
    expect(await screen.findByRole('alert')).toHaveTextContent(orgMessages.en['org.error.notFound'])
    expect(screen.getByLabelText(/^Name(?! in)/i)).toHaveValue('Beta 2')
  })
})

describe('REQ-961 required fields', () => {
  it('marks the required fields of the create form before the server is asked', async () => {
    fakeServer(clientMock, DATA)
    renderOrg('/admin/org/legal-entities')
    await screen.findByText('Alpha LLP')
    fireEvent.click(screen.getByTestId('org-create'))
    const form = screen.getByRole('form')
    // the server refuses a legal company without a code, a name and a BIN: the three carry the mark
    expect(within(form).getByLabelText(/^Code/)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^Name(?! in)/i)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^BIN/)).toHaveAttribute('aria-required', 'true')
  })
})
