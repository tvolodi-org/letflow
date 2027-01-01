// @vitest-environment jsdom
/** T-5637 (platform rule 29, group 2 "people and work") — the task inbox on a phone.
 *  Page under test: pages/tasks/TaskInboxPage. */
import type { ReactElement } from 'react'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { phoneHeaderFaults, phoneMedia } from '@/test-utils/phoneLayout'
import TaskInboxPage from '../TaskInboxPage'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const PERMISSIONS = [] as string[]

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

/** Opens the sheet of the filters and gives the queries inside it. */
async function openSheet() {
  fireEvent.click(await screen.findByTestId('filter-bar-filters'))
  return within(screen.getByTestId('filter-bar-sheet'))
}
const filtersButton = () => screen.getByTestId('filter-bar-filters')

describe('T-5637 the tasks on a phone', () => {
  it('search and "My / Group" stay visible, the status stands behind "Filters" and sends the same request', async () => {
    show(<TaskInboxPage />)
    const search = await screen.findByTestId('task-search-input')
    expect(search).toBeVisible()
    expect(screen.getByTestId('task-filter-me')).toBeVisible()
    expect(screen.getByTestId('task-filter-group')).toBeVisible()
    expectPhoneHeader()
    expect(screen.queryByTestId('task-status-filter')).toBeNull()

    const sheet = await openSheet()
    const inSheet = sheet.getByTestId('task-status-filter')
    const select = inSheet.matches('select') ? inSheet : (inSheet.querySelector('select') as HTMLElement)
    fireEvent.change(select, { target: { value: 'COMPLETED' } })
    await waitFor(() => expect(requests()).toContain('COMPLETED'))
    expect(filtersButton()).toHaveTextContent('Filters (1)')
    fireEvent.click(screen.getByTestId('filter-bar-sheet-clear'))
    await waitFor(() => expect(filtersButton()).toHaveTextContent(/^Filters$/))
  })
})
