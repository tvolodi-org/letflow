// @vitest-environment jsdom
/** T-4829, the gap analysis P-03 (BP-HR-23): the section of the history under the order screen.
 *
 *  The route of the history is the one of the gap analysis P-02 (`GET /orders/:id/history`, T-4826): it
 *  answers the facts of the life of the order, oldest first, with the actor and the instant of every
 *  fact. The screen shows what happened, who did it and when; the actor is a name, never a raw id, and
 *  a fact the screen does not know keeps its key in the mono style.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { hrRouteObjects } from '../hrRoutes'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({
  get: vi.fn(),
  put: vi.fn(),
  post: vi.fn(),
  patch: vi.fn(),
  delete: vi.fn(),
  postFile: vi.fn(),
  getBlob: vi.fn(),
}))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const LIST = '/api/v1/modules/hr/orders'
const HISTORY_PATH = `${LIST}/o-1/history`
const SETTINGS = '/api/v1/tenant/settings'

/** An invented order of the К series. */
const ORDER = {
  record_id: 'o-1',
  kind: 'bonus',
  series: 'k',
  state: 'approved',
  order_date: '2026-12-01',
  basis: 'Plan of the quarter',
  employees: ['c-1'],
  number: 'HR-2026-03-К',
}

/** The facts of the life of the order: the oldest first, with the actor and the instant of each. The
 *  last fact has no actor: a system write shows nothing but the instant. */
const FACTS = [
  { event: 'created', actor_id: 'u-1', actor_display_name: 'Invented Officer', at: '2026-12-01T09:15:00Z' },
  { event: 'approved', actor_id: 'u-1', actor_display_name: 'Invented Officer', at: '2026-12-01T09:20:00Z' },
  { event: 'printed', actor_id: null, actor_display_name: null, at: '2026-12-01T10:05:00Z' },
]

/** The fake server: the order, its history and the settings of the tenant. */
function fakeServer(history: unknown = { items: FACTS, truncated: false }) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === HISTORY_PATH) return history
    if (path === `${LIST}/o-1`) return ORDER
    if (path === LIST) return { items: [ORDER], truncated: false }
    if (path === SETTINGS) return { tenant_id: 'tid-hr', app_name: 'Steppe Supply LLP', timezone: 'Asia/Almaty' }
    return {}
  })
}

/** The calls of the history of the order. */
const historyCalls = () => clientMock.get.mock.calls.filter((c) => c[0] === HISTORY_PATH)

function renderPage(at: string) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider
        state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] } }}
      >
        <MemoryRouter initialEntries={[at]}>
          <Routes />
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

function Routes() {
  return useRoutes(hrRouteObjects)
}

beforeEach(() => {
  clientMock.get.mockReset()
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  clientMock.delete.mockReset()
})
afterEach(() => cleanup())

describe('the history of the order (the gap analysis P-03, BP-HR-23)', () => {
  it('asks the server for the history of the order and shows every fact of it, oldest first', async () => {
    fakeServer()
    renderPage('/admin/hr/orders/o-1')
    const facts = await screen.findAllByTestId('datatable-cell-event')
    expect(facts.map((cell) => cell.textContent)).toEqual(['Created', 'Approved', 'Printed'])
    await waitFor(() => expect(historyCalls().length).toBeGreaterThan(0))
    expect(historyCalls()[0][0]).toBe(HISTORY_PATH)
  })

  it('names the actor and never shows a raw id', async () => {
    fakeServer()
    renderPage('/admin/hr/orders/o-1')
    const actors = await screen.findAllByTestId('datatable-cell-actor_display_name')
    // a system write has no name: the cell says nothing, not a broken word
    expect(actors.map((cell) => cell.textContent)).toEqual([
      'Invented Officer',
      'Invented Officer',
      '—',
    ])
    // the id of the actor is never on the screen
    expect(screen.queryByText('u-1')).not.toBeInTheDocument()
  })

  it('says that the order has no history yet when the server sends no fact', async () => {
    fakeServer({ items: [], truncated: false })
    renderPage('/admin/hr/orders/o-1')
    expect(await screen.findByText('The order has no history yet.')).toBeInTheDocument()
  })

  it('says that the history is cut when the server sends more facts than it read', async () => {
    fakeServer({ items: FACTS, truncated: true })
    renderPage('/admin/hr/orders/o-1')
    expect(
      await screen.findByText('The history is cut: it holds more facts than this page shows.'),
    ).toBeInTheDocument()
  })

  it('shows the banner with the retry when the server refuses the history', async () => {
    fakeServer()
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === HISTORY_PATH) throw { status: 500, message: 'x', code: '500' }
      if (path === `${LIST}/o-1`) return ORDER
      if (path === LIST) return { items: [ORDER], truncated: false }
      if (path === SETTINGS) return { tenant_id: 'tid-hr', app_name: 'Steppe Supply LLP', timezone: 'Asia/Almaty' }
      return {}
    })
    renderPage('/admin/hr/orders/o-1')
    expect(await screen.findByText('The history of the order could not be loaded.')).toBeInTheDocument()
    expect(screen.getByText('Try again')).toBeInTheDocument()
  })

  it('asks for no history for a draft that is not saved yet', async () => {
    fakeServer()
    renderPage('/admin/hr/orders/new')
    expect(await screen.findByText('Bonus')).toBeInTheDocument()
    await waitFor(() => expect(clientMock.get.mock.calls.length).toBeGreaterThan(0))
    expect(historyCalls()).toHaveLength(0)
  })
})
