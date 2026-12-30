// @vitest-environment jsdom
/** REQ-968: what the pickers of the count screens show, search and store with the shared
 *  search-and-choose picker of REQ-964 (the department and the chair of the commission of the count
 *  order form, the place, the item, the unit of measure and the responsible of the surplus form, the
 *  current place of the scanner). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { noUuidOnScreen } from '@/test-utils/noUuidInDom'
import { choose, openPicker, optionIds, parentsLines, pickerInput, shownRows, typeTerm } from './countsPickerDriver'
import { LIST, fakeCounts, order, renderCounts } from './countsTestKit'
import { rec } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-counts' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), put: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

/** The masters of the family with a code and a name each (a place in a tree, under another place). */
const MASTERS = {
  org_unit: [rec('u1', { code: 'WH-01', name: 'Main store' })],
  org_employee: [rec('e1', { code: 'E-01', full_name: 'Aigul B.' })],
  location_node: [
    rec('l1', { code: 'LOC-1', name: 'Cold store' }),
    rec('l2', { code: 'LOC-2', name: 'Zone A', parent_id: 'l1' }),
  ],
  catalog_item: [rec('i1', { code: 'IT-9', name: 'Bolt M8' })],
  catalog_uom: [rec('m1', { code: 'UOM1', name: 'pcs' })],
  catalog_lot: [rec('t1', { code: 'LOT-7', item_id: 'i1' })],
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
})
afterEach(() => cleanup())

/** The form of a new count order (the department and the chair are its pickers). */
async function openOrderForm() {
  fakeCounts(clientMock, { masters: MASTERS })
  const result = renderCounts(LIST)
  await userEvent.click(await screen.findByTestId('count-new'))
  await screen.findByTestId('count-order-form')
  await screen.findByTestId('count-field-org-unit-input')
  return result
}

/** The sheet of a counting order with the surplus form open (place, item, unit, responsible). */
async function openSurplusForm() {
  fakeCounts(clientMock, { masters: MASTERS, orders: [order({ status: 'counting' })], linePages: [[]] })
  const result = renderCounts(`${LIST}/c1`)
  await userEvent.click(await screen.findByTestId('surplus-show'))
  await screen.findByTestId('surplus-form')
  return result
}

describe('the display of each kind', () => {
  it('the department is shown CODE - Title and the chair with the name first', async () => {
    const { container } = await openOrderForm()
    await openPicker('org-unit')
    expect(shownRows('org-unit')).toEqual(['WH-01–Main store'])
    await choose('org-unit', 'u1')
    expect(pickerInput('org-unit')).toHaveValue('WH-01 – Main store')
    await openPicker('chair')
    expect(shownRows('chair')).toEqual(['Aigul B.–E-01'])
    await choose('chair', 'e1')
    expect(pickerInput('chair')).toHaveValue('Aigul B. – E-01')
    // no id and no uuid is ever shown
    expect(noUuidOnScreen(container)).toBe(true)
  })

  it('the item is shown CODE - Title, the place and the unit of measure with the name first', async () => {
    const { container } = await openSurplusForm()
    await openPicker('place')
    expect(shownRows('place')).toEqual(['Cold store–LOC-1', 'Zone A–LOC-2'])
    await openPicker('item')
    expect(shownRows('item')).toEqual(['IT-9–Bolt M8'])
    await openPicker('unit')
    expect(shownRows('unit')).toEqual(['pcs–UOM1'])
    expect(noUuidOnScreen(container)).toBe(true)
  })

  it('a place of the tree shows its parents on the second line of its row', async () => {
    await openSurplusForm()
    await openPicker('place')
    expect(parentsLines('place')).toEqual(['', 'Cold store'])
  })
})

describe('the search of the field itself', () => {
  it('narrows by the name and by the code', async () => {
    await openOrderForm()
    await typeTerm('org-unit', 'main')
    expect(shownRows('org-unit')).toEqual(['WH-01–Main store'])
    await typeTerm('org-unit', 'wh-01')
    expect(shownRows('org-unit')).toEqual(['WH-01–Main store'])
    await typeTerm('org-unit', 'nothing here')
    expect(shownRows('org-unit')).toEqual([])
    expect(await screen.findByTestId('count-field-org-unit-no-match')).toBeInTheDocument()
  })
})

describe('the empty choice', () => {
  it('the responsible of the surplus form keeps its empty choice, the pickers that must have a value offer none', async () => {
    await openSurplusForm()
    expect(await optionIds('responsible')).toEqual(['', 'e1'])
    expect(await optionIds('place')).toEqual(['l1', 'l2'])
    cleanup()
    await openOrderForm()
    expect(await optionIds('org-unit')).toEqual(['u1'])
    expect(await optionIds('chair')).toEqual(['e1'])
  })
})

describe('the keyboard of the shared picker', () => {
  it('ArrowDown opens the list, Enter picks the match, Escape closes the list first', async () => {
    await openOrderForm()
    const input = await screen.findByTestId<HTMLInputElement>('count-field-org-unit-input')
    const list = () => screen.queryByTestId('count-field-org-unit-list')
    expect(list()).not.toBeInTheDocument()
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    expect(await screen.findByTestId('count-field-org-unit-list')).toBeInTheDocument()
    fireEvent.change(input, { target: { value: 'main' } })
    fireEvent.keyDown(input, { key: 'Enter' })
    expect(input).toHaveValue('WH-01 – Main store')
    expect(list()).not.toBeInTheDocument()
    // the list opens again and the Escape closes it; the chosen value stays visible in grey
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    expect(list()).toBeInTheDocument()
    fireEvent.keyDown(input, { key: 'Escape' })
    expect(list()).not.toBeInTheDocument()
    expect(input).toHaveAttribute('placeholder', 'WH-01 – Main store')
  })
})

describe('the current place of the scanner', () => {
  it('is the shared picker and the scan text keeps its own field', async () => {
    fakeCounts(clientMock, { masters: MASTERS, orders: [order({ status: 'counting' })], linePages: [[]] })
    renderCounts(`${LIST}/c1`)
    await screen.findByTestId('scan-input')
    await openPicker('current-place')
    expect(shownRows('current-place')).toEqual(['Cold store–LOC-1'])
    await choose('current-place', 'l1')
    expect(pickerInput('current-place')).toHaveValue('Cold store – LOC-1')
    // the text field of the scanner is its own field (not a picker): it stays a text input
    expect(screen.getByTestId('scan-input')).not.toHaveAttribute('role', 'combobox')
    expect(screen.getByTestId('scan-input').tagName).toBe('INPUT')
  })
})

describe('the empty list says so', () => {
  it('the place picker of a tenant without places says that there is nothing to choose', async () => {
    fakeCounts(clientMock, { masters: { ...MASTERS, location_node: [] }, orders: [order({ status: 'counting' })], linePages: [[]] })
    renderCounts(`${LIST}/c1`)
    await userEvent.click(await screen.findByTestId('surplus-show'))
    await openPicker('place', { rows: false })
    const state = await screen.findByTestId('count-field-place-empty')
    await waitFor(() => expect(state).toBeInTheDocument())
  })
})
