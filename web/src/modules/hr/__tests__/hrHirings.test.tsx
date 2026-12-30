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
import { hrQueryKeys } from '../hrQueryKeys'
import { HR_CARD_FIELDS } from '../HrEmployeeForm'
import { hrMessages } from '../hrMessages'
import { choose } from './hrPickerDriver'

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
/** A hiring whose personal sheet (the last step) is open: the step has no form of its own yet, so the
 *  panel offers the button that completes it (the evidence of the step is the officer's own word). */
const SHEET_HIRING = {
  ...OPEN_HIRING,
  id: 'h-4',
  steps: [
    { step: 'application', state: 'done', reason: null },
    { step: 'contract', state: 'done', reason: null },
    { step: 'hiring_order', state: 'done', reason: null },
    { step: 'deductions', state: 'done', reason: null },
    { step: 'personal_sheet', state: 'open', reason: null },
  ],
  next_step: 'personal_sheet',
  employee_id: 'c-1',
}
/** A closed hiring: every step is done, so no step is open and the panel names no step. */
const CLOSED_HIRING = {
  ...OPEN_HIRING,
  id: 'h-3',
  state: 'closed',
  steps: [
    { step: 'application', state: 'done', reason: null },
    { step: 'contract', state: 'done', reason: null },
    { step: 'hiring_order', state: 'done', reason: null },
    { step: 'deductions', state: 'done', reason: null },
    { step: 'personal_sheet', state: 'done', reason: null },
  ],
  next_step: null,
  employee_id: 'c-1',
  started_at: '2026-12-10T08:00:00Z',
}
const UNIT = { record_id: 'u-1', field_values: { code: 'HR', name: 'Human resources', active: true } }
const POSITION = { record_id: 'p-1', field_values: { code: 'HR-SPEC', name: 'HR specialist', org_unit_id: 'u-1', active: true } }
/** A second invented hiring: the list of the company carries more than one hiring. */
const SECOND_HIRING = { ...OPEN_HIRING, id: 'h-2', started_at: '2026-12-14T08:00:00Z' }

function problem(status: number, detail: string, reason?: string, field?: string) {
  return {
    status,
    message: 'x',
    code: String(status),
    details: {
      type: 'about:blank',
      title: 'x',
      status,
      detail,
      ...(reason ? { reason } : {}),
      ...(field ? { field } : {}),
    },
  }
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

function renderPage(
  at: string,
  permissions: string[] = ['HrAccess'],
  qc = new QueryClient({ defaultOptions: { queries: { retry: false } } }),
) {
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider
        state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions } }}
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
  clientMock.put.mockReset()
  clientMock.patch.mockReset()
  clientMock.delete.mockReset()
})
afterEach(() => cleanup())

describe('B8 the hirings list', () => {
  it('shows the hirings of the company with their state and their open step', async () => {
    fakeServer()
    renderPage('/admin/hr/hirings')
    expect(await screen.findByText('Application')).toBeInTheDocument()
    // The state is read through the test id of the pill, not through its word: the filter of the list
    // offers the same word as an option (the way the orders screen reads its own pill).
    expect(screen.getByTestId('hr-hiring-state-h-1')).toHaveTextContent('Open')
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

  it('refuses the hirings screen to a caller whose access list carries no HR permission', async () => {
    // T-4555 (owner D-276 point 1): the HR access is a ROLE permission and `GET /me/access` carries it, so
    // the route carries `RequirePermission` like the order routes; a caller without it is refused by the SPA.
    fakeServer()
    renderPage('/admin/hr/hirings', [])
    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
  })

  it('offers no action of the header when the server refuses the list', async () => {
    // The rule 3 of the design system (a no-permission state hides the action) and the owner checklist 13
    // (no dead button): the officer without the HR permission cannot start a hiring, so the button of the
    // header is gone next to the refusal of the server — it would only fail on the server.
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === LIST) throw problem(403, 'forbidden')
      return {}
    })
    renderPage('/admin/hr/hirings')
    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-hirings-new')).toBeNull()
    expect(screen.queryByTestId('page-header-actions')).toBeNull()
  })

  it('narrows the list to the state the filter names', async () => {
    // The owner order of 15 Dec 2026: the list of the hirings carries an open/closed filter.
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === LIST) return { items: [OPEN_HIRING, CLOSED_HIRING], truncated: false }
      return {}
    })
    renderPage('/admin/hr/hirings')
    // The rows are waited for through the test id of their state pill: the date of the column is read
    // from the text, and the panel of the hiring shows the same date.
    await screen.findByTestId('hr-hiring-state-h-3')
    expect(screen.getByTestId('hr-hiring-state-h-1')).toBeInTheDocument()

    fireEvent.change(screen.getByLabelText('State'), { target: { value: 'closed' } })

    await waitFor(() => expect(screen.queryByTestId('hr-hiring-state-h-1')).not.toBeInTheDocument())
    expect(screen.getByTestId('hr-hiring-state-h-3')).toBeInTheDocument()
  })

  it('sorts the hirings by the date they started', async () => {
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === LIST) return { items: [OPEN_HIRING, SECOND_HIRING], truncated: false }
      return {}
    })
    renderPage('/admin/hr/hirings')
    await screen.findByText('2026-12-14')
    const rows = () => screen.getAllByTestId('datatable-row').map(r => r.textContent)
    expect(rows()[0]).toContain('2026-12-15')

    fireEvent.click(screen.getByTestId('datatable-header-started_at'))

    await waitFor(() => expect(rows()[0]).toContain('2026-12-14'))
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
    // The step of the personal sheet has no form of its own (the contract, the ticks and the probation came
    // with row B9), so the panel offers the button that completes it and the server refuses it: the
    // evidence of the step is missing.
    fakeServer([SHEET_HIRING], SHEET_HIRING)
    clientMock.post.mockImplementation(async (path: string) => {
      if (path.endsWith('/steps/personal_sheet/complete')) throw problem(422, 'step_evidence_missing')
      return SHEET_HIRING
    })
    renderPage('/admin/hr/hirings/h-4')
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

  it('offers a retry when the hiring could not be loaded', async () => {
    // The rule 3 of the design system: a load error is a banner AND a retry. The list of the same screen
    // has one (HrHiringsPage.tsx); the panel of the hiring had none.
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === LIST) return { items: [OPEN_HIRING], truncated: false }
      if (path.startsWith(`${LIST}/`)) throw problem(500, 'server_error')
      return {}
    })
    renderPage('/admin/hr/hirings/h-1')
    expect(await screen.findByText('The hirings could not be loaded.')).toBeInTheDocument()

    // The retry reads the hiring again.
    const before = clientMock.get.mock.calls.length
    fireEvent.click(screen.getByText('Try again'))
    await waitFor(() => expect(clientMock.get.mock.calls.length).toBeGreaterThan(before))
  })

  it('names no step above the title of a closed hiring', async () => {
    // A hiring with no open step carries no caption: the list shows the dash for it in the column of the
    // step, so the panel named a step that was not current.
    fakeServer([CLOSED_HIRING], CLOSED_HIRING)
    renderPage('/admin/hr/hirings/h-3')
    await screen.findByTestId('hr-hiring-step-application')
    const header = screen.getByTestId('detail-header')
    expect(header.querySelector('.lf-detail-head__path')).toBeNull()
  })
})

