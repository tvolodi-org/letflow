// @vitest-environment jsdom
/** T-3809 (STOCK-55) through the real document form and lines editor: place and org-unit search, item default place. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, within } from '@testing-library/react'
import { LIST, MASTERS, addFirstLine, fakeMasters, pickItem, rec, renderStock, withPost } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn(), postWithHeaders: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const places = Array.from({ length: 12 }, (_, i) => rec(`l${i + 1}`, { name: `Shelf ${i + 1}`, code: `P-${i + 1}` }))
const units = Array.from({ length: 12 }, (_, i) => rec(`u${i + 1}`, { name: `Unit ${i + 1}` }))
const data = {
  ...MASTERS,
  location_node: places,
  org_unit: units,
  catalog_item: [rec('i1', { name: 'Bolt M8', base_uom_id: 'm1', default_location_id: 'l7' }), rec('i2', { name: 'Nut M8', base_uom_id: 'm1' })],
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  fakeMasters(clientMock, data)
  clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
  localStorage.clear()
})
afterEach(() => cleanup())

const optionTexts = (select: HTMLElement) => within(select).getAllByRole('option').map((o) => o.textContent ?? '')

describe('header drop-downs of the real receipt form', () => {
  it('W1 the place and the department are searched by name or code', async () => {
    renderStock(`${LIST}/new?kind=receipt`, withPost)
    // T-5113: the list pane beside the form has its own search by the number of a document, so the page
    // holds three search boxes now (the two of the form and the one of the list). The wait is on the two
    // of the form, whose pickers load their masters; the search of the list stands there from the start.
    const unitBox = await screen.findByRole('searchbox', { name: /Department/ })
    const placeBox = await screen.findByRole('searchbox', { name: /Location/ })
    expect(screen.getAllByRole('searchbox')).toHaveLength(3)
    fireEvent.change(placeBox, { target: { value: 'shelf 7' } })
    const placeSelect = screen.getByRole('combobox', { name: /Location/ })
    expect(optionTexts(placeSelect).filter((t) => /Shelf/.test(t))).toHaveLength(1)
    fireEvent.change(unitBox, { target: { value: 'unit 11' } })
    const unitSelect = screen.getAllByRole('combobox', { name: /Department/ }).find((c) => optionTexts(c)[0] === 'Choose')!
    // the chosen default (Unit 1) stays; every other non-matching unit is hidden
    expect(optionTexts(unitSelect).filter((t) => /^Unit/.test(t))).toEqual(['Unit 1', 'Unit 11'])
  })
})

describe('opening lines', () => {
  it('W2 picking an item proposes its default place; the place column is searchable with many places', async () => {
    renderStock(`${LIST}/new?kind=opening`, withPost)
    const row = await addFirstLine()
    await pickItem(row, 'i1')
    const cell = within(row).getByLabelText('Location') as HTMLSelectElement
    expect(cell.tagName).toBe('SELECT')
    expect(cell.selectedOptions[0].textContent).toMatch(/Shelf 7/)
    // the header filter narrows the place list of the lines; the chosen place stays listed
    fireEvent.change(screen.getByRole('searchbox', { name: /Location/ }), { target: { value: 'shelf 2' } })
    const texts = optionTexts(cell).filter((t) => /Shelf/.test(t))
    expect(texts.some((t) => /Shelf 7$/.test(t))).toBe(true)
    expect(texts.some((t) => /Shelf 2$/.test(t))).toBe(true)
    expect(texts.some((t) => /Shelf 3/.test(t))).toBe(false)
  })
  it('W3 an explicit place is kept when the item is picked', async () => {
    renderStock(`${LIST}/new?kind=opening`, withPost)
    const row = await addFirstLine()
    const cell = within(row).getByLabelText('Location') as HTMLSelectElement
    fireEvent.change(cell, { target: { value: 'l2' } })
    await pickItem(row, 'i1')
    expect((within(row).getByLabelText('Location') as HTMLSelectElement).selectedOptions[0].textContent).toMatch(/Shelf 2/)
  })
})
