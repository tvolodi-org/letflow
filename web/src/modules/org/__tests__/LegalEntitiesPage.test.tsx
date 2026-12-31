// @vitest-environment jsdom
/** L1, W1 — GH 3609 / REQ-669: the legal companies screen (list, switch, create, edit, retire). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { fakeServer, problem, queryBodies, rec, renderOrg, writeCalls } from './orgTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-org' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const ACTIVE = rec('le-1', 'org_legal_entity', { code: 'LE1', name: 'Alpha LLP', bin: '123456789012' })
const RETIRED = { ...rec('le-2', 'org_legal_entity', { code: 'LE2', name: 'Old LLP', bin: '210987654321' }), field_values: { code: 'LE2', name: 'Old LLP', bin: '210987654321', active: false } }

beforeEach(() => {
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
})
afterEach(() => cleanup())

/** A write whose answer never comes: the write runs and the Save is disabled while it runs. */
function neverAnswers(): Promise<never> {
  return new Promise<never>(() => {
    // the server holds the answer; the test ends with the write still running
  })
}

describe('L1 list', () => {
  it('queries active, not deleted rows first and the retired ones after the switch', async () => {
    fakeServer(clientMock, { org_legal_entity: [ACTIVE, RETIRED] })
    renderOrg('/admin/org/legal-entities')
    expect(await screen.findByText('Alpha LLP')).toBeInTheDocument()
    expect(screen.queryByText('Old LLP')).not.toBeInTheDocument()
    const first = queryBodies(clientMock, 'org_legal_entity')[0]
    expect(first['filters']).toEqual(
      expect.arrayContaining([
        { field: 'active', op: 'eq', value: true },
        { field: 'deleted', op: 'eq', value: false },
      ]),
    )
    fireEvent.click(screen.getByRole('checkbox', { name: 'Show retired' }))
    expect(await screen.findByText('Old LLP')).toBeInTheDocument()
    const last = queryBodies(clientMock, 'org_legal_entity').at(-1) as { filters: { field: string }[] }
    expect(last.filters.some((f) => f.field === 'active')).toBe(false)
  })
})

describe('W1 writes', () => {
  it('create, edit and retire send exactly the accepted keys and reload the list', async () => {
    fakeServer(clientMock, { org_legal_entity: [ACTIVE] })
    renderOrg('/admin/org/legal-entities')
    await screen.findByText('Alpha LLP')
    const listCalls = () => queryBodies(clientMock, 'org_legal_entity').length

    fireEvent.click(screen.getByTestId('org-create'))
    expect(screen.getByLabelText(/^Code/)).toHaveAccessibleDescription(/Cannot be changed after saving/)
    fireEvent.change(screen.getByLabelText(/^Code/), { target: { value: 'LE9' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'New LLP' } })
    fireEvent.change(screen.getByLabelText(/^BIN/), { target: { value: '111111111111' } })
    const before = listCalls()
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(1))
    let call = writeCalls(clientMock)[0]
    expect(call.method).toBe('POST')
    expect(call.path).toBe('/api/v1/modules/org/legal-entities')
    expect(Object.keys(call.body).sort()).toEqual(['bin', 'code', 'idempotency_key', 'name'])
    expect(call.body['idempotency_key']).toBeTruthy()
    await waitFor(() => expect(listCalls()).toBeGreaterThan(before))
    await waitFor(() => expect(screen.queryByRole('form')).not.toBeInTheDocument())

    // the record opens in the detail panel (no modal): click its row
    fireEvent.click(screen.getByText('Alpha LLP'))
    expect(screen.getByLabelText(/^Code/)).toHaveAttribute('readonly')
    expect(screen.getByLabelText(/^Code/)).toHaveAccessibleDescription(/Cannot be changed after saving/)
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'Alpha 2' } })
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(2))
    call = writeCalls(clientMock)[1]
    expect(call.method).toBe('PATCH')
    expect(call.path).toBe('/api/v1/modules/org/legal-entities/le-1')
    expect(Object.keys(call.body).sort()).toEqual(['bin', 'idempotency_key', 'name'])

    fireEvent.click(screen.getByRole('button', { name: 'Retire' }))
    fireEvent.click(await screen.findByTestId('confirm-dialog-confirm'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(3))
    call = writeCalls(clientMock)[2]
    expect(call.path).toBe('/api/v1/modules/org/legal-entities/le-1/retire')
    expect(Object.keys(call.body)).toEqual(['idempotency_key'])
    for (const c of writeCalls(clientMock)) expect(Object.keys(c.body).some((k) => k.includes('tenant'))).toBe(false)
  })

  it('blocks an 11-digit BIN on the client without a call', async () => {
    fakeServer(clientMock, { org_legal_entity: [] })
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByTestId('org-create'))
    // the rule of the required fields comes first (REQ-961): the two other required fields are filled,
    // so the press reaches the rule of the shape of the BIN
    fireEvent.change(screen.getByLabelText(/^Code/), { target: { value: 'LE9' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'New LLP' } })
    fireEvent.change(screen.getByLabelText(/^BIN/), { target: { value: '12345678901' } })
    fireEvent.click(screen.getByTestId('org-save'))
    expect(await screen.findByText('The BIN must be 12 digits.')).toBeInTheDocument()
    expect(writeCalls(clientMock)).toHaveLength(0)
  })
})