/** T-4587: a hiring that will not happen is cancelled with a typed reason. The server refuses it once a
 *  hiring order of the hiring is approved (the cancelling order of H2 is the way then). */
describe('T-4587 the cancel of a hiring', () => {
  /** A cancelled hiring: the state is `cancelled` and the audit entry of the cancel says who, when and
   *  why. */
  const CANCELLED_HIRING = {
    ...OPEN_HIRING,
    id: 'h-4',
    state: 'cancelled',
    steps: [
      { step: 'application', state: 'done', reason: null },
      { step: 'contract', state: 'pending', reason: null },
      { step: 'hiring_order', state: 'pending', reason: null },
      { step: 'deductions', state: 'pending', reason: null },
      { step: 'personal_sheet', state: 'pending', reason: null },
    ],
    next_step: null,
    employee_id: 'c-1',
    cancellation: { by: 'u-1', by_name: 'Aizada S.', at: '2026-12-15T09:00:00Z', reason: 'The candidate withdrew.' },
  }

  it('cancels the hiring with the typed reason', async () => {
    fakeServer()
    renderPage('/admin/hr/hirings/h-1')
    fireEvent.click(await screen.findByTestId('hr-hiring-cancel'))
    fireEvent.change(screen.getByTestId('hr-hiring-cancel-reason'), {
      target: { value: 'The candidate withdrew.' },
    })
    fireEvent.click(screen.getByTestId('hr-hiring-cancel-confirm'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(`${LIST}/h-1/cancel`, { reason: 'The candidate withdrew.' }),
    )
  })

  it('refuses a cancel without a reason and asks for it in plain words', async () => {
    // The reason is required (the owner rule of 15 Dec 2026: where a rule says "not deletable", the
    // end of the record is a cancel with a reason). The screen says so under the field, without a request.
    fakeServer()
    renderPage('/admin/hr/hirings/h-1')
    fireEvent.click(await screen.findByTestId('hr-hiring-cancel'))
    fireEvent.click(screen.getByTestId('hr-hiring-cancel-confirm'))
    expect(
      await screen.findByText('Write why this hiring will not happen.'),
    ).toBeInTheDocument()
    expect(clientMock.post).not.toHaveBeenCalledWith(`${LIST}/h-1/cancel`, expect.anything())
  })

  it('says in plain words that a hiring with an approved order is not cancelled', async () => {
    // The server names the refusal in the `reason` extension and the id of the order next to it: the
    // cancelling order of H2 is the way then.
    fakeServer()
    clientMock.post.mockImplementation(async (path: string) => {
      if (path.endsWith('/cancel')) throw problem(422, 'request refused', 'hiring_order_approved')
      return OPEN_HIRING
    })
    renderPage('/admin/hr/hirings/h-1')
    fireEvent.click(await screen.findByTestId('hr-hiring-cancel'))
    fireEvent.change(screen.getByTestId('hr-hiring-cancel-reason'), {
      target: { value: 'The candidate withdrew.' },
    })
    fireEvent.click(screen.getByTestId('hr-hiring-cancel-confirm'))
    expect(
      await screen.findByText(
        'The hiring order of this hiring is already approved: cancel that order with a cancelling order.',
      ),
    ).toBeInTheDocument()
  })

  it('shows who cancelled the hiring, when and why', async () => {
    fakeServer([CANCELLED_HIRING], CANCELLED_HIRING)
    renderPage('/admin/hr/hirings/h-4')
    const block = await screen.findByTestId('hr-hiring-cancellation')
    expect(block).toHaveTextContent('2026-12-15')
    // The officer is named, not numbered: the screen shows the display name the server resolved and
    // never the raw id (the rule 5 of the design system).
    expect(block).toHaveTextContent('Aizada S.')
    expect(block).not.toHaveTextContent('u-1')
    expect(screen.getByTestId('hr-hiring-cancellation-reason')).toHaveTextContent('The candidate withdrew.')
  })

  it('offers no cancel on a hiring that is not open', async () => {
    // The owner checklist 13 (no dead button): the server refuses the cancel of a closed or a cancelled
    // hiring (`hiring_not_open`), so the action is not offered at all.
    fakeServer([CLOSED_HIRING], CLOSED_HIRING)
    renderPage('/admin/hr/hirings/h-3')
    await screen.findByTestId('hr-hiring-step-application')
    expect(screen.queryByTestId('hr-hiring-cancel')).toBeNull()
  })
})

/** The hirings are ONE screen (the rule 2a of the design system, the owner rule of 15 Dec 2026): the list on
 *  the left, the hiring that is open in the pane on the right, and the address names the open hiring. */
describe('B8 the hirings are one screen', () => {
  /** The fake server of two hirings: the list of the company and each hiring by its id. */
  function twoHirings() {
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === LIST) return { items: [OPEN_HIRING, SECOND_HIRING], truncated: false }
      if (path.endsWith('/h-1')) return OPEN_HIRING
      if (path.endsWith('/h-2')) return SECOND_HIRING
      return {}
    })
    clientMock.post.mockImplementation(async (path: string, body?: unknown) => {
      if (path === ENTITIES) {
        const type = (body as { entity_type?: string } | undefined)?.entity_type
        return { items: type === 'org_unit' ? [UNIT] : [POSITION], next_cursor: null }
      }
      return OPEN_HIRING
    })
  }

  it('keeps the list on the screen when the address names a hiring', async () => {
    twoHirings()
    renderPage('/admin/hr/hirings')
    await screen.findByText('2026-12-15')
    const listNode = screen.getByTestId('registry').querySelector('.lf-reg__list')
    expect(listNode).not.toBeNull()

    fireEvent.click(screen.getByText('2026-12-14'))

    await screen.findByTestId('hr-hiring-step-application')
    // The same DOM node of the list: the screen was not remounted by the change of the address, so the
    // list keeps its rows, its columns and its scroll (the employee screens of the module behave so).
    expect(screen.getByTestId('registry').querySelector('.lf-reg__list')).toBe(listNode)
  })

  it('does not carry an unsaved application into the next hiring', async () => {
    twoHirings()
    renderPage('/admin/hr/hirings')
    // Both hirings are opened once, so the server has them and the panel of the next one opens at once
    // (no skeleton in between: a panel that opens at once keeps the form it had).
    fireEvent.click(await screen.findByText('2026-12-15'))
    await screen.findByTestId('hr-hiring-surname')
    fireEvent.click(screen.getByText('2026-12-14'))
    await screen.findByTestId('hr-hiring-surname')
    fireEvent.click(screen.getByText('2026-12-15'))
    await screen.findByTestId('hr-hiring-surname')

    // The officer types the surname of the candidate and opens the other hiring.
    fireEvent.change(screen.getByTestId('hr-hiring-surname'), { target: { value: 'Aibyn' } })
    fireEvent.click(screen.getByText('2026-12-14'))

    await waitFor(() => expect(screen.getByTestId('hr-hiring-surname')).toHaveValue(''))
  })

  it('keeps the panel open while the form holds something unsent', async () => {
    twoHirings()
    renderPage('/admin/hr/hirings/h-1')
    const field = await screen.findByTestId('hr-hiring-surname')
    fireEvent.change(field, { target: { value: 'Aibyn' } })

    fireEvent.keyDown(field, { key: 'Escape' })

    expect(screen.getByTestId('hr-hiring-step-application')).toBeInTheDocument()
  })

  it('closes the panel with the Escape key when nothing is unsent', async () => {
    twoHirings()
    renderPage('/admin/hr/hirings/h-1')
    await screen.findByTestId('hr-hiring-step-application')

    fireEvent.keyDown(screen.getByTestId('registry'), { key: 'Escape' })

    await waitFor(() => expect(screen.queryByTestId('hr-hiring-step-application')).not.toBeInTheDocument())
  })
})

