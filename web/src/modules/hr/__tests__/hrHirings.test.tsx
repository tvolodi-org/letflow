// @vitest-environment jsdom
/** HR slice H3, row B8 (BP-HR-31): the hirings list, the hiring process and the application form.
 *
 *  Every test drives the screens the way the Chief HR Officer does (read the list, start a hiring,
 *  create the candidate of the application step, mark a step not needed) and reads what the server was
 *  asked for. The people of the fixtures are invented (D-261).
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

const LIST = '/api/v1/modules/hr/hirings'
const CANDIDATES = '/api/v1/modules/hr/employees'
const ENTITIES = '/api/v1/entities/query'

/** An invented hiring whose first step is open. */
const OPEN_HIRING = {
  id: 'h-1',
  state: 'open',
  steps: [
    { step: 'application', state: 'open', reason: null },
    { step: 'contract', state: 'pending', reason: null },
    { step: 'hiring_order', state: 'pending', reason: null },
    { step: 'deductions', state: 'pending', reason: null },
    { step: 'personal_sheet', state: 'pending', reason: null },
  ],
  next_step: 'application',
  employee_id: null,
  started_by: 'u-1',
  started_at: '2026-12-15T08:00:00Z',
}
/** The same hiring with the contract step open: the application step is done. */
const CONTRACT_HIRING = {
  ...OPEN_HIRING,
  id: 'h-2',
  steps: [
    { step: 'application', state: 'done', reason: null },
    { step: 'contract', state: 'open', reason: null },
    { step: 'hiring_order', state: 'pending', reason: null },
    { step: 'deductions', state: 'pending', reason: null },
    { step: 'personal_sheet', state: 'pending', reason: null },
  ],
  next_step: 'contract',
  employee_id: 'c-1',
}
const UNIT = { record_id: 'u-1', field_values: { code: 'HR', name: 'Human resources', active: true } }
const POSITION = { record_id: 'p-1', field_values: { code: 'HR-SPEC', name: 'HR specialist', org_unit_id: 'u-1', active: true } }

function problem(status: number, detail: string) {
  return { status, message: 'x', code: String(status), details: { type: 'about:blank', title: 'x', status, detail } }
}

/** The fake server of the screens: the hirings, one hiring, the org refs and the candidate card. */
function fakeServer(items: unknown[] = [OPEN_HIRING], one: unknown = OPEN_HIRING) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === LIST) return { items, truncated: false }
    if (path.startsWith(`${LIST}/`)) return one
    return {}
  })
  clientMock.post.mockImplementation(async (path: string, body?: unknown) => {
    if (path === ENTITIES) {
      const type = (body as { entity_type?: string } | undefined)?.entity_type
      return { items: type === 'org_unit' ? [UNIT] : [POSITION], next_cursor: null }
    }
    if (path === CANDIDATES) {
      return { record_id: 'c-9', surname: 'Aibyn', name: 'Aliya', gender: 'female', status: 'candidate', personnel_number: 'HR-0007' }
    }
    if (path === LIST) return one
    return one
  })
}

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
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  clientMock.delete.mockReset()
})
afterEach(() => cleanup())

describe('B8 the hirings list', () => {
  it('shows the hirings of the company with their state and their open step', async () => {
    fakeServer()
    renderPage('/admin/hr/hirings')
    expect(await screen.findByText('Application')).toBeInTheDocument()
    expect(screen.getByText('Open')).toBeInTheDocument()
    expect(screen.getByText('2026-12-15')).toBeInTheDocument()
  })

  it('says when the company has no hiring yet', async () => {
    fakeServer([])
    renderPage('/admin/hr/hirings')
    expect(await screen.findByText('No hiring yet')).toBeInTheDocument()
  })

  it('says why a new hiring could not be started', async () => {
    fakeServer()
    clientMock.post.mockImplementation(async (path: string) => {
      if (path === LIST) throw problem(409, 'definition_not_active')
      return OPEN_HIRING
    })
    renderPage('/admin/hr/hirings')
    fireEvent.click(await screen.findByTestId('hr-hirings-new'))
    expect(
      await screen.findByText('The hiring process is not active in this company yet.'),
    ).toBeInTheDocument()
  })

  it('starts a hiring and opens it in the detail pane', async () => {
    fakeServer()
    renderPage('/admin/hr/hirings')
    fireEvent.click(await screen.findByTestId('hr-hirings-new'))
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(LIST, {}))
  })
})