describe('REQ-961 required fields', () => {
  it('marks the three required fields and never leaves the Save inert', async () => {
    fakeServer(clientMock, { org_legal_entity: [] })
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByTestId('org-create'))
    const form = screen.getByRole('form')
    // the server refuses a legal company without a code, a name and a BIN: the three carry the mark
    expect(within(form).getByLabelText(/^Code/)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^Name/)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^BIN/)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^Code/).closest('.lf-field')?.querySelector('.lf-label__req')).toHaveAttribute('aria-hidden', 'true')
    // the requisites of the company are optional on the server and the form holds more optional fields
    // than required ones, so no field of it says 'optional'
    expect(within(form).queryByText('optional')).toBeNull()
    // the Save is not disabled on an empty form, and a press on it writes nothing
    expect(screen.getByTestId('org-save')).not.toBeDisabled()
    fireEvent.click(screen.getByTestId('org-save'))
    expect(writeCalls(clientMock)).toHaveLength(0)
    // the focus is on the first wrong field and its error names it
    const code = within(form).getByLabelText(/^Code/)
    expect(document.activeElement).toBe(code)
    const describedBy = code.getAttribute('aria-describedby')
    expect(document.getElementById(describedBy ?? '')?.textContent).toContain('Code: enter a value')
    // the form declares seven fields (three required, four optional), so the summary of the long form
    // stands at its top with one entry per wrong field
    const summary = await screen.findByTestId('form-error-summary')
    expect(summary).toHaveTextContent('Fix 3 fields to save')
    expect(within(summary).getByText('Code: enter a value')).toBeInTheDocument()
  })

  it('disables the Save while the save runs', async () => {
    // The server holds the answer: the write runs, and the Save is disabled while it runs.
    fakeServer(clientMock, { org_legal_entity: [] }, () => neverAnswers())
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByTestId('org-create'))
    fireEvent.change(screen.getByLabelText(/^Code/), { target: { value: 'LE9' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'New LLP' } })
    fireEvent.change(screen.getByLabelText(/^BIN/), { target: { value: '111111111111' } })
    expect(screen.getByTestId('org-save')).not.toBeDisabled()
    fireEvent.click(screen.getByTestId('org-save'))
    // the write is running: the Save is disabled and the form says that it is saving
    await waitFor(() => expect(screen.getByTestId('org-save')).toBeDisabled())
    expect(within(screen.getByRole('form')).getByTestId('form-actions-hint')).toHaveTextContent('Saving…')
    expect(writeCalls(clientMock)).toHaveLength(1)
  })

  it('a field the server refused carries an error that names the field', async () => {
    fakeServer(clientMock, { org_legal_entity: [] }, () => {
      throw problem(422, { reason: 'field_invalid', field: 'name' })
    })
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByTestId('org-create'))
    fireEvent.change(screen.getByLabelText(/^Code/), { target: { value: 'LE9' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'New LLP' } })
    fireEvent.change(screen.getByLabelText(/^BIN/), { target: { value: '111111111111' } })
    fireEvent.click(screen.getByTestId('org-save'))
    expect(await screen.findByText('Name: A value is not valid.')).toBeInTheDocument()
    // the banner of the write keeps the generic word: it speaks about the write, not about one field
    expect(screen.getByRole('alert')).toHaveTextContent('A value is not valid.')
  })
})

