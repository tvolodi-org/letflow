// @vitest-environment jsdom
/** T-5413 (design block of 31 Dec 2026, after the phone layout #6259): on a phone the codes screen keeps the
 *  exact-value field visible - it is the search of the bar (platform rule 29c) - and the actions of the ticked
 *  codes (select all shown, print labels, clear the choice) stand under the bar, not behind the "Filters" button.
 *  On a desktop the bar keeps its shape. The screen under test: web/src/modules/codes/CodesPage.tsx. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen } from '@testing-library/react'
import { fakeServer, rec, readOnly, renderCodes } from './codesTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-codes' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), postBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const DATA = () => ({
  code_tag: [
    rec('c1', 'code_tag', { value: 'FREE-1', kind: 'barcode', status: 'not_assigned' }),
    rec('c2', 'code_tag', { value: 'USED-1', kind: 'qr', status: 'not_assigned' }),
  ],
  location_node: [],
  catalog_item: [],
  catalog_lot: [],
  code_assignment: [],
})

/** The window of the step: a phone (the media query of the layout) or a desktop. */
function phoneWindow(phone: boolean) {
  vi.stubGlobal('matchMedia', (query: string) => ({
    matches: phone && query.includes('640px'),
    media: query,
    onchange: null,
    addEventListener: vi.fn(),
    removeEventListener: vi.fn(),
    dispatchEvent: vi.fn(),
  }))
}

beforeEach(() => {
  clientMock.post.mockReset()
  fakeServer(clientMock, DATA())
})
afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
})

describe('the codes screen on a phone', () => {
  it('P1 the exact-value field stays visible: it is the search of the bar', async () => {
    phoneWindow(true)
    renderCodes('/admin/codes', readOnly)

    const input = await screen.findByPlaceholderText('Scan or paste a full value')
    expect(input).toBeInTheDocument()
    expect(screen.getByTestId('filter-bar-search')).toContainElement(input)
  })

  it('P2 the actions of the ticked codes stand under the bar, not behind the Filters button', async () => {
    phoneWindow(true)
    renderCodes('/admin/codes', readOnly)

    await screen.findByTestId('label-tick-c1')
    const print = screen.getByTestId('label-print')
    expect(print).toBeInTheDocument()
    expect(print.closest('[data-testid="filter-bar"]')).toBeNull()
    expect(screen.getByTestId('label-tick-all').closest('[data-testid="filter-bar"]')).toBeNull()
    expect(screen.getByTestId('codes-label-actions')).toBeInTheDocument()
    // the row of the ticked codes works: a tick enables the print button
    fireEvent.click(screen.getByTestId('label-tick-c1'))
    expect(print).not.toBeDisabled()
    expect(print).toHaveTextContent('Print labels (1)')
  })

  it('P3 the other filters stand behind one button', async () => {
    phoneWindow(true)
    renderCodes('/admin/codes', readOnly)

    await screen.findByTestId('label-tick-c1')
    expect(screen.getByTestId('filter-bar-filters')).toBeInTheDocument()
    // the status filter is in the sheet of the button, not on the page
    expect(screen.queryAllByRole('combobox')).toHaveLength(0)
    expect(screen.queryByTestId('filter-bar-sheet')).toBeNull()
  })
})

describe('the codes screen on a desktop', () => {
  it('P4 the bar keeps its shape: the search first, the actions in the end of the bar', async () => {
    phoneWindow(false)
    renderCodes('/admin/codes', readOnly)

    await screen.findByTestId('label-tick-c1')
    const bar = screen.getByTestId('filter-bar')
    expect(bar).toContainElement(screen.getByPlaceholderText('Scan or paste a full value'))
    expect(bar).toContainElement(screen.getByTestId('label-tick-all'))
    expect(bar).toContainElement(screen.getByTestId('label-print'))
    expect(screen.queryByTestId('codes-label-actions')).toBeNull()
    expect(screen.queryByTestId('filter-bar-filters')).toBeNull()
  })
})
