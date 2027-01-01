// @vitest-environment jsdom
/** T-5637 (platform rule 29, group 2 "people and work") — the maintenance lists on a phone.
 *  Pages under test: modules/maintenance/MaintenanceClassesPage, MaintenanceOrdersPage, MaintenanceRequestsPage. */
import type { ReactElement } from 'react'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { phoneHeaderFaults, phoneMedia } from '@/test-utils/phoneLayout'
import MaintenanceClassesPage from '../MaintenanceClassesPage'
import MaintenanceOrdersPage from '../MaintenanceOrdersPage'
import MaintenanceRequestsPage from '../MaintenanceRequestsPage'
import { MAINTENANCE_ORDER_MANAGE, MAINTENANCE_PLAN_MANAGE, MAINTENANCE_READ, MAINTENANCE_REQUEST_CREATE } from '../maintenancePermissions'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const PERMISSIONS = [MAINTENANCE_READ, MAINTENANCE_ORDER_MANAGE, MAINTENANCE_PLAN_MANAGE, MAINTENANCE_REQUEST_CREATE]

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
  vi.stubGlobal('matchMedia', phoneMedia())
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

describe('T-5637 the maintenance lists with one filter on a phone', () => {
  it('classes: the filter stays visible, the main button is in the header row', async () => {
    show(<MaintenanceClassesPage />)
    await expectVisibleFilter('Show')
    expectPhoneHeader()
    expect(within(screen.getByTestId('page-header')).getByTestId('class-create')).toBeVisible()
  })

  it('requests: the status filter stays visible and sends the same request', async () => {
    show(<MaintenanceRequestsPage />)
    await expectVisibleFilter('Status')
    expectPhoneHeader()
    expect(within(screen.getByTestId('page-header')).getByTestId('request-create')).toBeVisible()
    const first = screen.getByRole<HTMLSelectElement>('combobox', { name: 'Status' }).options[1].value
    pick('Status', first)
    await waitFor(() => expect(requests()).toContain(first))
  })
})

describe('T-5637 the work orders on a phone: three filters stand behind one button', () => {
  it('hides the filters until "Filters" is pressed, sends the same request and clears all at once', async () => {
    show(<MaintenanceOrdersPage />)
    await screen.findByTestId('filter-bar-filters')
    expectPhoneHeader()
    expect(screen.queryByRole('combobox', { name: 'Status' })).toBeNull()

    const sheet = await openSheet()
    const select = sheet.getByRole<HTMLSelectElement>('combobox', { name: 'Status' })
    const value = select.options[select.options.length - 1].value
    fireEvent.change(select, { target: { value } })
    await waitFor(() => expect(requests()).toContain(value))
    expect(filtersButton()).toHaveTextContent('Filters (1)')
    fireEvent.click(screen.getByTestId('filter-bar-sheet-clear'))
    await waitFor(() => expect(filtersButton()).toHaveTextContent(/^Filters$/))
  })
})

/** jsdom does no layout: the rule is read from the stylesheet (styles/base.css). */
describe('T-5637 a badge in a card on a phone', () => {
  it('wraps inside its cell instead of running past the card, only under the phone width', () => {
    const css = readFileSync(resolve(process.cwd(), 'src/styles/base.css'), 'utf8')
    const phone = /@media \(max-width: 640px\) \{\s*\.lf-table--stack td \.lf-pill \{([^}]*)\}/.exec(css)
    expect(phone?.[1]).toContain('max-width: 100%')
    expect(phone?.[1]).toContain('white-space: normal')
  })
})