describe('T-5357 the requisites of a legal company', () => {
  const FULL = rec('le-1', 'org_legal_entity', {
    code: 'LE1',
    name: 'Alpha LLP',
    bin: '123456789012',
    legal_address: 'Invented street 1',
    bank_name: 'Invented Bank',
    bank_account: 'KZ000000000000000000',
    contact_email: 'office@example.test',
  })

  it('shows the stored values, sends only the changed one and sends an emptied one as empty', async () => {
    fakeServer(clientMock, { org_legal_entity: [FULL] })
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByText('Alpha LLP'))
    expect(screen.getByLabelText('Legal address')).toHaveValue('Invented street 1')
    expect(screen.getByLabelText('Bank')).toHaveValue('Invented Bank')
    expect(screen.getByLabelText('Bank account (IBAN)')).toHaveValue('KZ000000000000000000')
    expect(screen.getByLabelText('Contact e-mail')).toHaveValue('office@example.test')
    fireEvent.change(screen.getByLabelText('Bank'), { target: { value: '' } })
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(1))
    const body = writeCalls(clientMock)[0].body
    expect(Object.keys(body).sort()).toEqual(['bank_name', 'bin', 'idempotency_key', 'name'])
    expect(body['bank_name']).toBe('')
  })

  it('sends the filled requisites of a new company', async () => {
    fakeServer(clientMock, { org_legal_entity: [] })
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByTestId('org-create'))
    fireEvent.change(screen.getByLabelText(/^Code/), { target: { value: 'LE9' } })
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'New LLP' } })
    fireEvent.change(screen.getByLabelText(/^BIN/), { target: { value: '111111111111' } })
    fireEvent.change(screen.getByLabelText('Contact e-mail'), { target: { value: ' new@example.test ' } })
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(1))
    const body = writeCalls(clientMock)[0].body
    expect(body['contact_email']).toBe('new@example.test')
    expect(body).not.toHaveProperty('bank_name')
  })

  it('refuses an e-mail without the address shape and calls nothing', async () => {
    fakeServer(clientMock, { org_legal_entity: [FULL] })
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByText('Alpha LLP'))
    fireEvent.change(screen.getByLabelText('Contact e-mail'), { target: { value: 'office' } })
    fireEvent.click(screen.getByTestId('org-save'))
    expect(await screen.findByText('Enter the e-mail as name@example.org.')).toBeInTheDocument()
    expect(writeCalls(clientMock)).toHaveLength(0)
  })

  it('marks the requisite the server refuses', async () => {
    fakeServer(clientMock, { org_legal_entity: [FULL] }, () => {
      throw Object.assign(new Error('refused'), {
        status: 422,
        details: { reason: 'field_invalid', field: 'bank_account' },
      })
    })
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByText('Alpha LLP'))
    const account = screen.getByLabelText('Bank account (IBAN)')
    fireEvent.change(account, { target: { value: 'KZ1' } })
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(screen.getByLabelText('Bank account (IBAN)')).toHaveAttribute('aria-invalid', 'true'))

  })
})

describe('T-5364 the new requisites of a legal company', () => {
  it('says under each language field what prints when it is empty, and under no other', async () => {
    fakeServer(clientMock, { org_legal_entity: [ACTIVE] })
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByText('Alpha LLP'))
    const hint = /Printed documents use it\. If empty, the main value is printed\./
    for (const name of [
      'Full name in Kazakh',
      'Full name in Russian',
      'Legal address in Kazakh',
      'Legal address in Russian',
    ])
      expect(screen.getByLabelText(name)).toHaveAccessibleDescription(hint)
    expect(screen.getAllByText(hint)).toHaveLength(4)
  })

  it('shows the section and sends the new fields; the server may refuse one of them', async () => {
    fakeServer(clientMock, { org_legal_entity: [ACTIVE] }, () => {
      throw Object.assign(new Error('refused'), {
        status: 422,
        details: { reason: 'field_invalid', field: 'bank_bik' },
      })
    })
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByText('Alpha LLP'))
    expect(screen.getByRole('heading', { name: 'Requisites' })).toBeInTheDocument()
    fireEvent.change(screen.getByLabelText('Full name in Kazakh'), { target: { value: 'Alpha ZhShS' } })
    fireEvent.change(screen.getByLabelText('Full name in Russian'), { target: { value: 'TOO Alpha' } })
    fireEvent.change(screen.getByLabelText('Post code'), { target: { value: '050000' } })
    fireEvent.change(screen.getByLabelText('Legal address in Kazakh'), { target: { value: 'Invented 1' } })
    fireEvent.change(screen.getByLabelText('Legal address in Russian'), { target: { value: 'Invented 2' } })
    fireEvent.change(screen.getByLabelText('Bank BIC'), { target: { value: 'X' } })
    fireEvent.click(screen.getByTestId('org-save'))
    await waitFor(() => expect(writeCalls(clientMock)).toHaveLength(1))
    expect(Object.keys(writeCalls(clientMock)[0].body).sort()).toEqual([
      'bank_bik',
      'bin',
      'idempotency_key',
      'legal_address_kk',
      'legal_address_ru',
      'name',
      'name_kk',
      'name_ru',
      'post_code',
    ])
    await waitFor(() => expect(screen.getByLabelText('Bank BIC')).toHaveAttribute('aria-invalid', 'true'))
  })
})
