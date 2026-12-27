// @vitest-environment jsdom
/** L2, W2 — GH 3609 / REQ-669: the sites screen. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { fakeServer, queryBodies, rec, renderOrg, renderOrgPage, withoutAtom, writeCalls } from './orgTestKit'
import { orgMessages } from '../orgMessages'
import SitesPage from '../SitesPage'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-org' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

/** The hint of a field: the element the control names with aria-describedby. */
const hintOf = (control: HTMLElement): HTMLElement | null => {
  const id = control.getAttribute('aria-describedby')
  return id === null ? null : document.getElementById(id)
}

/** The fake server that answers the list of the legal companies with the given state and every other
 *  list with no rows: `never` leaves the query in flight, `failed` makes it fail. */
const companiesInState = (state: 'never' | 'failed') => {
  clientMock.post.mockImplementation(async (path: string, body: Record<string, unknown>) => {
    if (path !== '/api/v1/entities/query') return {}
    if (body['entity_type'] === 'org_legal_entity') {
      if (state === 'never') return new Promise(() => undefined)
      throw { status: 500, message: 'x', code: '500' }
    }
    return { items: [], next_cursor: null }
  })
}

const COMPANY = rec('le-1', 'org_legal_entity', { code: 'LE1', name: 'Alpha LLP', bin: '123456789012' })
const OLD_COMPANY = { ...rec('le-2', 'org_legal_entity', { code: 'LE2', name: 'Old LLP' }), field_values: { code: 'LE2', name: 'Old LLP', active: false } }
const SITE = rec('s-1', 'org_site', { code: 'S1', name: 'Main site', legal_entity_id: 'le-1' })
const RETIRED_SITE = { ...rec('s-2', 'org_site', {}), field_values: { code: 'S2', name: 'Closed site', legal_entity_id: 'le-2', active: false } }

beforeEach(() => {
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
})
afterEach(() => cleanup())

describe('L2 list', () => {
  it('shows active sites with the company name and the retired ones after the switch', async () => {
    fakeServer(clientMock, { org_site: [SITE, RETIRED_SITE], org_legal_entity: [COMPANY, OLD_COMPANY] })
    renderOrg('/admin/org/sites')
    fireEvent.click(await screen.findByText('Main site'))
    expect(within(screen.getByTestId('detail-header')).getByText('Alpha LLP')).toBeInTheDocument()
    expect(screen.queryByText('Closed site')).not.toBeInTheDocument()
    expect(queryBodies(clientMock, 'org_site')[0]['filters']).toEqual(
      expect.arrayContaining([{ field: 'active', op: 'eq', value: true }]),
    )
    fireEvent.click(screen.getByRole('checkbox', { name: 'Show retired' }))
    fireEvent.click(await screen.findByText('Closed site'))
    expect(within(screen.getByTestId('detail-header')).getByText('Old LLP')).toBeInTheDocument()
    // a retired record is shown read-only: no Save, no Retire
    expect(screen.queryByTestId('org-save')).not.toBeInTheDocument()
    expect(screen.queryByTestId('org-retire')).not.toBeInTheDocument()
  })
})

