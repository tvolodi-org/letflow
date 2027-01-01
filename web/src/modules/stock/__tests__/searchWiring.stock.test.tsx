// @vitest-environment jsdom
/** T-3809 (STOCK-55) through the real document form and lines editor: place and org-unit search, item default place. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import {LIST, MASTERS, addFirstLine, fakeMasters, pickFromList, pickItem, rec, renderStock, withPost } from './stockTestKit'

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

/** The rows of the list of an open picker of the family. */
const optionTexts = (testId: string) => within(screen.getByTestId(`${testId}-pop`)).getAllByRole('option').map((o) => o.textContent ?? '')
/** The rows of the list of an open cell of the grid. */
const cellOptionTexts = (prefix: string) => within(screen.getByTestId(new RegExp(`^${prefix}-.*-pop$`))).getAllByRole('option').map((o) => o.textContent ?? '')

describe('the pickers of the real receipt form', () => {
  it('W1 the place and the department are searched in the field itself', async () => {
    renderStock(`${LIST}/new?kind=receipt`, withPost)
    // REQ-965: the pickers of the form have no search box of their own any more; they search in the field
    // where the value is shown. The list pane beside the form keeps its own search by the number.
    const form = () => within(screen.getByTestId('document-form'))
    await waitFor(() => expect(form().getByLabelText('Department')).toHaveValue('Unit 1'))
    expect(screen.getAllByRole('searchbox')).toHaveLength(1)
    const place = form().getByLabelText('Storage place')
    fireEvent.focus(place)
    fireEvent.change(place, { target: { value: 'shelf 7' } })
    await waitFor(() => expect(optionTexts('stock-picker-location').filter((t) => /Shelf/.test(t))).toHaveLength(1))
    const unit = form().getByLabelText('Department')
    fireEvent.focus(unit)
    fireEvent.change(unit, { target: { value: 'unit 11' } })
    // the chosen default (Unit 1) stays; every other non-matching unit is hidden
    await waitFor(() => expect(optionTexts('stock-picker-org-unit').filter((t) => /^Unit/.test(t))).toEqual(['Unit 1', 'Unit 11']))
  })
})

describe('opening lines', () => {
  it('W2 picking an item proposes its default place; the cell of the place searches by itself', async () => {
    renderStock(`${LIST}/new?kind=opening`, withPost)
    const row = await addFirstLine()
    await pickItem(row, 'i1')
    const cell = within(row).getByLabelText('Storage place') as HTMLInputElement
    expect(cell.tagName).toBe('INPUT')
    expect(cell.value).toMatch(/Shelf 7/)
    // The search box above the grid is gone (REQ-965): the cell of the place searches by itself.
    expect(screen.queryByRole('searchbox', { name: /Storage place/ })).toBeNull()
    fireEvent.focus(cell)
    fireEvent.change(cell, { target: { value: 'shelf 2' } })
    await waitFor(() => expect(cellOptionTexts('stock-picker-line-location').filter((t) => /Shelf/.test(t))).toHaveLength(2))
    // The chosen place (Shelf 7) stays in the list; the term finds Shelf 2; no other place is there.
    const texts = cellOptionTexts('stock-picker-line-location')
    expect(texts.some((t) => /Shelf 7/.test(t))).toBe(true)
    expect(texts.some((t) => /Shelf 2/.test(t))).toBe(true)
    expect(texts.some((t) => /Shelf 3/.test(t))).toBe(false)
  })
  it('W5 a field that carries the microphone inside its box takes the short word of the family', async () => {
    // The control inside the box reserves room inside the field, so the long word of the shared picker
    // ("Search by name or code") does not fit there: the kk variant was cut under the microphone (T-5333).
    renderStock(`${LIST}/new?kind=transfer`, withPost)
    await waitFor(() => expect(within(screen.getByTestId('side-from')).getByLabelText('Storage place')).toHaveAttribute('placeholder', 'Choose'))
    cleanup()
    renderStock(`${LIST}/new?kind=receipt`, withPost)
    await waitFor(() => expect(within(screen.getByTestId('document-form')).getByLabelText('Storage place')).toHaveAttribute('placeholder', 'Choose'))
  })
  it('W4 the cell of the grid shows the short word of the family: the long word of the shared picker does not fit a cell', async () => {
    renderStock(`${LIST}/new?kind=opening`, withPost)
    const row = await addFirstLine()
    // REQ-965 (T-5333): the cell of the place and of the responsible is narrow, so it takes the short word
    // of the family ("Choose"), not the long word of the shared picker ("Search by name or code").
    expect(within(row).getByLabelText('Storage place')).toHaveAttribute('placeholder', 'Choose')
    expect(within(row).getByLabelText('Responsible')).toHaveAttribute('placeholder', 'Choose')
  })
  it('W3 an explicit place is kept when the item is picked', async () => {
    renderStock(`${LIST}/new?kind=opening`, withPost)
    const row = await addFirstLine()
    await pickFromList(row, 'Storage place', 'Shelf 2')
    await pickItem(row, 'i1')
    expect((within(row).getByLabelText('Storage place') as HTMLInputElement).value).toMatch(/Shelf 2/)
  })
})
