// @vitest-environment jsdom
/** T-5637 (platform rule 29, group 2 "people and work") — the HR lists on a phone.
 *  Pages under test: modules/hr/HrHiringsPage, HrOrdersPage, HrSignOrders, HrRegistersPage and the print action of
 *  components/ui/PrintPreviewDialog inside the "⋯" menu of the header. */
import type { ReactElement } from 'react'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { phoneHeaderFaults, phoneMedia } from '@/test-utils/phoneLayout'
import HrHiringsPage from '../HrHiringsPage'
import HrOrdersPage from '../HrOrdersPage'
import HrRegistersPage from '../HrRegistersPage'
import { HR_ACCESS, HR_ORDERS_SIGN_READ } from '../hrPermissions'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn(), getBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const PERMISSIONS = [HR_ACCESS]

function show(page: ReactElement) {
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <AccessStateProvider state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: PERMISSIONS } }}>
        <MemoryRouter>{page}</MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

/** What the screen has asked the server for: the path with its parameters, as one text. */
const requests = () => clientMock.get.mock.calls.map(([path, params]) => `${String(path)} ${JSON.stringify(params ?? {})}`).join('\n')

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  clientMock.get.mockResolvedValue({ rows: [], items: [], reports: [], next_cursor: null })
  clientMock.getBlob.mockResolvedValue({ blob: new Blob(['x']), contentDisposition: null })
  vi.stubGlobal('matchMedia', phoneMedia())
  vi.stubGlobal('URL', Object.assign(URL, { createObjectURL: () => 'blob:x', revokeObjectURL: () => {} }))
})
afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
})

const expectPhoneHeader = () => expect(phoneHeaderFaults(screen.getByTestId('page-header'))).toEqual([])
const pick = (name: string, value: string, scope = screen) =>
  fireEvent.change(scope.getByRole('combobox', { name }), { target: { value } })

/** One filter: it is on the page, and no "Filters" button stands in front of it. */
async function expectVisibleFilter(name: string) {
  expect(await screen.findByRole('combobox', { name })).toBeVisible()
  expect(screen.queryByTestId('filter-bar-filters')).toBeNull()
}

/** Opens the sheet of the filters and gives the queries inside it. */
async function openSheet() {
  fireEvent.click(await screen.findByTestId('filter-bar-filters'))
  return within(screen.getByTestId('filter-bar-sheet'))
}
const filtersButton = () => screen.getByTestId('filter-bar-filters')

describe('T-5637 the HR lists with one filter on a phone', () => {
  it('hirings: the state filter stays visible, the main button is in the header row', async () => {
    show(<HrHiringsPage />)
    await expectVisibleFilter('State')
    expectPhoneHeader()
    expect(within(screen.getByTestId('page-header')).getByTestId('hr-hirings-new')).toBeVisible()
  })

  it("the director's register: the state filter stays visible", async () => {
    PERMISSIONS.splice(0, PERMISSIONS.length, HR_ORDERS_SIGN_READ)
    show(<HrOrdersPage />)
    await expectVisibleFilter('State')
    expectPhoneHeader()
    PERMISSIONS.splice(0, PERMISSIONS.length, HR_ACCESS)
  })
})

describe('T-5637 the HR orders on a phone', () => {
  it('state and year stand behind "Filters" and send the same request; the series tabs stay', async () => {
    show(<HrOrdersPage />)
    await screen.findByTestId('filter-bar-filters')
    expectPhoneHeader()
    expect(screen.getByRole('tablist')).toBeVisible()
    expect(screen.queryByRole('combobox', { name: 'State' })).toBeNull()

    const sheet = await openSheet()
    pick('State', 'draft', sheet as unknown as typeof screen)
    await waitFor(() => expect(requests()).toContain('draft'))
    expect(filtersButton()).toHaveTextContent('Filters (1)')
    fireEvent.click(screen.getByTestId('filter-bar-sheet-clear'))
    await waitFor(() => expect(filtersButton()).toHaveTextContent(/^Filters$/))
  })

  it('the print of an empty form is in the "⋯" menu and its dialog is not hidden with the menu', async () => {
    show(<HrOrdersPage />)
    const trigger = await screen.findByTestId('hr-orders-print-empty')
    expect(trigger.closest('[data-testid="portal-menu"]')).not.toBeNull()
    fireEvent.click(screen.getByTestId('page-header-more'))
    fireEvent.click(trigger)
    const entry = document.querySelector<HTMLElement>('[data-testid^="hr-orders-print-empty-"][role="menuitem"]')
    fireEvent.click(entry as HTMLElement)
    const dialog = await screen.findByTestId('hr-orders-print-empty-dialog')
    expect(dialog.closest('[data-testid="portal-menu"]')).toBeNull()
    expect(dialog).toBeVisible()
    // Enter on a control of the dialog stays with the dialog: the menu item does not press its own trigger.
    expect(fireEvent.keyDown(screen.getByTestId('hr-orders-print-empty-dialog-close'), { key: 'Enter' })).toBe(true)
  })
})

describe('T-5637 the HR registers on a phone', () => {
  it('the period stands behind "Filters" and sends the same request; the tabs stay', async () => {
    show(<HrRegistersPage tab="contracts" />)
    await screen.findByTestId('filter-bar-filters')
    expectPhoneHeader()
    expect(screen.getByRole('tablist')).toBeVisible()
    expect(screen.queryByTestId('hr-registers-filter-from')).toBeNull()

    const sheet = await openSheet()
    const from = sheet.getByTestId('hr-registers-filter-from')
    const input = from.matches('input') ? from : (from.querySelector('input') as HTMLElement)
    fireEvent.change(input, { target: { value: '2026-01-15' } })
    fireEvent.blur(input)
    await waitFor(() => expect(requests()).toContain('2026-01-15'))
    expect(filtersButton()).toHaveTextContent('Filters (1)')
    expect(sheet.queryByTestId('hr-registers-filter-clear')).toBeNull()
    fireEvent.click(screen.getByTestId('filter-bar-sheet-clear'))
    await waitFor(() => expect(filtersButton()).toHaveTextContent(/^Filters$/))
  })
})
