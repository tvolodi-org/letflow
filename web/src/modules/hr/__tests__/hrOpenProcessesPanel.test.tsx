// @vitest-environment jsdom
/** BP-HR-73 (gap analysis P-15): the panel "My open HR processes" of the home page. It asks the server for the
 *  caller's own open hirings (`?mine=true`), names the open step of each and Continue opens the hiring. The panel
 *  reaches the page through the registry, only for an installed module and a holder of the HR access. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { getHomePanels } from '@/modules/registry'
import HrOpenProcessesPanel from '../hrOpenProcessesPanel'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), put: vi.fn(), post: vi.fn(), patch: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const MINE = '/api/v1/modules/hr/hirings?mine=true'

function renderPanel() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <MemoryRouter initialEntries={['/dashboard']}>
        <Routes>
          <Route path="/dashboard" element={<HrOpenProcessesPanel />} />
          <Route path="/admin/hr/hirings/:id" element={<div data-testid="hiring-opened" />} />
        </Routes>
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

beforeEach(() => vi.clearAllMocks())
afterEach(cleanup)

describe('BP-HR-73 the panel My open HR processes', () => {
  it('P1 asks for own hirings only, names the open step, and Continue opens the hiring', async () => {
    clientMock.get.mockResolvedValue({
      items: [{ id: 'h-7', state: 'open', steps: [], next_step: 'contract', started_by: 'u-1', started_at: '2026-12-15T08:00:00Z' }],
      truncated: false,
    })
    renderPanel()
    expect(await screen.findByTestId('hr-open-process-row')).toHaveTextContent('Labour contract')
    expect(clientMock.get).toHaveBeenCalledWith(MINE)
    fireEvent.click(screen.getByRole('button', { name: 'Continue' }))
    await waitFor(() => expect(screen.getByTestId('hiring-opened')).toBeInTheDocument())
  })

  it('P2 an empty list shows the empty text and no Continue', async () => {
    clientMock.get.mockResolvedValue({ items: [], truncated: false })
    renderPanel()
    expect(await screen.findByTestId('hr-open-processes-empty')).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'Continue' })).toBeNull()
  })

  it('P3 the registry offers the panel to an installed hr module and a holder of the access only', () => {
    const installed = [{ module_id: 'hr' }] as never
    expect(getHomePanels(installed, (p) => p === 'HrAccess')).toHaveLength(1)
    expect(getHomePanels(installed, () => false)).toHaveLength(0)
    expect(getHomePanels([] as never, () => true)).toHaveLength(0)
  })
})
