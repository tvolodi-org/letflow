// @vitest-environment jsdom
/** REQ-965: the pickers of the stock family are the shared search-and-choose picker of REQ-964.
 *  SP-1 the search happens in the field itself (the name and the code, whichever is shown first);
 *  SP-2 the display follows the kind (the department is the code first, the place the name first);
 *  SP-3 the value that is chosen is the id of the record and the field shows its display;
 *  SP-4 the empty list of a picker says what is missing (the state of REQ-959);
 *  SP-5 the keyboard of the department picker (ArrowDown, Enter, Escape). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { LIST, MASTERS, fakeMasters, rec, renderStock, withPost } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock-picker' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const NEW = `${LIST}/new`
/** The masters with a code: the display of a reference needs one. */
const DATA = {
  ...MASTERS,
  org_unit: [rec('u1', { name: 'Main store', code: 'MS' }), rec('u2', { name: 'Annex', code: 'AN' })],
  location_node: [rec('l1', { name: 'Shelf A', code: 'RACK-01' })],
  org_employee: [rec('e1', { full_name: 'Aigul B.', code: 'E-1' })],
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  fakeMasters(clientMock, DATA)
  clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => cleanup())

/** The input of a picker of the form (the label of the field names it). */
const picker = (label: string) => within(screen.getByTestId('document-form')).getByLabelText(label) as HTMLInputElement

describe('REQ-965 the pickers of the stock family', () => {
  it('SP-2 the department is the code first and the place is the name first', async () => {
    renderStock(NEW, withPost)
    await waitFor(() => expect(picker('Department')).toBeInTheDocument())
    fireEvent.focus(picker('Department'))
    const unit = await screen.findByTestId('stock-picker-org-unit-option-u1')
    expect(unit).toHaveTextContent('MS')
    expect(unit).toHaveTextContent('Main store')
    // The code comes first in the display of the department (rule 17: the org unit codes are typed and searched by).
    expect((unit.textContent ?? '').indexOf('MS')).toBeLessThan((unit.textContent ?? '').indexOf('Main store'))
    fireEvent.focus(picker('Storage place'))
    const place = await screen.findByTestId('stock-picker-location-option-l1')
    expect(place).toHaveTextContent('Shelf A')
    expect(place).toHaveTextContent('RACK-01')
    // The name comes first in the display of the place.
    expect((place.textContent ?? '').indexOf('Shelf A')).toBeLessThan((place.textContent ?? '').indexOf('RACK-01'))
  })

  it('SP-1 the field searches by itself: the name and the code, whichever is shown first', async () => {
    renderStock(NEW, withPost)
    await waitFor(() => expect(picker('Storage place')).toBeInTheDocument())
    const place = picker('Storage place')
    fireEvent.focus(place)
    await screen.findByTestId('stock-picker-location-option-l1')
    // The code of the place finds it.
    fireEvent.change(place, { target: { value: 'rack' } })
    await waitFor(() => expect(within(screen.getByTestId('stock-picker-location-pop')).getAllByRole('option')).toHaveLength(1))
    expect(screen.getByTestId('stock-picker-location-option-l1')).toBeInTheDocument()
    // The name of the place finds it too.
    fireEvent.change(place, { target: { value: 'shelf' } })
    await waitFor(() => expect(within(screen.getByTestId('stock-picker-location-pop')).getAllByRole('option')).toHaveLength(1))
    expect(screen.getByTestId('stock-picker-location-option-l1')).toBeInTheDocument()
    // A term that matches nothing leaves no option, and the picker says so.
    fireEvent.change(place, { target: { value: 'nothing here' } })
    await waitFor(() => expect(screen.queryByTestId('stock-picker-location-pop')).toBeNull())
    expect(screen.getByTestId('stock-picker-location-no-match')).toBeInTheDocument()
  })

  it('SP-3 the chosen value is the id of the record and the field shows its display', async () => {
    renderStock(NEW, withPost)
    await waitFor(() => expect(picker('Department')).toBeInTheDocument())
    fireEvent.focus(picker('Department'))
    fireEvent.click(await screen.findByTestId('stock-picker-org-unit-option-u1'))
    await waitFor(() => expect(picker('Department').value).toContain('Main store'))
  })

  it('SP-4 the empty list of a picker says what is missing', async () => {
    fakeMasters(clientMock, { ...DATA, location_node: [] })
    renderStock(NEW, withPost)
    const state = await screen.findByTestId('stock-picker-location-empty')
    expect(state).toHaveTextContent('There is no active storage place to choose.')
  })

  it('SP-5 the keyboard of the department picker: ArrowDown opens the list and moves the row, Enter picks, Escape closes the list first', async () => {
    renderStock(NEW, withPost)
    await waitFor(() => expect(picker('Department')).toBeInTheDocument())
    const dep = picker('Department')
    fireEvent.focus(dep)
    await screen.findByTestId('stock-picker-org-unit-option-u1')
    // Escape closes the list first: the typed term stays in the field.
    fireEvent.change(dep, { target: { value: 'annex' } })
    fireEvent.keyDown(dep, { key: 'Escape' })
    expect(screen.queryByTestId('stock-picker-org-unit-pop')).toBeNull()
    expect(dep.value).toBe('annex')
    // The next Escape clears the field: the chosen record comes back with its display.
    fireEvent.keyDown(dep, { key: 'Escape' })
    expect(dep.value).toContain('Main store')
    // ArrowDown opens the list again and moves the active row.
    fireEvent.keyDown(dep, { key: 'ArrowDown' })
    expect(screen.getByTestId('stock-picker-org-unit-option-u1')).toHaveClass('is-active')
    fireEvent.keyDown(dep, { key: 'ArrowDown' })
    expect(screen.getByTestId('stock-picker-org-unit-option-u2')).toHaveClass('is-active')
    // Enter picks the active row: the field shows the display of its own kind (CODE - Title).
    fireEvent.keyDown(dep, { key: 'Enter' })
    await waitFor(() => expect(picker('Department').value).toBe('AN – Annex'), { timeout: 5000 })
  })
})