describe('REQ-971 the position of the application belongs to its unit', () => {
  it('is locked until a unit is chosen, and a new unit drops it', async () => {
    fakeServer()
    const second = { record_id: 'u-2', field_values: { code: 'ACC', name: 'Accounting', parent: 'u-1', active: true } }
    const base = clientMock.post.getMockImplementation() as (path: string, body?: unknown) => Promise<unknown>
    clientMock.post.mockImplementation(async (path: string, body?: unknown) =>
      path === ENTITIES && (body as { entity_type: string }).entity_type === 'org_unit'
        ? { items: [UNIT, second], next_cursor: null }
        : base(path, body),
    )
    renderPage('/admin/hr/hirings/h-1')
    const position = await screen.findByTestId('hr-hiring-position-input')
    expect(position).toBeDisabled()
    expect(screen.getByText('Choose a department first.')).toBeInTheDocument()
    await choose('hr-hiring-unit', 'u-1')
    await choose('hr-hiring-position', 'p-1')
    expect(position).toHaveValue('HR specialist – HR-SPEC')
    await choose('hr-hiring-unit', 'u-2')
    expect(screen.getByTestId('hr-hiring-unit-input')).toHaveValue('ACC – Accounting')
    expect(position).toHaveValue('')
  })
})

describe('B9 the labour contract of the hiring (step 2)', () => {
  it('saves the contract of the hiring and completes the step with it', async () => {
    fakeServer([CONTRACT_HIRING], CONTRACT_HIRING)
    renderPage('/admin/hr/hirings/h-2')
    fireEvent.change(await screen.findByLabelText('Kind of the contract'), { target: { value: 'fixed_term' } })
    fireEvent.change(screen.getByLabelText('Date of the contract'), { target: { value: '2026-12-15' } })
    fireEvent.change(screen.getByLabelText('Start date'), { target: { value: '2026-01-01' } })
    fireEvent.change(screen.getByLabelText('End date'), { target: { value: '2027-01-01' } })
    await choose('hr-hiring-contract-unit', 'u-1')
    await choose('hr-hiring-contract-position', 'p-1')
    fireEvent.change(screen.getByTestId('hr-hiring-contract-salary'), { target: { value: '150000' } })
    fireEvent.change(screen.getByTestId('hr-hiring-contract-probation-months'), { target: { value: '3' } })
    fireEvent.click(screen.getByTestId('hr-hiring-contract-submit'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(
        `${LIST}/h-2/steps/contract/complete`,
        expect.objectContaining({
          kind: 'fixed_term',
          contract_date: '2026-12-15',
          start_date: '2026-01-01',
          end_date: '2027-01-01',
          unit_id: 'u-1',
          position_id: 'p-1',
          salary: '150000',
          probation_months: 3,
        }),
      ),
    )
  })

  it('refuses a fixed-term contract without an end date, with the field named', async () => {
    fakeServer([CONTRACT_HIRING], CONTRACT_HIRING)
    renderPage('/admin/hr/hirings/h-2')
    fireEvent.change(await screen.findByLabelText('Kind of the contract'), { target: { value: 'fixed_term' } })
    fireEvent.change(screen.getByLabelText('Date of the contract'), { target: { value: '2026-12-15' } })
    fireEvent.change(screen.getByLabelText('Start date'), { target: { value: '2026-01-01' } })
    await choose('hr-hiring-contract-unit', 'u-1')
    await choose('hr-hiring-contract-position', 'p-1')
    fireEvent.change(screen.getByTestId('hr-hiring-contract-salary'), { target: { value: '150000' } })
    fireEvent.click(screen.getByTestId('hr-hiring-contract-submit'))
    expect(await screen.findByText('A fixed-term contract needs an end date.')).toBeInTheDocument()
    // Nothing is sent: the server is not asked for a contract that breaks a rule.
    expect(clientMock.post).not.toHaveBeenCalledWith(
      `${LIST}/h-2/steps/contract/complete`,
      expect.anything(),
    )
  })

  it('names the start date in the error of the start date, not the date of the contract', async () => {
    fakeServer([CONTRACT_HIRING], CONTRACT_HIRING)
    renderPage('/admin/hr/hirings/h-2')
    fireEvent.change(await screen.findByLabelText('Kind of the contract'), { target: { value: 'open_ended' } })
    // The date of the contract is written, the start date is not: the error under the start date must
    // name the start date (the rule 10 of the design system: every error names its field).
    fireEvent.change(screen.getByLabelText('Date of the contract'), { target: { value: '2026-12-15' } })
    await choose('hr-hiring-contract-unit', 'u-1')
    await choose('hr-hiring-contract-position', 'p-1')
    fireEvent.change(screen.getByTestId('hr-hiring-contract-salary'), { target: { value: '150000' } })
    fireEvent.click(screen.getByTestId('hr-hiring-contract-submit'))

    const startDate = await screen.findByLabelText('Start date')
    const errorId = startDate.getAttribute('aria-describedby')
    expect(errorId).toBeTruthy()
    expect(document.getElementById(errorId!)).toHaveTextContent('Write the start date of the work.')
    // The message of the date of the contract stands under no field here: the contract date is written.
    expect(screen.queryByText('Write the date of the contract.')).not.toBeInTheDocument()
    expect(clientMock.post).not.toHaveBeenCalledWith(
      `${LIST}/h-2/steps/contract/complete`,
      expect.anything(),
    )
  })

  it('refuses a probation that starts after it ends, with the field named', async () => {
    fakeServer([CONTRACT_HIRING], CONTRACT_HIRING)
    renderPage('/admin/hr/hirings/h-2')
    fireEvent.change(await screen.findByLabelText('Kind of the contract'), { target: { value: 'open_ended' } })
    fireEvent.change(screen.getByLabelText('Date of the contract'), { target: { value: '2026-12-15' } })
    fireEvent.change(screen.getByLabelText('Start date'), { target: { value: '2026-01-01' } })
    await choose('hr-hiring-contract-unit', 'u-1')
    await choose('hr-hiring-contract-position', 'p-1')
    fireEvent.change(screen.getByTestId('hr-hiring-contract-salary'), { target: { value: '150000' } })
    fireEvent.change(screen.getByTestId('hr-hiring-contract-probation-months'), { target: { value: '3' } })
    fireEvent.change(screen.getByLabelText('Probation from'), { target: { value: '2026-03-01' } })
    fireEvent.change(screen.getByLabelText('Probation to'), { target: { value: '2026-02-01' } })
    fireEvent.click(screen.getByTestId('hr-hiring-contract-submit'))
    expect(await screen.findByText('The probation starts after it ends.')).toBeInTheDocument()
    expect(clientMock.post).not.toHaveBeenCalledWith(
      `${LIST}/h-2/steps/contract/complete`,
      expect.anything(),
    )
  })

  it('warns about a probation longer than three months and does not refuse it', async () => {
    fakeServer([CONTRACT_HIRING], CONTRACT_HIRING)
    renderPage('/admin/hr/hirings/h-2')
    fireEvent.change(await screen.findByLabelText('Kind of the contract'), { target: { value: 'open_ended' } })
    fireEvent.change(screen.getByLabelText('Date of the contract'), { target: { value: '2026-12-15' } })
    fireEvent.change(screen.getByLabelText('Start date'), { target: { value: '2026-01-01' } })
    await choose('hr-hiring-contract-unit', 'u-1')
    await choose('hr-hiring-contract-position', 'p-1')
    fireEvent.change(screen.getByTestId('hr-hiring-contract-salary'), { target: { value: '150000' } })
    fireEvent.change(screen.getByTestId('hr-hiring-contract-probation-months'), { target: { value: '6' } })
    expect(
      await screen.findByTestId('hr-hiring-contract-probation-warning'),
    ).toHaveTextContent('The probation is longer than three months.')
  })

  it('proposes the end of the probation from the start of the contract', async () => {
    fakeServer([CONTRACT_HIRING], CONTRACT_HIRING)
    renderPage('/admin/hr/hirings/h-2')
    fireEvent.change(await screen.findByLabelText('Kind of the contract'), { target: { value: 'open_ended' } })
    fireEvent.change(screen.getByLabelText('Date of the contract'), { target: { value: '2026-12-15' } })
    fireEvent.change(screen.getByLabelText('Start date'), { target: { value: '2026-01-31' } })
    fireEvent.change(screen.getByTestId('hr-hiring-contract-probation-months'), { target: { value: '3' } })
    await waitFor(() => expect(screen.getByLabelText('Probation from')).toHaveValue('2026-01-31'))
    // The same day of the month, three months later: the last day of the month after.
    await waitFor(() => expect(screen.getByLabelText('Probation to')).toHaveValue('2026-04-30'))
  })
})

describe('B9 the start of the probation', () => {
  it('follows a corrected start date until the officer writes it', async () => {
    fakeServer([CONTRACT_HIRING], CONTRACT_HIRING)
    renderPage('/admin/hr/hirings/h-2')
    fireEvent.change(await screen.findByLabelText('Start date'), { target: { value: '2026-01-15' } })
    fireEvent.change(screen.getByLabelText('Start date'), { target: { value: '2026-02-15' } })
    fireEvent.change(screen.getByTestId('hr-hiring-contract-probation-months'), { target: { value: '3' } })
    expect(screen.getByLabelText('Probation from')).toHaveValue('2026-02-15')
    fireEvent.change(screen.getByLabelText('Probation from'), { target: { value: '2026-03-01' } })
    fireEvent.change(screen.getByLabelText('Start date'), { target: { value: '2026-02-20' } })
    expect(screen.getByLabelText('Probation from')).toHaveValue('2026-03-01')
  })
})

describe('B9 the contract form names what stops the save', () => {
  const fill = async (skip: 'kind' | 'unit' | 'position') => {
    fakeServer([CONTRACT_HIRING], CONTRACT_HIRING)
    renderPage('/admin/hr/hirings/h-2')
    const kind = await screen.findByLabelText('Kind of the contract')
    if (skip !== 'kind') fireEvent.change(kind, { target: { value: 'open_ended' } })
    fireEvent.change(screen.getByLabelText('Date of the contract'), { target: { value: '2026-12-15' } })
    fireEvent.change(screen.getByLabelText('Start date'), { target: { value: '2026-12-20' } })
    if (skip !== 'unit') {
      await choose('hr-hiring-contract-unit', 'u-1')
      if (skip !== 'position') await choose('hr-hiring-contract-position', 'p-1')
    }
    fireEvent.change(screen.getByTestId('hr-hiring-contract-salary'), { target: { value: '150000' } })
    fireEvent.change(screen.getByTestId('hr-hiring-contract-probation-reason'), { target: { value: 'Not agreed' } })
    fireEvent.click(screen.getByTestId('hr-hiring-contract-submit'))
  }

  const select = (name: string) =>
    document.querySelector(name === 'kind' ? 'select[name="hr-hiring-contract-kind"]' : `input[name="hr-hiring-contract-${name}"]`)

  it.each(['kind', 'unit', 'position'] as const)('shows the error of a missing %s and sends nothing', async (field) => {
    await fill(field)
    const control = select(field) as HTMLSelectElement
    await waitFor(() => expect(control).toHaveAttribute('aria-invalid', 'true'))
    expect(clientMock.post).not.toHaveBeenCalledWith(`${LIST}/h-2/steps/contract/complete`, expect.anything())
  })

  it('drops a typed end date when the kind changes to open-ended and saves', async () => {
    fakeServer([CONTRACT_HIRING], CONTRACT_HIRING)
    renderPage('/admin/hr/hirings/h-2')
    const kind = await screen.findByLabelText('Kind of the contract')
    fireEvent.change(kind, { target: { value: 'fixed_term' } })
    fireEvent.change(screen.getByLabelText('End date'), { target: { value: '2027-12-20' } })
    fireEvent.change(kind, { target: { value: 'open_ended' } })
    fireEvent.change(screen.getByLabelText('Date of the contract'), { target: { value: '2026-12-15' } })
    fireEvent.change(screen.getByLabelText('Start date'), { target: { value: '2026-12-20' } })
    await choose('hr-hiring-contract-unit', 'u-1')
    await choose('hr-hiring-contract-position', 'p-1')
    fireEvent.change(screen.getByTestId('hr-hiring-contract-salary'), { target: { value: '150000' } })
    fireEvent.change(screen.getByTestId('hr-hiring-contract-probation-reason'), { target: { value: 'Not agreed' } })
    fireEvent.click(screen.getByTestId('hr-hiring-contract-submit'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(
        `${LIST}/h-2/steps/contract/complete`,
        expect.objectContaining({ kind: 'open_ended', end_date: '' }),
      ),
    )
  })
})

describe('B9 the org pickers of the contract form', () => {
  const orgServer = (answer: (type: string) => Promise<unknown>) => {
    fakeServer([CONTRACT_HIRING], CONTRACT_HIRING)
    const base = clientMock.post.getMockImplementation() as (path: string, body?: unknown) => Promise<unknown>
    clientMock.post.mockImplementation(async (path: string, body?: unknown) =>
      path === ENTITIES ? answer((body as { entity_type: string }).entity_type) : base(path, body),
    )
    renderPage('/admin/hr/hirings/h-2')
  }

  it('says that the units cannot be read (unitsUnavailable), blocks the save and retries', async () => {
    let down = true
    orgServer(async (type) => {
      if (type === 'org_unit' && down) throw problem(403, 'forbidden')
      return { items: type === 'org_unit' ? [UNIT] : [POSITION], next_cursor: null }
    })
    expect(
      await screen.findByText(/The departments of this company cannot be read, so no contract can be saved here/),
    ).toBeInTheDocument()
    expect(screen.queryByText(/The positions of this company cannot be read/)).not.toBeInTheDocument()
    expect(screen.getByTestId('hr-hiring-contract-submit')).toBeDisabled()

    down = false
    fireEvent.click(screen.getByTestId('hr-hiring-contract-org-retry'))
    await waitFor(() => expect(screen.queryByText(/The departments of this company cannot be read/)).not.toBeInTheDocument())
    expect(screen.getByTestId('hr-hiring-contract-submit')).toBeEnabled()
  })

  it('says that the positions cannot be read (positionsUnavailable)', async () => {
    orgServer(async (type) => {
      if (type === 'org_position') throw problem(500, 'boom')
      return { items: [UNIT], next_cursor: null }
    })
    expect(
      await screen.findByText(/The positions of this company cannot be read, so no contract can be saved here/),
    ).toBeInTheDocument()
    expect(screen.getByTestId('hr-hiring-contract-submit')).toBeDisabled()
  })

  it.each(['org_unit', 'org_position'])('names the limit when the read of %s stops at the bound', async (cut) => {
    orgServer(async (type) => ({
      items: type === 'org_unit' ? [UNIT] : [POSITION],
      next_cursor: type === cut ? 'more' : null,
    }))
    expect(await screen.findByTestId('hr-hiring-contract-org-limited')).toHaveTextContent('Only the first')
  })
})

describe('B9 the tax-deduction ticks of the hiring (step 4)', () => {
  it('saves the ticks on the card of the hiring and completes the step', async () => {
    const DEDUCTIONS_HIRING = {
      ...OPEN_HIRING,
      id: 'h-5',
      steps: [
        { step: 'application', state: 'done', reason: null },
        { step: 'contract', state: 'done', reason: null },
        { step: 'hiring_order', state: 'done', reason: null },
        { step: 'deductions', state: 'open', reason: null },
        { step: 'personal_sheet', state: 'pending', reason: null },
      ],
      next_step: 'deductions',
      employee_id: 'c-1',
    }
    fakeServer([DEDUCTIONS_HIRING], DEDUCTIONS_HIRING)
    renderPage('/admin/hr/hirings/h-5')
    fireEvent.change(await screen.findByLabelText('Date of the statement'), { target: { value: '2026-12-15' } })
    fireEvent.click(screen.getByTestId('hr-hiring-deduction-1'))
    fireEvent.click(screen.getByTestId('hr-hiring-deduction-4'))
    fireEvent.click(screen.getByTestId('hr-hiring-deductions-submit'))
    await waitFor(() =>
      expect(clientMock.put).toHaveBeenCalledWith(
        '/api/v1/modules/hr/employees/c-1/deductions',
        expect.objectContaining({ tax_deduction_1: true, tax_deduction_4: true, tax_deduction_2: false }),
      ),
    )
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(`${LIST}/h-5/steps/deductions/complete`, {}),
    )
  })

  it('opens with the ticks the card already carries and sends them back', async () => {
    const stored = {
      ...OPEN_HIRING,
      id: 'h-5',
      next_step: 'deductions',
      employee_id: 'c-1',
    }
    fakeServer([stored], stored)
    const answer = clientMock.get.getMockImplementation() as (path: string) => Promise<unknown>
    clientMock.get.mockImplementation(async (path: string) =>
      path === `${CANDIDATES}/c-1`
        ? { record_id: 'c-1', tax_deduction_1: true, tax_deduction_3: true, tax_deduction_statement_date: '2026-12-01' }
        : answer(path),
    )
    renderPage('/admin/hr/hirings/h-5')
    expect(await screen.findByLabelText('Date of the statement')).toHaveValue('2026-12-01')
    fireEvent.click(screen.getByTestId('hr-hiring-deductions-submit'))
    await waitFor(() =>
      expect(clientMock.put).toHaveBeenCalledWith(
        '/api/v1/modules/hr/employees/c-1/deductions',
        expect.objectContaining({
          tax_deduction_1: true,
          tax_deduction_2: false,
          tax_deduction_3: true,
          tax_deduction_statement_date: '2026-12-01',
        }),
      ),
    )
  })

  it('shows the banner and no Save when the read of the card fails over a cached card', async () => {
    const stored = { ...OPEN_HIRING, id: 'h-5', next_step: 'deductions', employee_id: 'c-1' }
    fakeServer([stored], stored)
    const answer = clientMock.get.getMockImplementation() as (path: string) => Promise<unknown>
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === `${CANDIDATES}/c-1`) throw problem(500, 'internal')
      return answer(path)
    })
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    qc.setQueryData(hrQueryKeys.employee('tid-hr', 'c-1'), { record_id: 'c-1' })
    renderPage('/admin/hr/hirings/h-5', ['HrAccess'], qc)
    await waitFor(() => expect(clientMock.get).toHaveBeenCalledWith(`${CANDIDATES}/c-1`))
    expect(await screen.findByRole('button', { name: 'Try again' })).toBeInTheDocument()
    expect(screen.queryByTestId('hr-hiring-deductions-submit')).toBeNull()
    expect(clientMock.put).not.toHaveBeenCalled()
  })

  it('says what the nine lines of the statement are', async () => {
    const DEDUCTIONS_HIRING = {
      ...OPEN_HIRING,
      id: 'h-5',
      steps: [
        { step: 'application', state: 'done', reason: null },
        { step: 'contract', state: 'done', reason: null },
        { step: 'hiring_order', state: 'done', reason: null },
        { step: 'deductions', state: 'open', reason: null },
        { step: 'personal_sheet', state: 'pending', reason: null },
      ],
      next_step: 'deductions',
      employee_id: 'c-1',
    }
    fakeServer([DEDUCTIONS_HIRING], DEDUCTIONS_HIRING)
    renderPage('/admin/hr/hirings/h-5')
    // The nine boxes name the kinds of the annex of the order: the officer reads what they tick.
    expect(await screen.findByTestId('hr-hiring-deductions-source')).toHaveTextContent(
      'The nine kinds of tax deduction of annex 1 of the order of the Minister of Finance of 1 February 2018 No. 102.',
    )
  })

  it('refuses the statement without a date, with the field named', async () => {
    const DEDUCTIONS_HIRING = {
      ...OPEN_HIRING,
      id: 'h-5',
      steps: [
        { step: 'application', state: 'done', reason: null },
        { step: 'contract', state: 'done', reason: null },
        { step: 'hiring_order', state: 'done', reason: null },
        { step: 'deductions', state: 'open', reason: null },
        { step: 'personal_sheet', state: 'pending', reason: null },
      ],
      next_step: 'deductions',
      employee_id: 'c-1',
    }
    fakeServer([DEDUCTIONS_HIRING], DEDUCTIONS_HIRING)
    renderPage('/admin/hr/hirings/h-5')
    fireEvent.click(await screen.findByTestId('hr-hiring-deductions-submit'))
    expect(await screen.findByText('Write the date of the statement.')).toBeInTheDocument()
    expect(clientMock.put).not.toHaveBeenCalled()
  })
})