describe('B8 the hiring process', () => {
  it('shows the five steps of the hiring with their state', async () => {
    fakeServer()
    renderPage('/admin/hr/hirings/h-1')
    expect(await screen.findByText('Labour contract')).toBeInTheDocument()
    expect(screen.getByText('Hiring order')).toBeInTheDocument()
    expect(screen.getByText('Tax-deduction statement')).toBeInTheDocument()
    expect(screen.getByText('Personal sheet')).toBeInTheDocument()
    expect(screen.getByTestId('hr-hiring-step-application')).toHaveTextContent('To do')
    expect(screen.getByTestId('hr-hiring-step-contract')).toHaveTextContent('Later')
  })

  it('creates the candidate of the application step and completes the step with its card', async () => {
    fakeServer()
    renderPage('/admin/hr/hirings/h-1')
    fireEvent.change(await screen.findByTestId('hr-hiring-surname'), { target: { value: 'Aibyn' } })
    fireEvent.change(screen.getByTestId('hr-hiring-name'), { target: { value: 'Aliya' } })
    fireEvent.change(screen.getByTestId('hr-hiring-patronymic'), { target: { value: 'Serikovna' } })
    fireEvent.change(screen.getByTestId('hr-hiring-personnel-number'), { target: { value: 'HR-0007' } })
    fireEvent.click(screen.getByTestId('hr-hiring-application-submit'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(CANDIDATES, expect.objectContaining({ surname: 'Aibyn', status: 'candidate' })),
    )
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(`${LIST}/h-1/steps/application/complete`, { employee_id: 'c-9' }),
    )
  })

  it('shows the warning of the same names of another card of the company', async () => {
    fakeServer()
    clientMock.post.mockImplementation(async (path: string, body?: unknown) => {
      if (path === ENTITIES) {
        const type = (body as { entity_type?: string } | undefined)?.entity_type
        return { items: type === 'org_unit' ? [UNIT] : [POSITION], next_cursor: null }
      }
      if (path === CANDIDATES) {
        return {
          record_id: 'c-9',
          surname: 'Aibyn',
          name: 'Aliya',
          gender: 'female',
          status: 'candidate',
          personnel_number: 'HR-0007',
          warnings: ['same_full_name'],
        }
      }
      return OPEN_HIRING
    })
    renderPage('/admin/hr/hirings/h-1')
    fireEvent.change(await screen.findByTestId('hr-hiring-surname'), { target: { value: 'Aibyn' } })
    fireEvent.change(screen.getByTestId('hr-hiring-name'), { target: { value: 'Aliya' } })
    fireEvent.change(screen.getByTestId('hr-hiring-personnel-number'), { target: { value: 'HR-0007' } })
    fireEvent.click(screen.getByTestId('hr-hiring-application-submit'))
    expect(
      await screen.findByTestId('hr-hiring-same-name'),
    ).toHaveTextContent('Another card of this company carries the same names. Check it before you go on.')
  })

  it('refuses the completion of a step whose evidence is missing with a readable sentence', async () => {
    fakeServer([CONTRACT_HIRING], CONTRACT_HIRING)
    clientMock.post.mockImplementation(async (path: string) => {
      if (path.endsWith('/steps/contract/complete')) throw problem(422, 'step_evidence_missing')
      return CONTRACT_HIRING
    })
    renderPage('/admin/hr/hirings/h-2')
    fireEvent.click(await screen.findByTestId('hr-hiring-complete'))
    expect(
      await screen.findByText('The evidence of this step is missing: do the form of the step first.'),
    ).toBeInTheDocument()
  })

  it('marks the open step not needed with a typed reason', async () => {
    fakeServer()
    renderPage('/admin/hr/hirings/h-1')
    fireEvent.click(await screen.findByTestId('hr-hiring-not-needed'))
    fireEvent.change(screen.getByTestId('hr-hiring-not-needed-reason'), { target: { value: 'The candidate withdrew.' } })
    fireEvent.click(screen.getByTestId('hr-hiring-not-needed-confirm'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(`${LIST}/h-1/steps/application/not-needed`, {
        reason: 'The candidate withdrew.',
      }),
    )
  })

  it('refuses to mark the hiring order not needed with a readable sentence', async () => {
    fakeServer([CONTRACT_HIRING], CONTRACT_HIRING)
    clientMock.post.mockImplementation(async (path: string) => {
      if (path.endsWith('/not-needed')) throw problem(422, 'step_required')
      return CONTRACT_HIRING
    })
    renderPage('/admin/hr/hirings/h-2')
    fireEvent.click(await screen.findByTestId('hr-hiring-not-needed'))
    fireEvent.change(screen.getByTestId('hr-hiring-not-needed-reason'), { target: { value: 'Not needed.' } })
    fireEvent.click(screen.getByTestId('hr-hiring-not-needed-confirm'))
    expect(
      await screen.findByText(
        'The hiring order cannot be marked not needed: a hiring without it is not a hiring.',
      ),
    ).toBeInTheDocument()
  })
})
