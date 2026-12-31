// @vitest-environment jsdom
/** REQ-968 slice 2: the four filters of the balances screen that hold a record are the shared
 *  search-and-choose picker (the item, the place, the department and the responsible). The lot filter
 *  keeps the plain list: a lot has a code and no name. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { noUuidOnScreen } from '@/test-utils/noUuidInDom'
import { choose, openPicker, optionIds, parentsLines, pickerInput, shownRows, typeTerm } from './balancesPickerDriver'
import { BAL, fakeMasters, renderStock, rec } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-balances' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), getBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

/** The masters of the family with a code and a name each (a place in a tree, under another place). */
const MASTERS = {
  catalog_item: [rec('i1', { code: 'IT-9', name: 'Bolt M8' }), rec('i2', { code: 'IT-10', name: 'Nut M8' })],
  location_node: [
    rec('l1', { code: 'LOC-1', name: 'Cold store' }),
    rec('l2', { code: 'LOC-2', name: 'Zone A', parent_id: 'l1' }),
  ],
  org_unit: [rec('u1', { code: 'WH-01', name: 'Main store' })],
  org_employee: [rec('e1', { code: 'E-01', full_name: 'Aigul B.' })],
  catalog_lot: [rec('t1', { code: 'LOT-7', item_id: 'i1' })],
  catalog_uom: [rec('m1', { code: 'UOM1', name: 'pcs' })],
}

const ROW = { sku: 'i1', location: 'l1', org_unit: 'u1', responsible: 'e1', lot: 't1', unit_ref: 'm1', quantity: '12.500' }

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  fakeMasters(clientMock, MASTERS)
  clientMock.get.mockResolvedValue({ ledger_seq: 42, next_cursor: null, rows: [ROW] })
})
afterEach(() => cleanup())

/** The balances screen with its filters. */
async function openBalances() {
  const result = renderStock(BAL)
  await screen.findByRole('table')
  return result
}

describe('the display of each kind', () => {
  it('the item and the department are CODE - Title, the place and the responsible have the name first', async () => {
    const { container } = await openBalances()
    await openPicker('item')
    expect(shownRows('item')).toEqual(['All', 'IT-9–Bolt M8', 'IT-10–Nut M8'])
    await openPicker('location')
    expect(shownRows('location')).toEqual(['All', 'Cold store–LOC-1', 'Zone A–LOC-2'])
    await openPicker('org-unit')
    expect(shownRows('org-unit')).toEqual(['All', 'WH-01–Main store'])
    await openPicker('responsible')
    expect(shownRows('responsible')).toEqual(['All', 'Aigul B.–E-01'])
    // no id and no uuid is ever shown
    expect(noUuidOnScreen(container)).toBe(true)
  })

  it('a place of the tree shows its parents on the second line of its row', async () => {
    await openBalances()
    await openPicker('location')
    expect(parentsLines('location')).toEqual(['', '', 'Cold store'])
  })
})

describe('the search of the field itself', () => {
  it('narrows by the name and by the code', async () => {
    await openBalances()
    // the empty choice stays in the list (it is never the active row of a typed text)
    await typeTerm('item', 'bolt')
    expect(shownRows('item')).toEqual(['All', 'IT-9–Bolt M8'])
    await typeTerm('item', 'it-9')
    expect(shownRows('item')).toEqual(['All', 'IT-9–Bolt M8'])
    await typeTerm('item', 'nothing here')
    expect(shownRows('item')).toEqual(['All'])
    expect(await screen.findByTestId('balance-filter-item-no-match')).toBeInTheDocument()
  })
})

describe('the empty choice', () => {
  it('the four filters keep the empty choice of today, the lot keeps the plain list', async () => {
    await openBalances()
    expect(await optionIds('item')).toEqual(['', 'i1', 'i2'])
    expect(await optionIds('location')).toEqual(['', 'l1', 'l2'])
    expect(await optionIds('org-unit')).toEqual(['', 'u1'])
    expect(await optionIds('responsible')).toEqual(['', 'e1'])
    // the lot is a native list: it keeps its own empty option
    const lot = await screen.findByLabelText('Lot')
    expect(lot.tagName).toBe('SELECT')
    expect(await screen.findByRole('option', { name: 'All' })).toBeInTheDocument()
  })

  it('the empty choice empties the filter', async () => {
    await openBalances()
    await choose('item', 'i1')
    expect(pickerInput('item')).toHaveValue('IT-9 – Bolt M8')
    await choose('item', '')
    expect(pickerInput('item')).toHaveValue('All')
    expect(screen.queryByTestId('filter-bar-chip')).not.toBeInTheDocument()
  })
})

describe('the keyboard of the shared picker', () => {
  it('ArrowDown opens the list, Enter picks the match, Escape closes the list first', async () => {
    await openBalances()
    const input = await screen.findByTestId<HTMLInputElement>('balance-filter-item-input')
    const list = () => screen.queryByTestId('balance-filter-item-list')
    expect(list()).not.toBeInTheDocument()
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    expect(await screen.findByTestId('balance-filter-item-list')).toBeInTheDocument()
    fireEvent.change(input, { target: { value: 'bolt' } })
    fireEvent.keyDown(input, { key: 'Enter' })
    expect(input).toHaveValue('IT-9 – Bolt M8')
    expect(list()).not.toBeInTheDocument()
    // the list opens again and the Escape closes it; the chosen value stays visible in grey
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    expect(list()).toBeInTheDocument()
    fireEvent.keyDown(input, { key: 'Escape' })
    expect(list()).not.toBeInTheDocument()
    expect(input).toHaveAttribute('placeholder', 'IT-9 – Bolt M8')
  })
})

describe('the empty list says so', () => {
  it('the place filter of a tenant without places says that there is nothing to choose', async () => {
    fakeMasters(clientMock, { ...MASTERS, location_node: [] })
    await openBalances()
    await openPicker('location', { rows: false })
    const state = await screen.findByTestId('balance-filter-location-empty')
    await waitFor(() => expect(state).toHaveTextContent('There is nothing to choose yet.'))
  })
})
