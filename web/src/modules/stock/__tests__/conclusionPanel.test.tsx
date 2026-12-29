// @vitest-environment jsdom
/** BP-STOCK-57 slice S5: the form, the actions and the History tab of the conclusions panel (network mocked). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { MASTERS, fakeMasters, pickOption, rec, refusal, renderStock, withAll, withAtom, withPost, withReverse } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const PATH = '/admin/stock/conclusions'
const URL = '/api/v1/modules/stock/conclusions'
const FIELDS = { number: 'KZ-17', conclusion_date: '2026-01-10', kind: 'export', tnved_code: '8413', valid_from: '2026-01-10', valid_to: '2027-01-05', issued_by: 'Ministry', note: 'For the pumps' }
const view = (state: string) => ({
  ...FIELDS, id: 'c1', name: 'KZ-17 от 10.01.2026', state, validity: null,
  items: [
    { id: 'i1', code: 'P-1', name: 'Pump', unit: 'pcs', active: true },
    { id: 'i9', code: 'P-9', name: 'Old pump', unit: 'pcs', active: false },
  ],
  history: [{ action: 'created', at: '2026-01-10T05:00:00Z', actor_name: 'Aigul B.' }],
})
function serve(state: string) {
  clientMock.get.mockImplementation(async (path: string) => (path === URL ? { rows: [], total: 0 } : view(state)))
}
const click = (name: string) => fireEvent.click(screen.getByRole('button', { name }))
const openAs = async (state: string, access = withAll) => {
  serve(state)
  renderStock(`${PATH}/c1`, access)
  await screen.findByTestId('detail-header')
}

beforeEach(() => {
  for (const f of Object.values(clientMock)) f.mockReset()
  fakeMasters(clientMock)
  const masters = clientMock.post.getMockImplementation()!
  clientMock.post.mockImplementation(async (path: string, body: unknown) => (path.startsWith(URL) ? { id: 'c1' } : masters(path, body)))
  clientMock.put.mockResolvedValue({ id: 'c1' })
  clientMock.delete.mockResolvedValue(undefined)
  serve('draft')
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => cleanup())

describe('new and draft', () => {
  it('New opens the form; Save draft creates with the typed fields and the picked item', async () => {
    renderStock(PATH, withPost)
    fireEvent.click((await screen.findAllByRole('button', { name: 'New conclusion' }))[0])
    const form = within(await screen.findByTestId('conclusion-form'))
    fireEvent.change(form.getByLabelText('Number'), { target: { value: 'N-1' } })
    for (const [label, value] of [['Conclusion date', '2026-02-01'], ['Valid from', '2026-02-02'], ['Valid to', '2027-02-02']]) {
      fireEvent.change(form.getByLabelText(label), { target: { value } })
    }
    fireEvent.change(form.getByLabelText('Kind of conclusion'), { target: { value: 'import' } })
    fireEvent.change(form.getByLabelText(/TN VED code/), { target: { value: '8481' } })
    await pickOption('stock-picker-conclusion-item', 'i2')
    click('Save draft')
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(URL, {
      number: 'N-1', conclusion_date: '2026-02-01', kind: 'import', tnved_code: '8481', valid_from: '2026-02-02', valid_to: '2027-02-02', issued_by: '', note: '', items: ['i2'],
    }))
    await waitFor(() => expect(clientMock.get).toHaveBeenCalledWith(`${URL}/c1`))
  })

  it('the row of the draft shows the item the way the picker above it shows it (REQ-965)', async () => {
    // The masters of this case carry codes: the display of the item is the code and the name apart.
    fakeMasters(clientMock, {
      ...MASTERS,
      catalog_item: [rec('i1', { code: 'ITM-1', name: 'Bolt M8', base_uom_id: 'm1' }), rec('i2', { code: 'ITM-2', name: 'Nut M8', base_uom_id: 'm1' })],
    })
    const masters = clientMock.post.getMockImplementation()!
    clientMock.post.mockImplementation(async (path: string, body: unknown) => (path.startsWith(URL) ? { id: 'c1' } : masters(path, body)))
    renderStock(PATH, withPost)
    fireEvent.click((await screen.findAllByRole('button', { name: 'New conclusion' }))[0])
    const form = within(await screen.findByTestId('conclusion-form'))
    await pickOption('stock-picker-conclusion-item', 'i2')
    // The row of the draft reads the item the way the picker shows it: the code, the en dash and the
    // name (rule 17: the item of a conclusion is CODE - Title).
    expect(form.getByText('ITM-2 \u2013 Nut M8')).toBeInTheDocument()
  })

  it('a reader has no New button and reads a draft without a form', async () => {
    await openAs('draft', withAtom)
    expect(screen.queryByRole('button', { name: 'New conclusion' })).toBeNull()
    expect(screen.queryByTestId('conclusion-form')).toBeNull()
  })

  it('Save sends every loaded field and item back, because the PUT replaces the draft', async () => {
    await openAs('draft')
    click('Save draft')
    await waitFor(() => expect(clientMock.put).toHaveBeenCalledWith(`${URL}/c1`, { ...FIELDS, items: ['i1', 'i9'] }))
  })

  it('the draft actions are the shared FormActions row', async () => {
    await openAs('draft')
    for (const name of ['Save draft', 'Register', 'Delete draft']) {
      expect(screen.getByRole('button', { name }).closest('.lf-form__actions')).not.toBeNull()
    }
  })

  it('Register saves what is on the form first, then registers', async () => {
    await openAs('draft')
    fireEvent.click(within(screen.getByText(/P-9 \u2013 Old pump/).closest('tr')!).getByRole('button', { name: 'Remove' }))
    click('Register')
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(`${URL}/c1/register`, {}))
    expect(clientMock.put).toHaveBeenCalledWith(`${URL}/c1`, { ...FIELDS, items: ['i1'] })
  })

  it('Delete asks first and deletes only after the confirmation', async () => {
    await openAs('draft')
    click('Delete draft')
    expect(clientMock.delete).not.toHaveBeenCalled()
    fireEvent.click(within(screen.getByTestId('confirm-dialog')).getByRole('button', { name: 'Delete draft' }))
    await waitFor(() => expect(clientMock.delete).toHaveBeenCalledWith(`${URL}/c1`))
  })
})

describe('Escape and tabs', () => {
  const esc = (from: Element) => fireEvent.keyDown(from, { key: 'Escape' })

  it.each([
    ['the delete dialog', 'draft', 'Delete draft', 'confirm-dialog'],
    ['the cancel dialog', 'registered', 'Cancel conclusion', 'dialog'],
  ])('Escape in %s keeps the record open', async (_where, state, button, dialog) => {
    await openAs(state)
    click(button)
    esc(screen.getByTestId(dialog))
    expect(screen.getByTestId('detail-header')).toBeInTheDocument()
  })

  it('Escape keeps a changed form and closes an unchanged one', async () => {
    await openAs('draft')
    const number = screen.getByLabelText('Number')
    fireEvent.change(number, { target: { value: 'KZ-18' } })
    esc(number)
    expect(screen.getByLabelText('Number')).toHaveValue('KZ-18')
    fireEvent.change(number, { target: { value: 'KZ-17' } })
    esc(number)
    await waitFor(() => expect(screen.queryByTestId('conclusion-form')).toBeNull())
  })

  it('Copy from the History tab opens the new draft on its form', async () => {
    await openAs('cancelled')
    fireEvent.click(screen.getByRole('tab', { name: 'History' }))
    click('Copy to a new draft')
    await screen.findByTestId('conclusion-form')
    clientMock.get.mockImplementation(async (path: string) => (path === URL ? { rows: [], total: 0 } : view('draft')))
    click('Save draft')
    expect(await screen.findByRole('tab', { name: 'Details', selected: true })).toBeInTheDocument()
  })
})

describe('server refusals', () => {
  it('a refused Register shows why and reads the record again, because the PUT before it was committed', async () => {
    await openAs('draft')
    clientMock.post.mockRejectedValueOnce(refusal(422, 'no_items', { field: 'items' }))
    const reads = () => clientMock.get.mock.calls.filter(([path]) => path === `${URL}/c1`).length
    const before = reads()
    click('Register')
    expect(await screen.findByText('Add at least one item to register the conclusion.')).toBeInTheDocument()
    expect(clientMock.post).toHaveBeenCalledWith(`${URL}/c1/register`, {})
    await waitFor(() => expect(reads()).toBeGreaterThan(before))
  })

  it('a refused Delete closes the confirmation and is a message of the whole form', async () => {
    await openAs('draft')
    clientMock.delete.mockRejectedValueOnce(refusal(404))
    click('Delete draft')
    fireEvent.click(within(screen.getByTestId('confirm-dialog')).getByRole('button', { name: 'Delete draft' }))
    expect(await screen.findByText('The conclusion is not available any more.')).toBeInTheDocument()
    expect(screen.queryByTestId('confirm-dialog')).toBeNull()
  })

  it.each([
    [422, 'field_invalid', 'number', 'Enter the number, up to 64 characters.', 'Number'],
    [422, 'field_invalid', 'valid_from', 'Enter the date.', 'Valid from'],
    [422, 'field_invalid', 'kind', 'Choose import or export.', 'Kind'],
    [422, 'field_invalid', 'tnved_code', 'Enter the TN VED code: 4 to 10 digits.', 'TN VED code'],
    [422, 'validity_order', 'valid_to', 'The end date is before the start date.', 'Valid to'],
    [422, 'no_items', 'items', 'Add at least one item to register the conclusion.', 'Add an item'],
    [422, 'item_duplicate', 'items', 'An item can be listed only once.', 'Add an item'],
    [422, 'field_invalid', 'note', 'The text is too long.', 'Note'],
    [409, 'conclusion_duplicate', undefined, 'A conclusion with this number and date is already in the register.', 'Number'],
    [404, undefined, undefined, 'An item is no longer available, or the conclusion was removed. Check the items.', 'Add an item'],
  ])('%s %s at %s', async (status, reason, field, message, label) => {
    clientMock.put.mockRejectedValue(refusal(status, reason, field ? { field } : {}))
    await openAs('draft')
    click('Save draft')
    const text = await screen.findByText(message)
    expect(text.closest('.lf-field')).toHaveTextContent(label)
  })

  it.each([
    [409, 'conclusion_registered', 'The conclusion was changed by someone else. Open it again.'],
    [409, 'definition_not_active', /The register is not ready in this company yet/],
    [403, undefined, 'You do not have the right to do this.'],
    [500, undefined, 'The action failed. Try again.'],
  ])('%s %s is a message of the whole form', async (status, reason, message) => {
    clientMock.put.mockRejectedValue(refusal(status, reason))
    await openAs('draft')
    click('Save draft')
    expect(await screen.findByText(message)).toBeInTheDocument()
  })
})

describe('registered and cancelled', () => {
  it('Cancel sends the reason; a missing reason is shown at the field', async () => {
    await openAs('registered', withReverse)
    click('Cancel conclusion')
    const dialog = within(screen.getByTestId('dialog'))
    clientMock.post.mockRejectedValueOnce(refusal(422, 'reason_required', { field: 'reason' }))
    fireEvent.click(dialog.getByRole('button', { name: 'Cancel conclusion' }))
    expect(await dialog.findByText('Write why the conclusion is cancelled.')).toBeInTheDocument()
    fireEvent.change(dialog.getByLabelText('Reason of cancellation'), { target: { value: 'typing error' } })
    await waitFor(() => expect(dialog.getByRole('button', { name: 'Cancel conclusion' })).toBeEnabled())
    fireEvent.click(dialog.getByRole('button', { name: 'Cancel conclusion' }))
    await waitFor(() => expect(clientMock.post).toHaveBeenLastCalledWith(`${URL}/c1/cancel`, { reason: 'typing error' }))
  })

  it.each([
    ['registered', withPost, ['Edit note', 'Copy to a new draft'], ['Cancel conclusion', 'Delete draft', 'Register']],
    ['registered', withReverse, ['Cancel conclusion'], ['Edit note', 'Copy to a new draft']],
    ['cancelled', withAll, ['Copy to a new draft'], ['Cancel conclusion', 'Edit note', 'Delete draft']],
  ])('%s with %o', async (state, access, shown, hidden) => {
    await openAs(state, access)
    for (const name of shown) expect(screen.getByRole('button', { name })).toBeInTheDocument()
    for (const name of hidden) expect(screen.queryByRole('button', { name })).toBeNull()
    expect(screen.queryByRole('button', { name: /print/i })).toBeNull()
  })

  it('Edit note sends only the two texts a registered conclusion keeps editable', async () => {
    await openAs('registered')
    click('Edit note')
    fireEvent.change(screen.getByLabelText(/^Note/), { target: { value: 'second floor' } })
    click('Save')
    await waitFor(() => expect(clientMock.put).toHaveBeenCalledWith(`${URL}/c1`, { issued_by: 'Ministry', note: 'second floor' }))
  })

  it('Copy opens a new draft with the values and only the active items', async () => {
    await openAs('cancelled')
    click('Copy to a new draft')
    const form = within(await screen.findByTestId('conclusion-form'))
    expect(form.getByLabelText('Number')).toHaveValue('KZ-17')
    click('Save draft')
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(URL, { ...FIELDS, items: ['i1'] }))
  })

  it('the History tab names who did what', async () => {
    await openAs('registered')
    fireEvent.click(screen.getByRole('tab', { name: 'History' }))
    const panel = within(screen.getByTestId('detail-tab-panel-history'))
    for (const text of ['Entered', 'Aigul B.']) expect(panel.getByText(text)).toBeInTheDocument()
  })
})
