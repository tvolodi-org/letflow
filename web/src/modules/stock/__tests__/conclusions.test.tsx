// @vitest-environment jsdom
/** BP-STOCK-57 slice S4: the conclusions register, list side and read view (network mocked). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { fakeMasters, pickOption, problem, renderStock, withAll } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const PATH = '/admin/stock/conclusions'
const URL = '/api/v1/modules/stock/conclusions'
const ENDING = { id: 'c1', number: 'KZ-17', conclusion_date: '2026-01-10', name: 'KZ-17 от 10.01.2026', kind: 'export', tnved_code: '8413', valid_from: '2026-01-10', valid_to: '2027-01-05', state: 'registered', validity: 'ending', item_count: 2 }
const DRAFT = { ...ENDING, id: 'c2', number: 'KZ-18', name: 'KZ-18 от 11.01.2026', kind: 'import', state: 'draft', validity: null, item_count: 0 }
const VIEW = {
  ...ENDING, issued_by: 'Ministry', note: 'For the pumps',
  items: [
    { id: 'i1', code: 'P-1', name: 'Pump', unit: 'pcs', active: true },
    { id: 'i2', code: 'P-2', name: 'Old pump', unit: 'pcs', active: false },
  ],
}

function serve(rows: unknown[], total = rows.length) {
  clientMock.get.mockImplementation(async (path: string) => (path === URL ? { rows, total } : VIEW))
}
const listCalls = () => clientMock.get.mock.calls.filter(([p]) => p === URL).map(([, params]) => params as Record<string, string>)
const choose = (label: string, value: string) => fireEvent.change(screen.getByLabelText(label), { target: { value } })

beforeEach(() => {
  clientMock.get.mockReset()
  clientMock.post.mockReset()
  fakeMasters(clientMock)
  serve([ENDING, DRAFT])
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => cleanup())

describe('list', () => {
  it('asks for the default order and shows kind, code, state, validity, item count and the total', async () => {
    renderStock(PATH)
    const table = await screen.findByRole('table')
    const row = (await within(table).findByText('KZ-17 от 10.01.2026')).closest('tr')!
    for (const text of ['Export', '8413', 'Registered', 'Ending', '2']) expect(within(row).getByText(text)).toBeInTheDocument()
    expect(within(within(table).getByText('KZ-18 от 11.01.2026').closest('tr')!).getByText('Draft')).toBeInTheDocument()
    expect(listCalls()[0]).toEqual({ sort: 'valid_to', dir: 'asc', page: '1', limit: '50' })
    expect(screen.getByTestId('conclusions-count')).toHaveTextContent('Found: 2')
    expect(screen.queryByTestId('pagination-controls')).toBeNull()
  })

  it.each([
    ['Kind', 'import', 'kind'],
    ['State', 'cancelled', 'state'],
    ['State', 'all', 'state'],
    ['Validity', 'expired', 'validity'],
    ['Item', 'i2', 'item'],
    ['Sort by', 'number', 'sort'],
    ['Order', 'desc', 'dir'],
  ])('%s = %s is sent as %s', async (label, value, key) => {
    renderStock(PATH)
    await screen.findByText('KZ-18 от 11.01.2026')
    await screen.findByTestId('stock-picker-conclusion-filter-item-input')
    // REQ-965: the item filter is the shared picker; its option is chosen from its list.
    if (label === 'Item') await pickOption('stock-picker-conclusion-filter-item', value)
    else choose(label, value)
    await waitFor(() => expect(listCalls().at(-1)?.[key]).toBe(value))
  })

  it('the `All` of the item filter stays in the list when the user types (REQ-965)', async () => {
    renderStock(PATH)
    const filter = await screen.findByTestId('stock-picker-conclusion-filter-item-input')
    // The filter holds an item; the user types to narrow the list of the records down.
    await pickOption('stock-picker-conclusion-filter-item', 'i1')
    fireEvent.focus(filter)
    fireEvent.change(filter, { target: { value: 'bolt' } })
    // The `All` of the filter is still in the list: the user goes back to it without clearing the field.
    expect(screen.getByTestId('stock-picker-conclusion-filter-item-option-')).toBeInTheDocument()
    expect(screen.getByTestId('stock-picker-conclusion-filter-item-option-i1')).toBeInTheDocument()
  })

  it('sends the trimmed search text', async () => {
    renderStock(PATH)
    fireEvent.change(await screen.findByLabelText('Search'), { target: { value: '  8413 ' } })
    await waitFor(() => expect(listCalls().at(-1)?.['search']).toBe('8413'))
  })

  it('pages a longer list and goes back to page 1 when a filter changes', async () => {
    serve([ENDING], 120)
    renderStock(PATH)
    fireEvent.click(await screen.findByRole('button', { name: 'Next' }))
    await waitFor(() => expect(listCalls().at(-1)?.['page']).toBe('2'))
    choose('Kind', 'export')
    await waitFor(() => expect(listCalls().at(-1)).toMatchObject({ kind: 'export', page: '1' }))
    expect(listCalls().some((p) => p['kind'] === 'export' && p['page'] !== '1')).toBe(false)
  })
})

describe('empty and error states', () => {
  it('first use: says there are no conclusions, with no dead button', async () => {
    serve([])
    renderStock(PATH, withAll)
    expect(await screen.findByText('No conclusions yet')).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'Clear filters' })).toBeNull()
  })

  it('a filter without matches offers to clear the filters', async () => {
    serve([])
    renderStock(PATH)
    await screen.findByText('No conclusions yet')
    choose('Kind', 'import')
    // T-5428: the screen has two buttons named "Clear filters" now - the one of the shared FilterBar in the
    // bar and the one of the empty state. The empty state is the one this test means.
    fireEvent.click(await screen.findByTestId('conclusions-empty-clear'))
    expect(await screen.findByText('No conclusions yet')).toBeInTheDocument()
    expect(screen.getByLabelText('Kind')).toHaveValue('')
  })

  it('a scoped reader (404) gets the not-available banner without a retry', async () => {
    clientMock.get.mockRejectedValue(problem(404))
    renderStock(PATH)
    await waitFor(() => expect(document.querySelector('.lf-banner')).not.toBeNull())
    expect(screen.queryByRole('button', { name: /retry|try again/i })).toBeNull()
  })
})

describe('read view', () => {
  it('opens the conclusion the address names, with its facts and items, and has no print action', async () => {
    renderStock(`${PATH}/c1`, withAll)
    expect(await screen.findByTestId('detail-header')).toHaveTextContent('KZ-17 от 10.01.2026')
    expect(clientMock.get).toHaveBeenCalledWith(`${URL}/c1`)
    const details = screen.getByTestId('detail-tab-panel-details')
    for (const text of ['Ministry', 'For the pumps', '8413']) expect(within(details).getByText(text)).toBeInTheDocument()
    fireEvent.click(screen.getByRole('tab', { name: /Items/ }))
    const items = screen.getByTestId('detail-tab-panel-items')
    expect(within(items).getByText('P-1')).toBeInTheDocument()
    expect(within(within(items).getByText('P-2').closest('tr')!).getByText('Inactive')).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: /print/i })).toBeNull()
  })

  it('a row click moves the address to that conclusion', async () => {
    renderStock(`${PATH}/c1`)
    fireEvent.click(await screen.findByText('KZ-18 от 11.01.2026'))
    await waitFor(() => expect(clientMock.get).toHaveBeenCalledWith(`${URL}/c2`))
  })
})