describe('P-13 the approval of the contract on the hiring panel', () => {
  const DONE_CONTRACT = { ...CONTRACT_HIRING, id: 'h-6', next_step: 'hiring_order', contract_id: 'k-1',
    steps: CONTRACT_HIRING.steps.map(st => (st.step === 'contract' ? { ...st, state: 'done' } : st)) }
  const APPROVE = '/api/v1/modules/hr/contracts/k-1/approve'

  function server(approve: () => unknown) {
    fakeServer([DONE_CONTRACT], DONE_CONTRACT)
    clientMock.post.mockImplementation(async (path: string) => {
      if (path === APPROVE) return approve()
      return DONE_CONTRACT
    })
  }

  it('approves the contract and shows its number', async () => {
    server(() => ({ record_id: 'k-1', number: 'TD-0001', state: 'approved' }))
    renderPage('/admin/hr/hirings/h-6')
    const button = await screen.findByTestId('hr-hiring-contract-approve')
    await waitFor(() => expect(button).not.toBeDisabled())
    fireEvent.click(button)
    expect(await screen.findByTestId('hr-hiring-contract-approved')).toHaveTextContent('TD-0001')
    expect(clientMock.post).toHaveBeenCalledWith(APPROVE, {})
  })

  it('says so when the contract is already approved', async () => {
    server(() => {
      throw problem(422, 'contract_already_approved')
    })
    renderPage('/admin/hr/hirings/h-6')
    const button = await screen.findByTestId('hr-hiring-contract-approve')
    await waitFor(() => expect(button).not.toBeDisabled())
    fireEvent.click(button)
    expect(await screen.findByText('The contract is already approved.')).toBeInTheDocument()
  })

  it('offers no approval while the contract step is not done', async () => {
    fakeServer([CONTRACT_HIRING], CONTRACT_HIRING)
    renderPage('/admin/hr/hirings/h-2')
    expect(await screen.findByTestId('hr-hiring-contract-submit')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-hiring-contract-approve')).toBeNull()
  })

  it('never reads the contract through the generic entity query (the server hides HR types)', async () => {
    server(() => ({ record_id: 'k-1', number: 'TD-0001', state: 'approved' }))
    renderPage('/admin/hr/hirings/h-6')
    await screen.findByTestId('hr-hiring-contract-approve')
    const asked = clientMock.post.mock.calls
      .filter(([path]) => path === ENTITIES)
      .map(([, body]) => (body as { entity_type?: string }).entity_type)
    expect(asked).not.toContain('hr_contract')
  })

  it('disables the button and says why when the hiring names no contract', async () => {
    const NONE = { ...DONE_CONTRACT, contract_id: null }
    fakeServer([NONE], NONE)
    renderPage('/admin/hr/hirings/h-6')
    expect(await screen.findByText('The contract of this hiring was not found.')).toBeInTheDocument()
    expect(await screen.findByTestId('hr-hiring-contract-approve')).toBeDisabled()
  })
})

/** REQ-953 (BP-HR-31): the fifth step of the hiring carries the personal sheet of the candidate. The sheet
 *  IS the card: the form of the card fills the step, and the step is closed with the button of the step
 *  (the server asks for no proof of this step, `Letflow.Modules.Hr.HiringProcess.evidence/5`). */
describe('REQ-953 the personal sheet of the hiring (step 5)', () => {
  /** The card of the candidate: the nineteen fields of the personal sheet, in the order of the sheet. */
  const CARD = {
    record_id: 'c-1',
    surname: 'Aibyn',
    name: 'Aliya',
    patronymic: 'Serikovna',
    gender: 'female',
    status: 'candidate',
    birth_date: '1990-04-12',
    birth_place: 'Atyrau',
    citizenship: 'KZ',
    id_doc_kind: 'passport',
    id_doc_number: 'AB1234567',
    id_doc_issuer: 'MVD',
    id_doc_issue_date: '2015-04-12',
    iin: '900101123456',
    registration_address: 'Atyrau, Lenin street 1',
    residence_address: 'Atyrau, Lenin street 1',
    family_data: 'Married, one child',
    education: 'higher',
    pensioner: false,
    disability: false,
  }
  /** The route of the completion of the step: it carries no body (the server refuses a body with keys). */
  const COMPLETE = `${LIST}/h-4/steps/personal_sheet/complete`

  /** The fake server of the panel of the sheet: the hiring of the step, the card of the candidate, the
   *  answer of the write of the card and the answer of the completion of the step. */
  function sheetServer(write?: () => unknown) {
    fakeServer([SHEET_HIRING], SHEET_HIRING)
    const get = clientMock.get.getMockImplementation() as (path: string) => Promise<unknown>
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === `${CANDIDATES}/c-1`) return CARD
      // The four dictionaries of the card: the picker of a field of the sheet asks for the list of the
      // dictionary and for the name of the code the card carries.
      const parts = path.split('/')
      if (parts[3] === 'dictionaries') {
        if (parts.length === 5) return { items: [] }
        return { code: parts[5], names: { en: parts[5] }, active: true }
      }
      return get(path)
    })
    clientMock.patch.mockImplementation(async () => (write ? write() : CARD))
    clientMock.post.mockImplementation(async (path: string) =>
      path === COMPLETE ? { ...SHEET_HIRING, state: 'closed', next_step: null } : SHEET_HIRING,
    )
  }

  /** The officer changes the place of birth of the candidate and saves the sheet. */
  function saveSheet(): void {
    fireEvent.change(screen.getByLabelText(/^Place of birth/), {
      target: { value: 'Atyrau, Saran street 12' },
    })
    fireEvent.click(screen.getByTestId('hr-hiring-personal-sheet-save'))
  }

  /** No call completed the step: a refused sheet leaves the hiring open. */
  function noCompletion(): void {
    expect(clientMock.post.mock.calls.map(([path]) => String(path))).not.toContain(COMPLETE)
  }

  it('shows the nineteen fields of the sheet with the values of the card', async () => {
    sheetServer()
    renderPage('/admin/hr/hirings/h-4')
    await screen.findByTestId('hr-hiring-personal-sheet-save')

    // The fields of the sheet, in the order of the card (`HR_CARD_FIELDS`): the form of the step is the
    // form of the card, not a second copy of the nineteen fields.
    const section = screen.getByText('The personal sheet of the candidate').closest('section') as HTMLElement
    const labels = Array.from(section.querySelectorAll('label')).map(label =>
      (label.textContent ?? '').replace('*', '').trim(),
    )
    expect(labels).toEqual(HR_CARD_FIELDS.map(field => hrMessages.en[`hr.card.field.${field.key}`]))

    // The values of the card are in the fields.
    expect(screen.getByLabelText(/^Surname/)).toHaveValue('Aibyn')
    expect(screen.getByLabelText(/^Place of birth/)).toHaveValue('Atyrau')
    expect(screen.getByLabelText(/^Date of birth/)).toHaveValue('1990-04-12')
    expect(screen.getByLabelText(/^Gender/)).toHaveValue('female')
    expect(screen.getByLabelText(/^Status/)).toHaveValue('candidate')
    expect(screen.getByLabelText('Document number')).toHaveValue('AB1234567')
    expect(screen.getByLabelText('IIN')).toHaveValue('900101123456')
  })

  it('saves the sheet through the route of the card and closes the step with the button of the step', async () => {
    sheetServer()
    renderPage('/admin/hr/hirings/h-4')
    await screen.findByTestId('hr-hiring-personal-sheet-save')
    saveSheet()

    // The write of the sheet goes to the route of the card, with the fields the officer changed.
    await waitFor(() =>
      expect(clientMock.patch).toHaveBeenCalledWith(`${CANDIDATES}/c-1`, {
        birth_place: 'Atyrau, Saran street 12',
      }),
    )
    expect(await screen.findByText('The personal sheet is saved.')).toBeInTheDocument()

    // The step is closed with the button of the step, and the call carries no body.
    fireEvent.click(screen.getByTestId('hr-hiring-complete'))
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(COMPLETE, {}))
  })

  it('shows the refusal of a field under that field and closes the step nowhere', async () => {
    // A value the server refuses (a date that is not a date): the refusal stands under the field that
    // caused it, and the step stays open.
    sheetServer(() => {
      throw problem(422, 'request refused', 'field_invalid', 'birth_place')
    })
    renderPage('/admin/hr/hirings/h-4')
    await screen.findByTestId('hr-hiring-personal-sheet-save')
    saveSheet()

    const field = screen.getByLabelText(/^Place of birth/)
    await waitFor(() => expect(field).toHaveAttribute('aria-invalid', 'true'))
    const described = field.getAttribute('aria-describedby')
    expect(described).toBeTruthy()
    expect(document.getElementById(described!)).toHaveTextContent('This value is not accepted.')
    noCompletion()
  })

  it('shows the refusal of a key that is not a field of the form and closes the step nowhere', async () => {
    // The org keys of the card (the unit, the position, the personnel number) belong to the org employee:
    // they never change through this form, and the server names the key it refused.
    sheetServer(() => {
      throw problem(422, 'request refused', 'field_not_allowed', 'org_unit_id')
    })
    renderPage('/admin/hr/hirings/h-4')
    await screen.findByTestId('hr-hiring-personal-sheet-save')
    saveSheet()

    expect(await screen.findByText(/This field cannot be changed here\./)).toBeInTheDocument()
    expect(await screen.findByText(/The personal sheet is not saved/)).toBeInTheDocument()
    noCompletion()
  })

  it('shows the refusal of a read-only card and closes the step nowhere', async () => {
    // A dismissed card and an archived card are read-only (`Letflow.Modules.Hr.Cards.check_writable/1`).
    sheetServer(() => {
      throw problem(422, 'request refused', 'card_read_only')
    })
    renderPage('/admin/hr/hirings/h-4')
    await screen.findByTestId('hr-hiring-personal-sheet-save')
    saveSheet()

    expect(await screen.findByText(/A dismissed card is read-only\./)).toBeInTheDocument()
    noCompletion()
  })

  it('shows the refusal of a card of another tenant and closes the step nowhere', async () => {
    sheetServer(() => {
      throw problem(404, 'request refused')
    })
    renderPage('/admin/hr/hirings/h-4')
    await screen.findByTestId('hr-hiring-personal-sheet-save')
    saveSheet()

    expect(await screen.findByText(/That employee card does not exist\./)).toBeInTheDocument()
    noCompletion()
  })

  it('shows the refusal of a caller without the HR permission and closes the step nowhere', async () => {
    sheetServer(() => {
      throw problem(403, 'forbidden')
    })
    renderPage('/admin/hr/hirings/h-4')
    await screen.findByTestId('hr-hiring-personal-sheet-save')
    saveSheet()

    expect(await screen.findByText(/You may not change the employee cards of this company\./)).toBeInTheDocument()
    noCompletion()
  })

  it('refuses the panel of the hiring to a caller whose access list carries no HR permission', async () => {
    // The permission walk: the form of the step is shown to a caller whose role carries the HR grant, and
    // a caller without it is refused by the SPA (the route carries `RequirePermission`).
    sheetServer()
    renderPage('/admin/hr/hirings/h-4', [])
    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
    expect(clientMock.patch).not.toHaveBeenCalled()
    noCompletion()
  })
})
