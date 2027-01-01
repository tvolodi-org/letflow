// @vitest-environment jsdom
/** T-5470 (design block of 30 Dec 2026, the chief designer): the action of a row of the codes is outlined,
 *  like "Release" - the filled button of the screen is the create action of the page ("Receive codes"), so the
 *  two never stand filled side by side - and "Show retired" is a filter: it stands before the button that
 *  applies the search, not at the end of the bar behind the actions of the ticked codes.
 *  The screen under test: web/src/modules/codes/CodesPage.tsx. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, screen } from '@testing-library/react'
import { fakeServer, rec, renderCodes, withAtom } from './codesTestKit'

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
    rec('c3', 'code_tag', { value: 'RFID-1', kind: 'epc', status: 'not_assigned' }),
    rec('c4', 'code_tag', { value: 'GONE-1', kind: 'barcode', status: 'retired' }),
  ],
  location_node: [],
  catalog_item: [],
  catalog_lot: [],
  code_assignment: [],
})

beforeEach(() => {
  clientMock.post.mockReset()
  fakeServer(clientMock, DATA())
})
afterEach(() => cleanup())

describe('T-5470 the codes list', () => {
  it('the action of a row is outlined; the one filled button of the screen is "Receive codes"', async () => {
    renderCodes('/admin/codes', withAtom)
    await screen.findByTestId('label-tick-c1')

    const assigns = screen.getAllByRole('button', { name: 'Assign' })
    expect(assigns.length).toBeGreaterThan(0)
    for (const button of assigns) expect(button).toHaveClass('lf-btn--secondary')
    // the one filled button of the screen is the create action of the page
    const filled = Array.from(document.querySelectorAll('.lf-btn--primary')).map((b) => b.textContent)
    expect(filled).toEqual(['Receive codes'])
  })

  it('"Show retired" is a filter: it stands before the button that applies the search', async () => {
    renderCodes('/admin/codes', withAtom)
    await screen.findByTestId('label-tick-c1')

    const retired = screen.getByTestId('codes-show-retired')
    const find = screen.getByTestId('codes-search')
    expect(retired.compareDocumentPosition(find) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
  })
})
