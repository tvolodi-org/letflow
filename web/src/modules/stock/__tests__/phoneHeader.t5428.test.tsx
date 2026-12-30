// @vitest-environment jsdom
/** T-5428 (platform rule 29b): while a record or a form is open the page header of a phone gives way to the
 *  row of the record; on the list the header stands. "Reset layout" leaves the page: it is in the menu of the
 *  person (AppShell.userMenu.test). The filters of the conclusions stand in the shared FilterBar. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen } from '@testing-library/react'
import { fakeMasters, renderStock, stockDoc, withPost } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const LIST = '/admin/stock/documents'
const DOC_ID = '5b58a738-1c2d-4e3f-8a9b-000000000001'
const CONCLUSIONS = '/admin/stock/conclusions'
const CONCLUSIONS_URL = '/api/v1/modules/stock/conclusions'

/** The window of a phone (640 px and less) or of a desktop. */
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
  for (const m of Object.values(clientMock)) m.mockReset()
  fakeMasters(clientMock)
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === CONCLUSIONS_URL) return { rows: [], total: 0 }
    if (path.endsWith(DOC_ID)) return stockDoc({ id: DOC_ID, number: 'RC-1', state: 'posted' })
    return { rows: [], next_cursor: null }
  })
})
afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
})

describe('T-5428 the stock documents on a phone', () => {
  it('the list keeps the page header, with the one main button and the "⋯" menu', async () => {
    phoneWindow(true)
    renderStock(LIST, withPost)

    await screen.findByTestId('document-workspace')
    expect(screen.getByTestId('page-header')).toBeInTheDocument()
    expect(screen.getByTestId('document-new')).toBeInTheDocument()
    expect(screen.getByTestId('page-header-more')).toBeInTheDocument()
    // "Reset layout" leaves the page: it is in the menu of the person.
    expect(screen.queryByTestId('reset-layout')).toBeNull()
  })

  it('an open document hides the page header', async () => {
    phoneWindow(true)
    renderStock(`${LIST}/${DOC_ID}`, withPost)

    await screen.findByTestId('document-workspace')
    expect(screen.queryByTestId('page-header')).toBeNull()
  })

  it('on a desktop the page header stays with the open document', async () => {
    phoneWindow(false)
    renderStock(`${LIST}/${DOC_ID}`, withPost)

    await screen.findByTestId('document-workspace')
    expect(screen.getByTestId('page-header')).toBeInTheDocument()
  })
})

describe('T-5428 the conclusions on a phone', () => {
  it('the filters stand in the shared FilterBar: the search stays, the rest behind one button', async () => {
    phoneWindow(true)
    renderStock(CONCLUSIONS)

    await screen.findByTestId('conclusions-filters')
    expect(screen.getByLabelText('Search')).toBeInTheDocument()
    expect(screen.getByTestId('filter-bar-filters')).toBeInTheDocument()
    expect(screen.queryByLabelText('Kind')).toBeNull()

    fireEvent.click(screen.getByTestId('filter-bar-filters'))
    expect(screen.getByLabelText('Kind')).toBeInTheDocument()
  })

  it('an open conclusion hides the page header', async () => {
    phoneWindow(true)
    renderStock(`${CONCLUSIONS}/c1`)

    await screen.findByTestId('conclusions-filters')
    expect(screen.queryByTestId('page-header')).toBeNull()
  })
})