describe('REQ-959 empty picker of the company', () => {
  it('says what is missing, links to the screen that creates it and blocks the Save', async () => {
    fakeServer(clientMock, { org_site: [], org_legal_entity: [] })
    renderOrg('/admin/org/sites')
    fireEvent.click(await screen.findByTestId('org-empty-create'))
    const empty = await screen.findByTestId('select-empty-state')
    expect(empty).toHaveTextContent('There is no legal company to choose.')
    expect(empty).toHaveTextContent('A site belongs to a legal company.')
    const link = within(empty).getByRole('link', { name: 'Create a legal company' })
    expect(link).toHaveAttribute('href', '/admin/org/legal-entities')
    // the Save is blocked and the field says why
    expect(screen.getByTestId('org-save')).toBeDisabled()
  })

  it('the Save is blocked while the company is not picked, and the field names what is needed', async () => {
    fakeServer(clientMock, { org_site: [], org_legal_entity: [COMPANY] })
    renderOrg('/admin/org/sites')
    fireEvent.click(await screen.findByTestId('org-empty-create'))
    await screen.findByLabelText(/^Legal company/)
    expect(screen.getByTestId('org-save')).toBeDisabled()
    expect(screen.getByText(orgMessages.en['org.sites.refMissing'])).toBeInTheDocument()
    // a company to pick: the empty picker is not drawn
    expect(screen.queryByTestId('select-empty-state')).not.toBeInTheDocument()
  })

  it('the link is drawn only for a person who may create a legal company', async () => {
    // the only legal company of the tenant is retired: the picker has nothing to choose
    fakeServer(clientMock, { org_site: [SITE], org_legal_entity: [OLD_COMPANY] })
    // the guard of the route of the screen needs the atom that gates the link, so the case reads the
    // screen itself and opens the read-only detail of the site
    renderOrgPage(<SitesPage />, withoutAtom)
    fireEvent.click(await screen.findByText('Main site'))
    const empty = await screen.findByTestId('select-empty-state')
    // the text does not change with the role
    expect(empty).toHaveTextContent('There is no legal company to choose.')
    expect(empty).toHaveTextContent('A site belongs to a legal company.')
    // without OrgStructureWrite the link to the screen that creates it is not drawn
    expect(within(empty).queryByRole('link')).not.toBeInTheDocument()
  })

  it('the picker does not say that a company is missing while its list loads', async () => {
    companiesInState('never')
    renderOrg('/admin/org/sites')
    fireEvent.click(await screen.findByTestId('org-create'))
    const picker = await screen.findByLabelText(/^Legal company/)
    // a list that loads is not an empty list: no empty state and no link
    expect(screen.queryByTestId('select-empty-state')).not.toBeInTheDocument()
    // the field says that the list is not ready
    expect(hintOf(picker)).toHaveTextContent(orgMessages.en['org.common.loading'])
    expect(screen.getByTestId('org-save')).toBeDisabled()
  })

  it('the picker does not say that a company is missing after its list failed', async () => {
    companiesInState('failed')
    renderOrg('/admin/org/sites')
    fireEvent.click(await screen.findByTestId('org-create'))
    const picker = await screen.findByLabelText(/^Legal company/)
    // a list that failed is not an empty list: no empty state and no link
    expect(screen.queryByTestId('select-empty-state')).not.toBeInTheDocument()
    expect(hintOf(picker)).toHaveTextContent(orgMessages.en['org.common.loadError'])
    expect(screen.getByTestId('org-save')).toBeDisabled()
  })
})

describe('W2 writes', () => {
  it('create, edit and retire send the accepted keys; the picker offers active companies only', async () => {
    fakeServer(clientMock, { org_site: [SITE], org_legal_entity: [COMPANY, OLD_COMPANY] })
    renderOrg('/admin/org/sites')
    await screen.findByText('Main site')

    fireEvent.click(screen.getByTestId('org-create'))
    const picker = screen.getByLabelText(/^Legal company/) as HTMLSelectElement
    expect([...picker.options].map((o) => o.textContent)).toEqual(['Choose...', 'Alpha LLP'])
    expect(screen.getByLabelText(/^Code/)).toHaveAccessibleDescription(/Cannot be changed after saving/)
    fireEvent.change(screen.getByLabelText(/^Code/), { target: { value: 'S9' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'North' } })
    fireEvent.change(picker, { target: { value: 'le-1' } })
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(1))
    let call = writeCalls(clientMock)[0]
    expect(call.path).toBe('/api/v1/modules/org/sites')
    expect(Object.keys(call.body).sort()).toEqual(['code', 'idempotency_key', 'legal_entity_id', 'name'])
    expect(call.body['legal_entity_id']).toBe('le-1')

    await waitFor(() => expect(screen.queryByRole('form')).not.toBeInTheDocument())
    fireEvent.click(screen.getByText('Main site'))
    expect(screen.getByLabelText(/^Code/)).toHaveAccessibleDescription(/Cannot be changed after saving/)
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'Main 2' } })
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(2))
    call = writeCalls(clientMock)[1]
    expect(call.method).toBe('PATCH')
    expect(call.path).toBe('/api/v1/modules/org/sites/s-1')
    expect(Object.keys(call.body).sort()).toEqual(['idempotency_key', 'legal_entity_id', 'name'])

    fireEvent.click(screen.getByRole('button', { name: 'Retire' }))
    fireEvent.click(await screen.findByTestId('confirm-dialog-confirm'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(3))
    expect(writeCalls(clientMock)[2].path).toBe('/api/v1/modules/org/sites/s-1/retire')
  })
})

describe('REQ-961 required fields', () => {
  it('marks the three required fields and names no optional field', async () => {
    fakeServer(clientMock, { org_site: [], org_legal_entity: [COMPANY] })
    renderOrg('/admin/org/sites')
    fireEvent.click(await screen.findByTestId('org-create'))
    const form = screen.getByRole('form')
    // the server refuses a site without a code, a name and a legal company
    expect(within(form).getByLabelText(/^Code/)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^Name/)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^Legal company/)).toHaveAttribute('aria-required', 'true')
    // the form holds three required fields and no optional one, so no field says it
    expect(within(form).queryByText('optional')).toBeNull()
  })
})
