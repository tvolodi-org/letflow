// @vitest-environment jsdom
/** HR slice H1, row W1 (BP-HR-02): the Chief HR Officer screen of the tenant administrator.
 *
 *  The screen shows the stored list, names a user of this company with a reason and replaces the list whole
 *  on save. Every test drives the screen the way the tenant administrator does (pick, add, write a reason,
 *  save) and reads what the server was asked for.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { hrRouteObjects } from '../hrRoutes'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), put: vi.fn(), post: vi.fn(), patch: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const OFFICERS_PATH = '/api/v1/modules/hr/officers'
const USERS_PATH = '/api/v1/identity/users'

const user = (id: string, name: string, email: string) => ({
  id,
  username: id,
  display_name: name,
  email,
  status: 'active',
  auth_source: 'local',
  inserted_at: '2026-12-01T09:00:00Z',
  updated_at: '2026-12-01T09:00:00Z',
})
const USERS = [
  user('u-1', 'Invented Person One', 'one@example.test'),
  user('u-2', 'Invented Person Two', 'two@example.test'),
  user('u-3', 'Invented Person Three', 'three@example.test'),
]

/** The fake server of the screen: the officer list, the users of the company and the write. */
function fakeServer(officers: string[], onPut?: (body: unknown) => unknown) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === OFFICERS_PATH) return { officers }
    if (path === USERS_PATH) return { items: USERS, next_cursor: null, count: USERS.length }
    return {}
  })
  clientMock.put.mockImplementation(async (_path: string, body: unknown) =>
    onPut ? onPut(body) : { officers: (body as { officers: string[] }).officers },
  )
}

function problem(status: number, detail: string) {
  return { status, message: 'x', code: String(status), details: { type: 'about:blank', title: 'x', status, detail } }
}

function Routes() {
  return useRoutes(hrRouteObjects)
}

function renderPage() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider
        state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['HrOfficersManage'] } }}
      >
        <MemoryRouter initialEntries={['/admin/hr/officers']}>
          <Routes />
        </MemoryRouter>
        <ToastContainer />
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

beforeEach(() => {
  clientMock.get.mockReset()
  clientMock.put.mockReset()
})
afterEach(() => cleanup())

describe('W1 the Chief HR Officer screen', () => {
  it('lists the officers of the company with their names', async () => {
    fakeServer(['u-1', 'u-2'])
    renderPage()
    expect(await screen.findByText('Invented Person One')).toBeInTheDocument()
    expect(screen.getByText('Invented Person Two')).toBeInTheDocument()
    expect(screen.getByText('one@example.test')).toBeInTheDocument()
    // the users of the company are not officers yet
    expect(screen.queryByText('Invented Person Three')).not.toBeInTheDocument()
  })

  it('names a user with a reason and replaces the whole list', async () => {
    fakeServer(['u-1'])
    renderPage()
    await screen.findByText('Invented Person One')

    fireEvent.change(screen.getByLabelText('User'), { target: { value: 'u-3' } })
    fireEvent.click(screen.getByTestId('hr-officers-add'))
    expect(await screen.findByText('Invented Person Three')).toBeInTheDocument()

    fireEvent.change(screen.getByLabelText('Reason'), { target: { value: 'Quarterly staffing plan' } })
    fireEvent.click(screen.getByTestId('hr-officers-save'))

    await waitFor(() => expect(clientMock.put).toHaveBeenCalledTimes(1))
    const [path, body] = clientMock.put.mock.calls[0]
    expect(path).toBe(OFFICERS_PATH)
    expect(body).toEqual({ officers: ['u-1', 'u-3'], reason: 'Quarterly staffing plan' })
    expect(await screen.findByText('Saved. The change is written to the audit log.')).toBeInTheDocument()
  })

  it('removes an officer and saves the list without that user', async () => {
    fakeServer(['u-1', 'u-2'])
    renderPage()
    await screen.findByText('Invented Person One')

    fireEvent.click(screen.getByTestId('hr-officers-remove-u-2'))
    await waitFor(() => expect(screen.queryByText('Invented Person Two')).not.toBeInTheDocument())
    fireEvent.change(screen.getByLabelText('Reason'), { target: { value: 'Left the company' } })
    fireEvent.click(screen.getByTestId('hr-officers-save'))

    await waitFor(() => expect(clientMock.put).toHaveBeenCalledTimes(1))
    expect(clientMock.put.mock.calls[0][1]).toEqual({ officers: ['u-1'], reason: 'Left the company' })
  })

  it('says that nobody holds the HR permission yet when the list is empty', async () => {
    fakeServer([])
    renderPage()
    expect(await screen.findByText('No HR officer yet')).toBeInTheDocument()
    expect(
      screen.getByText('Nobody holds the HR permission in this company until you name someone here.'),
    ).toBeInTheDocument()
  })

  it('keeps the save disabled until the list changes and a reason is written', async () => {
    fakeServer(['u-1'])
    renderPage()
    await screen.findByText('Invented Person One')
    const save = screen.getByTestId('hr-officers-save') as HTMLButtonElement
    expect(save).toBeDisabled()
    expect(screen.getByText('The list is unchanged. Add or remove an officer to save it.')).toBeInTheDocument()

    fireEvent.change(screen.getByLabelText('User'), { target: { value: 'u-3' } })
    fireEvent.click(screen.getByTestId('hr-officers-add'))
    // the list changed, but the reason is still missing: the save stays disabled and says why
    expect(save).toBeDisabled()
    expect(screen.getByText('The reason is written to the audit log with the change.')).toBeInTheDocument()

    fireEvent.change(screen.getByLabelText('Reason'), { target: { value: 'A reason' } })
    await waitFor(() => expect(save).not.toBeDisabled())
  })

  it('shows the refusal of the server and changes nothing', async () => {
    fakeServer(['u-1'], () => {
      throw problem(422, 'invalid_officers')
    })
    renderPage()
    await screen.findByText('Invented Person One')

    fireEvent.change(screen.getByLabelText('User'), { target: { value: 'u-3' } })
    fireEvent.click(screen.getByTestId('hr-officers-add'))
    fireEvent.change(screen.getByLabelText('Reason'), { target: { value: 'A reason' } })
    fireEvent.click(screen.getByTestId('hr-officers-save'))

    expect(await screen.findByText('The list of officers is not valid.')).toBeInTheDocument()
  })

  it('shows a load error with a retry that reads the list again', async () => {
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === USERS_PATH) return { items: USERS, next_cursor: null, count: USERS.length }
      throw { status: 500, message: 'x', code: '500' }
    })
    renderPage()
    expect(await screen.findByText('The HR officer list could not be loaded.')).toBeInTheDocument()

    clientMock.get.mockImplementation(async (path: string) => {
      if (path === OFFICERS_PATH) return { officers: ['u-1'] }
      if (path === USERS_PATH) return { items: USERS, next_cursor: null, count: USERS.length }
      return {}
    })
    fireEvent.click(screen.getByText('Try again'))
    expect(await screen.findByText('Invented Person One')).toBeInTheDocument()
  })
})
