// @vitest-environment jsdom
/** HR slice H2, row W2 (BP-HR-24): the order numbering of the Chief HR Officer.
 *
 *  Every test drives the screen the way the officer does (read the numbering, set the last used
 *  number of a series with a reason) and reads what the server was asked for. The numbers of the
 *  fixtures are invented (D-261).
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
const clientMock = vi.hoisted(() => ({ get: vi.fn(), put: vi.fn(), post: vi.fn(), patch: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const SERIES = '/api/v1/modules/hr/series'

/** The three HR series of an invented company and one line of its gap log. */
const NUMBERING = {
  series: [
    { series: 'ls', key: 'hr.order.ls', letters: 'Л/С', period: 'none', counter: 21, next_number: 22 },
    { series: 'k', key: 'hr.order.k', letters: 'К', period: 'year', counter: 3, next_number: 4 },
    { series: 'p', key: 'hr.order.p', letters: 'П', period: 'year', counter: 0, next_number: 1 },
  ],
  gap_log: [{ number: 3, formatted: 'HR-03-К', series: 'k', outcome: 'gap', inserted_at: '2026-12-01T10:00:00Z' }],
}

function problem(status: number, detail: string) {
  return { status, message: 'x', code: String(status), details: { type: 'about:blank', title: 'x', status, detail } }
}

/** The fake server of the screen: the numbering of the company and the counter route. A refusal of
 *  the counter route is the second argument. */
function fakeServer(numbering: unknown = NUMBERING, putRefusal: unknown = null) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === SERIES) return numbering
    return {}
  })
  if (putRefusal) clientMock.put.mockRejectedValue(putRefusal)
  else clientMock.put.mockResolvedValue({ key: 'hr.order.ls', period: 'none', old: 21, new: 21 })
}

function renderPage(at = '/admin/hr/series') {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider
        state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] } }}
      >
        <MemoryRouter initialEntries={[at]}>
          <Routes />
        </MemoryRouter>
        <ToastContainer />
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

function Routes() {
  return useRoutes(hrRouteObjects)
}

beforeEach(() => {
  clientMock.get.mockReset()
  clientMock.put.mockReset()
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  clientMock.delete.mockReset()
})
afterEach(() => cleanup())

describe('W2 the order numbering', () => {
  it('shows the last used number of every series and the number that follows it', async () => {
    fakeServer()
    renderPage()
    expect(await screen.findByText('Order numbering')).toBeInTheDocument()
    // the counter of the Л/С series and the number that follows it
    expect(await screen.findByText('21')).toBeInTheDocument()
    expect(screen.getByText('22')).toBeInTheDocument()
    expect(screen.getByText('Л/С')).toBeInTheDocument()
    // the gap log of the HR series
    expect(await screen.findByText('HR-03-К')).toBeInTheDocument()
    expect(screen.getByText('Stays used (a gap)')).toBeInTheDocument()
  })

  it('says that the gap log is cut at the cap of the server, and only then', async () => {
    const gap = (n: number) => ({ number: n, formatted: `HR-${n}-К`, series: 'k', outcome: 'gap', inserted_at: '2026-12-01T10:00:00Z' })
    fakeServer({ ...NUMBERING, gap_log: Array.from({ length: 50 }, (_, i) => gap(100 - i)) })
    renderPage()
    expect(await screen.findByTestId('list-truncated')).toHaveTextContent('Only the newest 50 lines of the gap log are shown.')
    cleanup()
    fakeServer({ ...NUMBERING, gap_log: Array.from({ length: 49 }, (_, i) => gap(100 - i)) })
    renderPage()
    await screen.findByText('HR-100-К')
    expect(screen.queryByTestId('list-truncated')).toBeNull()
  })

  it('sets the last used number of a series with a reason', async () => {
    fakeServer()
    renderPage()
    await screen.findByText('Order numbering')

    fireEvent.click(await screen.findByTestId('hr-series-set-ls'))
    const number = await screen.findByTestId('hr-series-number')
    expect(number).toHaveValue(21)
    fireEvent.change(number, { target: { value: '21' } })
    fireEvent.change(screen.getByTestId('hr-series-reason'), { target: { value: 'The register was checked' } })
    fireEvent.click(screen.getByText('Save the number'))

    await waitFor(() =>
      expect(clientMock.put).toHaveBeenCalledWith('/api/v1/number-sequences/hr.order.ls/counter', {
        counter: 21,
        reason: 'The register was checked',
      }),
    )
    expect(await screen.findByText('The number is saved. The change is written to the audit log.')).toBeInTheDocument()
  })

  it('refuses a number below an issued one with a readable sentence and changes nothing', async () => {
    fakeServer(NUMBERING, problem(422, 'below_issued'))
    renderPage()
    await screen.findByText('Order numbering')

    fireEvent.click(await screen.findByTestId('hr-series-set-ls'))
    const number = await screen.findByTestId('hr-series-number')
    fireEvent.change(number, { target: { value: '20' } })
    fireEvent.change(screen.getByTestId('hr-series-reason'), { target: { value: 'Too low' } })
    fireEvent.click(screen.getByText('Save the number'))

    expect(
      await screen.findByText('That number is below a number already issued. Nothing was changed.'),
    ).toBeInTheDocument()
    // the counter of the series is unchanged on the screen
    expect(screen.getByText('21')).toBeInTheDocument()
  })

  it('says why the numbering could not be loaded and offers the retry', async () => {
    clientMock.get.mockRejectedValue(problem(500, 'boom'))
    renderPage()
    expect(await screen.findByText('The numbering could not be loaded.')).toBeInTheDocument()
    expect(screen.getByText('Try again')).toBeInTheDocument()
  })

  it('says that the HR module is not installed in this company', async () => {
    clientMock.get.mockRejectedValue(problem(404, 'not_found'))
    renderPage()
    expect(await screen.findByText('The HR module is not installed in this company.')).toBeInTheDocument()
  })
})
