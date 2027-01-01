// @vitest-environment jsdom
/** T-5636 (platform rule 29, group 1 "goods") — the lots on a phone.
 *  Pages under test: modules/catalog_items/LotsPage. */
import type { ReactElement } from 'react'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { phoneHeaderFaults, phoneMedia } from '@/test-utils/phoneLayout'
import LotsPage from '../LotsPage'
import { CATALOG_LOTS_WRITE } from '../catalogItemsPermissions'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const PERMISSIONS = [CATALOG_LOTS_WRITE]

function show(page: ReactElement) {
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <AccessStateProvider state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: PERMISSIONS } }}>
        <MemoryRouter>{page}</MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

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

describe('T-5636 the lots on a phone: one filter stays visible', () => {
  it('lots: the item filter; "show retired" stays on the page', async () => {
    show(<LotsPage />)
    await expectVisibleFilter(() => screen.findByRole('combobox', { name: 'Filter by item' }))
    expectPhoneHeader()
    expect(screen.getByTestId('create-lot')).toBeInTheDocument()
    expect(screen.getByTestId('show-retired')).toBeInTheDocument()
  })
})

describe('T-5636 the expiry day of a lot is written as the language writes a day', () => {
  it.each([
    ['ru', '20-11-2026'],
    ['kk', '20-11-2026'],
    ['en', '2026-11-20'],
  ] as const)('%s: %s', async (locale, shown) => {
    const lot = {
      record_id: 'l1',
      entity_type: 'catalog_lot',
      field_values: { code: 'LOT-A', item_id: 'i1', expiry_date: '2026-11-20', active: true },
      deleted: false,
    }
    clientMock.post.mockImplementation(async (_path: string, body: { entity_type?: string }) => ({
      items: body.entity_type === 'catalog_lot' ? [lot] : [],
      next_cursor: null,
    }))
    show(<LotsPage locale={locale} />)
    expect(await screen.findByText(shown)).toBeInTheDocument()
  })
})

