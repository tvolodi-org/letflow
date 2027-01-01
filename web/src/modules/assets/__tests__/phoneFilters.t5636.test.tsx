// @vitest-environment jsdom
/** T-5636 (platform rule 29, group 1 "goods") — the asset counts and the asset movements on a phone.
 *  Pages under test: modules/assets/counts/AssetCountsPage, modules/assets/register/MovementsPage. */
import type { ReactElement } from 'react'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { phoneHeaderFaults, phoneMedia } from '@/test-utils/phoneLayout'
import AssetCountsPage from '../counts/AssetCountsPage'
import AssetMovementsPage from '../register/MovementsPage'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const PERMISSIONS = ['AssetsRead', 'AssetsCountOrder']

function show(page: ReactElement) {
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <AccessStateProvider state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: PERMISSIONS } }}>
        <MemoryRouter>{page}</MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

const params = () => clientMock.get.mock.calls.map(([, p]) => JSON.stringify(p ?? {}))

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

describe('T-5636 the asset counts on a phone: one filter stays visible', () => {
  it('asset counts: the status filter, and it sends the same request', async () => {
    show(<AssetCountsPage />)
    await expectVisibleFilter(() => screen.findByRole('combobox', { name: 'Status' }))
    expectPhoneHeader()
    expect(screen.getByTestId('count-new')).toBeInTheDocument()
    fireEvent.change(screen.getByRole('combobox', { name: 'Status' }), { target: { value: 'draft' } })
    await waitFor(() => expect(params()).toContain('{"status":"draft"}'))
  })
})

describe('T-5636 the movements on a phone: several filters stand behind one button', () => {
  it('hides the filters until "Filters" is pressed, and they send the same request', async () => {
    show(<AssetMovementsPage />)
    const button = await screen.findByTestId('filter-bar-filters')
    expectPhoneHeader()
    expect(screen.getByTestId('page-header-more')).toBeInTheDocument()
    expect(screen.queryByTestId('journal-filters-toggle')).toBeNull()
    expect(screen.queryByRole('combobox', { name: 'Cause' })).toBeNull()

    fireEvent.click(button)
    const sheet = within(screen.getByTestId('filter-bar-sheet'))
    fireEvent.change(sheet.getByRole('combobox', { name: 'Cause' }), { target: { value: 'reversal' } })
    await waitFor(() => expect(params()).toContain('{"cause":"reversal"}'))
    expect(screen.getByTestId('filter-bar-filters')).toHaveTextContent('Filters (1)')

    fireEvent.click(screen.getByTestId('filter-bar-sheet-clear'))
    await waitFor(() => expect(screen.getByTestId('filter-bar-filters')).toHaveTextContent(/^Filters$/))
  })

  it('looks as before on a desktop: the filters in the list head, no shared bar', async () => {
    vi.stubGlobal('matchMedia', phoneMedia(false))
    show(<AssetMovementsPage />)
    expect(await screen.findByRole('combobox', { name: 'Cause' })).toBeInTheDocument()
    expect(screen.getByTestId('journal-filters-toggle')).toBeInTheDocument()
    expect(screen.queryByTestId('filter-bar')).toBeNull()
  })
})
