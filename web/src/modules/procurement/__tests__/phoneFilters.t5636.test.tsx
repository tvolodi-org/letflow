// @vitest-environment jsdom
/** T-5636 (platform rule 29, group 1 "goods") — the purchase requests on a phone.
 *  Pages under test: modules/procurement/PurchaseRequestsPage. */
import type { ReactElement } from 'react'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { phoneHeaderFaults, phoneMedia } from '@/test-utils/phoneLayout'
import PurchaseRequestsPage from '../PurchaseRequestsPage'
import { PROCUREMENT_REQUEST_READ, PROCUREMENT_REQUEST_WRITE } from '../procurementPermissions'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const PERMISSIONS = [PROCUREMENT_REQUEST_READ, PROCUREMENT_REQUEST_WRITE]

function show(page: ReactElement) {
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <AccessStateProvider state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: PERMISSIONS } }}>
        <MemoryRouter>{page}</MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

const paths = () => clientMock.get.mock.calls.map(([path]) => path as string)

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  clientMock.get.mockResolvedValue({ rows: [], items: [], next_cursor: null })
  clientMock.post.mockResolvedValue({ items: [], next_cursor: null })
  vi.stubGlobal('matchMedia', phoneMedia())
})
afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
})

const expectPhoneHeader = () => expect(phoneHeaderFaults(screen.getByTestId('page-header'))).toEqual([])

/** One filter: it is on the page, and no "Filters" button stands in front of it. */
async function expectVisibleFilter(find: () => Promise<HTMLElement>) {
  expect(await find()).toBeVisible()
  expect(screen.queryByTestId('filter-bar-filters')).toBeNull()
}

describe('T-5636 the purchase requests on a phone: one filter stays visible', () => {
  it('purchase requests: the status filter, and it sends the same request', async () => {
    show(<PurchaseRequestsPage />)
    await expectVisibleFilter(() => screen.findByRole('combobox', { name: 'Status' }))
    expectPhoneHeader()
    expect(within(screen.getByTestId('page-header')).getByRole('button')).toBeInTheDocument()
    fireEvent.change(screen.getByRole('combobox', { name: 'Status' }), { target: { value: 'submitted' } })
    await waitFor(() => expect(paths()).toContain('/api/v1/modules/procurement/purchase-requests?status=submitted'))
  })
})
