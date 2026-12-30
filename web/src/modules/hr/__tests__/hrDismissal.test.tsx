// @vitest-environment jsdom
/** HR slice H4, build row H4-4 (BP-HR-41): the Dismiss button and the tab of the employee card, the basis
 *  documents, the draft order and the dismissal fields of the order screen. Invented people only (D-261). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import HrEmployeeCardPage from '../HrEmployeeCardPage'
import HrOrderPage from '../HrOrderPage'
import { HrDismissalTab } from '../HrDismissal'
import { HrIntlProvider } from '../hrMessages'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), patch: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const BASE = '/api/v1/modules/hr'
const DOCS = `${BASE}/dismissal-documents`

/** The signers of the employee's company: a director (the default) and a deputy (invented). */
const SIGNER_CHOICES = {
  company_id: 'le-1',
  default_id: 's-1',
  items: [
    { record_id: 's-1', name: 'Invented Director', title: 'Director', valid_from: '2026-01-01', expired: false },
    { record_id: 's-2', name: 'Invented Deputy', title: 'Deputy', valid_from: '2026-01-01', expired: false },
  ],
}
const chooseDeputy = async () => {
  await screen.findByRole('option', { name: /Invented Deputy/ })
  fireEvent.change(document.querySelector('select[name="hr-signer"]')!, { target: { value: 's-2' } })
}

function wrap(node: React.ReactElement) {
  return render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <AccessStateProvider state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] } } as never}>
        <MemoryRouter>
          <HrIntlProvider>{node}</HrIntlProvider>
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}
const type = (label: string, value: string) =>
  fireEvent.change(screen.getByLabelText(label), { target: { value } })
const refused = (detail: string) => Object.assign(new Error(detail), { status: 422, details: { detail } })

beforeEach(() => {
  useUiLocaleStore.setState({ locale: 'en' } as never)
  Object.values(clientMock).forEach((m) => m.mockReset())
  sessionStorage.clear()
})
afterEach(cleanup)

describe('the Dismiss button of the card', () => {
  const card = (status: string) => {
    clientMock.get.mockImplementation(async (path: string) =>
      path === `${BASE}/employees/card-1`
        ? { record_id: 'card-1', surname: 'Invented', name: 'Employee', status }
        : path === `${BASE}/employees/card-1/documents`
          ? { items: [], truncated: false, unlinked_kinds: ['bonus'] }
          : // The registry of the kinds (T-5096): the menu New document is built from it, and the
            // bonus is the one kind of the company's list whose start is a draft.
            path === `${BASE}/order-kinds`
            ? { items: [{ kind: 'bonus', available: true, start: 'draft', permission: 'HrAccess' }] }
            : { items: [], next_cursor: null },
    )
    wrap(<HrEmployeeCardPage id="card-1" />)
  }

  it('opens the dismissal tab of a working employee with the type choice; there is no tab before', async () => {
    card('working')
    const button = await screen.findByTestId('hr-employee-card-dismiss')
    expect(screen.queryByRole('tab', { name: 'Dismissal' })).toBeNull()
    fireEvent.click(button)
    expect(screen.getByRole('tab', { name: 'Dismissal' })).toHaveAttribute('aria-selected', 'true')
    expect(screen.getByLabelText('Type of dismissal')).toBeInTheDocument()
    expect(screen.getByTestId('hr-dismissal-no-effect')).toHaveTextContent('the employee stays working')
  })

  it.each(['candidate', 'dismissed'])('is not offered on a %s card', async (status) => {
    card(status)
    await screen.findByTestId('hr-employee-card-status')
    expect(screen.queryByTestId('hr-employee-card-dismiss')).toBeNull()
  })

  it('a dismissed card is read-only: no change and no new document', async () => {
    card('dismissed')
    expect(await screen.findByText('This card is closed: a dismissed card is read-only.')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-employee-card-edit')).toBeNull()
    fireEvent.click(screen.getByRole('tab', { name: 'Documents' }))
    expect(await screen.findByText('No document yet')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-employee-documents-new')).toBeNull()
  })

  it.each([
    ['dismissed', false],
    ['working', true],
  ])('the Leave tab of a %s card offers the balance correction: %s', async (status, offered) => {
    clientMock.get.mockImplementation(async (path: string) =>
      path === `${BASE}/employees/card-1`
        ? { record_id: 'card-1', surname: 'Invented', name: 'Employee', status }
        : // The read asks for the accrual lines of the months of service (REQ-954), and the answer
          // of the route carries them: the sum, the movements, the day it is valid for, the earned
          // days (null for a card with no assignment) and the accrual lines.
          path === `${BASE}/employees/card-1/leave-balance?accrual=months`
          ? {
              employee_card_id: 'card-1',
              balance: '3',
              movements: [],
              as_of: '2026-12-27',
              earned: null,
              recalculated_balance: '3',
              accrual: [],
            }
          : { items: [], next_cursor: null },
    )
    wrap(<HrEmployeeCardPage id="card-1" initialTab="leave" />)
    await screen.findByTestId('hr-leave-balance')
    expect(screen.queryByTestId('hr-leave-correct') !== null).toBe(offered)
  })

  it('text typed in the dismissal tab makes the card dirty, so closing the pane asks first', async () => {
    const onDirtyChange = vi.fn()
    clientMock.get.mockImplementation(async (path: string) =>
      path === `${BASE}/employees/card-1`
        ? { record_id: 'card-1', surname: 'Invented', name: 'Employee', status: 'working' }
        : { items: [], next_cursor: null },
    )
    wrap(<HrEmployeeCardPage id="card-1" onDirtyChange={onDirtyChange} />)
    fireEvent.click(await screen.findByTestId('hr-employee-card-dismiss'))
    expect(onDirtyChange).not.toHaveBeenCalledWith(true)
    type('City', 'Inventedburg')
    await waitFor(() => expect(onDirtyChange).toHaveBeenLastCalledWith(true))
    type('City', '')
    await waitFor(() => expect(onDirtyChange).toHaveBeenLastCalledWith(false))
  })

  it('the dismissal tab of a card that is not working says why it is empty', async () => {
    // T-4750: the "New order" menu of the register opens the Dismissal tab of the card the officer
    // picked, so the tab of a card that is not working must not be a blank pane.
    clientMock.get.mockImplementation(async (path: string) =>
      path === `${BASE}/employees/card-1`
        ? { record_id: 'card-1', surname: 'Invented', name: 'Employee', status: 'candidate' }
        : { items: [], next_cursor: null },
    )
    wrap(<HrEmployeeCardPage id="card-1" initialTab="dismissal" />)

    expect(await screen.findByRole('tab', { name: 'Dismissal' })).toHaveAttribute('aria-selected', 'true')
    expect(screen.getByTestId('hr-employee-card-dismissal-not-working')).toHaveTextContent(
      'Only a working employee can be dismissed',
    )
    // there is no form to dismiss anybody on such a card
    expect(screen.queryByTestId('hr-dismissal-no-effect')).toBeNull()
  })

  it('a working card keeps the New document menu', async () => {
    card('working')
    fireEvent.click(await screen.findByRole('tab', { name: 'Documents' }))
    expect(await screen.findByTestId('hr-employee-documents-new')).toBeInTheDocument()
  })
})

describe('the dismissal tab', () => {
  it('saves and approves the application, then creates the draft order that rests on it', async () => {
    clientMock.post.mockResolvedValueOnce({ record_id: 'doc-1', kind: 'application', state: 'draft' })
    wrap(<HrDismissalTab cardId="card-1" />)
    expect(screen.queryByTestId('hr-dismissal-create-order')).toBeNull()
    type('Document date', '2026-03-02')
    type('City', 'Inventedburg')
    fireEvent.click(screen.getByTestId('hr-dismissal-save'))
    const approve = await screen.findByTestId('hr-dismissal-approve')
    expect(clientMock.post).toHaveBeenCalledWith(DOCS, {
      kind: 'application', employee_id: 'card-1', document_date: '2026-03-02', place: 'Inventedburg',
    })
    clientMock.post.mockResolvedValueOnce({ record_id: 'doc-1', kind: 'application', state: 'approved' })
    fireEvent.click(approve)
    const create = await screen.findByTestId('hr-dismissal-create-order')
    expect(clientMock.post).toHaveBeenLastCalledWith(`${DOCS}/doc-1/approve`, {})
    expect(create).toBeDisabled()
    type('Last working day', '2026-03-31')
    type('Unused leave, days', '5')
    type('Compensation, tenge', '1 000,50')
    clientMock.post.mockResolvedValueOnce({ record_id: 'order-1' })
    fireEvent.click(create)
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenLastCalledWith(`${BASE}/orders`, {
        kind: 'dismissal',
        order_date: expect.any(String),
        basis: expect.stringContaining('Application of the employee of'),
        employees: ['card-1'],
        body: {
          type: 'agreement', last_working_day: '2026-03-31', application_id: 'doc-1',
          compensation_days: 5, compensation_amount: '1000.50',
        },
      }),
    )
  })

  it('a typed basis does not replace the reason: the order button is held and still says why', () => {
    wrap(<HrDismissalTab cardId="card-1" />)
    fireEvent.click(screen.getByLabelText('No application is needed'))
    type('Last working day', '2026-03-31')
    fireEvent.change(document.getElementById('hr-dismissal-basis')!, { target: { value: 'Invented basis' } })
    const create = screen.getByTestId('hr-dismissal-create-order')
    expect(create).toBeDisabled()
    expect(create).toHaveAccessibleDescription(screen.getByTestId('hr-dismissal-order-hint').textContent!)
  })

  it('an application that is not needed gives the order with the typed reason', async () => {
    wrap(<HrDismissalTab cardId="card-1" />)
    fireEvent.click(screen.getByLabelText('No application is needed'))
    expect(screen.queryByTestId('hr-dismissal-save')).toBeNull()
    type('Last working day', '2026-03-31')
    const create = screen.getByTestId('hr-dismissal-create-order')
    expect(create).toBeDisabled()
    expect(create).toHaveAccessibleDescription(screen.getByTestId('hr-dismissal-order-hint').textContent!)
    type('Why no application is needed', 'Invented agreement on paper')
    clientMock.post.mockResolvedValueOnce({ record_id: 'order-1' })
    fireEvent.click(screen.getByTestId('hr-dismissal-create-order'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(`${BASE}/orders`, expect.objectContaining({
        basis: 'Invented agreement on paper',
        body: { type: 'agreement', last_working_day: '2026-03-31', application_not_needed_reason: 'Invented agreement on paper' },
      })),
    )
  })

  it('a notice sends the signer the officer chose', async () => {
    clientMock.get.mockImplementation(async (path: string) =>
      path === `${BASE}/signers` ? SIGNER_CHOICES : { items: [], next_cursor: null },
    )
    wrap(<HrDismissalTab cardId="card-1" />)
    fireEvent.change(screen.getByLabelText('Type of dismissal'), { target: { value: 'probation' } })
    type('Document date', '2026-03-02')
    type('Grounds', 'Invented ground')
    await chooseDeputy()
    clientMock.post.mockResolvedValueOnce({ record_id: 'doc-2', kind: 'notice', state: 'draft' })
    fireEvent.click(screen.getByTestId('hr-dismissal-save'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(DOCS, expect.objectContaining({ kind: 'notice', signer_id: 's-2' })),
    )
  })

  it('a notice sends its grounds line by line and shows its number once approved', async () => {
    wrap(<HrDismissalTab cardId="card-1" initialType="probation_failed" />)
    expect(screen.queryByLabelText('No application is needed')).toBeNull()
    type('Document date', '2026-03-02')
    type('Grounds', 'First invented ground\n\n  Second invented ground ')
    type('Personal e-mail of the employee', 'invented@example.test')
    clientMock.post.mockResolvedValueOnce({ record_id: 'doc-2', kind: 'notice', state: 'draft' })
    fireEvent.click(screen.getByTestId('hr-dismissal-save'))
    const approve = await screen.findByTestId('hr-dismissal-approve')
    expect(clientMock.post).toHaveBeenCalledWith(DOCS, {
      kind: 'notice', employee_id: 'card-1', document_date: '2026-03-02',
      grounds: ['First invented ground', 'Second invented ground'], personal_email: 'invented@example.test',
    })
    clientMock.post.mockResolvedValueOnce({ record_id: 'doc-2', kind: 'notice', state: 'approved', number: '7' })
    fireEvent.click(approve)
    expect(await screen.findByTestId('hr-dismissal-approved')).toHaveTextContent('Number 7')
    expect(screen.getByLabelText('Basis')).toHaveValue('Notice No. 7 of 2026-03-02')
  })

  it('a draft can be deleted', async () => {
    clientMock.delete.mockResolvedValue(undefined)
    wrap(<HrDismissalTab cardId="card-1" initialDocument={{ record_id: 'doc-1', kind: 'application', state: 'draft', document_date: '2026-03-02' }} />)
    fireEvent.click(screen.getByTestId('hr-dismissal-delete'))
    expect(await screen.findByTestId('hr-dismissal-save')).toBeInTheDocument()
    expect(clientMock.delete).toHaveBeenCalledWith(`${DOCS}/doc-1`)
  })

  it.each([
    ['no_probation', 'This employee has no probation period. Choose another type of dismissal.'],
    ['dismissal_open', 'This employee already has a dismissal order. Open it in the Documents tab.'],
    ['something_new', 'That did not work. Check the fields and try again.'],
  ])('a refusal %s of the server is a plain sentence', async (code, sentence) => {
    clientMock.post.mockRejectedValue(refused(code))
    wrap(<HrDismissalTab cardId="card-1" />)
    fireEvent.click(screen.getByTestId('hr-dismissal-save'))
    expect(await screen.findByText(sentence)).toBeInTheDocument()
  })
})

describe('a basis document of the card after the tab is opened again', () => {
  const stored = (state: string) => ({
    record_id: 'doc-1', kind: 'notice', employee_id: 'card-1', state, document_date: '2026-03-02',
    place: 'Inventedburg', grounds: ['First invented ground', 'Second invented ground'],
    ...(state === 'approved' ? { number: '7' } : {}),
  })
  /** Saves a notice (and approves it when asked), then leaves the tab. */
  const leaveWith = async (state: 'draft' | 'approved') => {
    const view = wrap(<HrDismissalTab cardId="card-1" initialType="probation_failed" />)
    clientMock.post.mockResolvedValueOnce(stored('draft'))
    fireEvent.click(screen.getByTestId('hr-dismissal-save'))
    const approve = await screen.findByTestId('hr-dismissal-approve')
    if (state === 'approved') {
      clientMock.post.mockResolvedValueOnce(stored('approved'))
      fireEvent.click(approve)
      await screen.findByTestId('hr-dismissal-approved')
    }
    view.unmount()
    clientMock.post.mockClear()
  }
  const reads = (answer: () => Promise<unknown>) =>
    clientMock.get.mockImplementation(async (path: string) => (path === `${DOCS}/doc-1` ? answer() : {}))

  it('a saved draft comes back with its type and its text, to approve or to delete', async () => {
    await leaveWith('draft')
    reads(async () => stored('draft'))
    wrap(<HrDismissalTab cardId="card-1" />)
    expect(await screen.findByTestId('hr-dismissal-approve')).toBeInTheDocument()
    expect(screen.getByTestId('hr-dismissal-delete')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-dismissal-save')).toBeNull()
    expect(screen.getByLabelText('City')).toHaveValue('Inventedburg')
    expect(screen.getByLabelText('Grounds')).toHaveValue('First invented ground\nSecond invented ground')
  })

  it('an approved notice comes back with its number, and the order rests on it', async () => {
    await leaveWith('approved')
    reads(async () => stored('approved'))
    wrap(<HrDismissalTab cardId="card-1" />)
    expect(await screen.findByTestId('hr-dismissal-approved')).toHaveTextContent('Number 7')
    type('Last working day', '2026-03-31')
    clientMock.post.mockResolvedValueOnce({ record_id: 'order-1' })
    fireEvent.click(screen.getByTestId('hr-dismissal-create-order'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(`${BASE}/orders`, expect.objectContaining({
        body: { type: 'probation_failed', last_working_day: '2026-03-31', notice_id: 'doc-1' },
      })),
    )
    expect(clientMock.post).toHaveBeenCalledTimes(1)
  })

  it('a document is remembered for its own card only', async () => {
    await leaveWith('draft')
    wrap(<HrDismissalTab cardId="card-2" />)
    expect(screen.getByTestId('hr-dismissal-save')).toBeInTheDocument()
    expect(clientMock.get).not.toHaveBeenCalledWith(`${DOCS}/doc-1`)
  })

  it('a deleted draft is forgotten', async () => {
    await leaveWith('draft')
    reads(async () => stored('draft'))
    const view = wrap(<HrDismissalTab cardId="card-1" />)
    clientMock.delete.mockResolvedValue(undefined)
    fireEvent.click(await screen.findByTestId('hr-dismissal-delete'))
    await screen.findByTestId('hr-dismissal-save')
    view.unmount()
    clientMock.get.mockClear()
    wrap(<HrDismissalTab cardId="card-1" />)
    expect(screen.getByTestId('hr-dismissal-save')).toBeInTheDocument()
    expect(clientMock.get).not.toHaveBeenCalledWith(`${DOCS}/doc-1`)
  })

  it('a document is forgotten once its order is created', async () => {
    await leaveWith('approved')
    reads(async () => stored('approved'))
    const view = wrap(<HrDismissalTab cardId="card-1" />)
    await screen.findByTestId('hr-dismissal-approved')
    type('Last working day', '2026-03-31')
    clientMock.post.mockResolvedValueOnce({ record_id: 'order-1' })
    fireEvent.click(screen.getByTestId('hr-dismissal-create-order'))
    await waitFor(() => expect(sessionStorage.length).toBe(0))
    view.unmount()
  })

  it.each(['cancelled', 'gone'])('a document that is %s by now is forgotten and the form is empty', async (how) => {
    await leaveWith('draft')
    reads(async () => {
      if (how === 'gone') throw Object.assign(new Error('not found'), { status: 404 })
      return stored('cancelled')
    })
    wrap(<HrDismissalTab cardId="card-1" />)
    expect(await screen.findByTestId('hr-dismissal-save')).toBeInTheDocument()
    expect(sessionStorage.length).toBe(0)
  })

  it('a failed read says so and offers a retry, and no second document can be saved meanwhile', async () => {
    await leaveWith('draft')
    reads(async () => {
      throw Object.assign(new Error('down'), { status: 503 })
    })
    wrap(<HrDismissalTab cardId="card-1" />)
    expect(await screen.findByText('The saved document of this employee could not be loaded.')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-dismissal-save')).toBeNull()
    reads(async () => stored('draft'))
    fireEvent.click(screen.getByRole('button', { name: 'Try again' }))
    expect(await screen.findByTestId('hr-dismissal-approve')).toBeInTheDocument()
  })
})

describe('the default dates of the dismissal tab', () => {
  afterEach(() => vi.useRealTimers())

  it('are the day of the tenant, not the day of the browser', async () => {
    vi.useFakeTimers({ toFake: ['Date'] })
    // 10:30 UTC: already the next day at UTC+14, whatever zone the test host is in.
    vi.setSystemTime(new Date(Date.UTC(2031, 2, 2, 10, 30)))
    clientMock.get.mockResolvedValue({ timezone: 'Pacific/Kiritimati' })
    clientMock.post.mockResolvedValue({ record_id: 'doc-9', kind: 'application', state: 'draft' })
    wrap(<HrDismissalTab cardId="card-9" />)
    await waitFor(() => expect(clientMock.get).toHaveBeenCalled())
    await new Promise((resolve) => setTimeout(resolve, 50))
    fireEvent.click(screen.getByTestId('hr-dismissal-save'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(DOCS, expect.objectContaining({ document_date: '2031-03-03' })),
    )
  })
})

describe('the dismissal order on the order screen', () => {
  const draft = {
    record_id: 'order-1', kind: 'dismissal', series: 'ls', state: 'draft', order_date: '2026-03-31',
    basis: 'Invented basis', employees: ['card-1'],
    body: {
      type: 'agreement', last_working_day: '2026-03-31', application_id: 'doc-1', compensation_days: 5,
      position_id: 'pos-1', contract_number: '12',
    },
  }
  beforeEach(() => {
    clientMock.get.mockImplementation(async (path: string) =>
      path === `${BASE}/orders/order-1`
        ? draft
        : { record_id: 'card-1', surname: 'Invented', name: 'Employee', personnel_number: '000001' },
    )
  })

  it('shows the dismissal fields, no bonus lines, and saves without the copied fields', async () => {
    clientMock.patch.mockResolvedValue(draft)
    wrap(<HrOrderPage orderId="order-1" />)
    await waitFor(() => expect(screen.getByLabelText('Unused leave, days')).toHaveValue('5'))
    expect(screen.queryByTestId('hr-order-add-line')).toBeNull()
    type('Unused leave, days', '7')
    fireEvent.click(screen.getByTestId('hr-order-save'))
    await waitFor(() =>
      expect(clientMock.patch).toHaveBeenCalledWith(`${BASE}/orders/order-1`, expect.objectContaining({
        employees: ['card-1'],
        body: { type: 'agreement', last_working_day: '2026-03-31', application_id: 'doc-1', compensation_days: 7 },
      })),
    )
  })

  it('a draft dismissal order can be executed and approved, with no hold note', async () => {
    clientMock.patch.mockResolvedValue(draft)
    clientMock.post.mockResolvedValue({ ...draft, state: 'approved', number: '21' })
    wrap(<HrOrderPage orderId="order-1" />)
    await waitFor(() => expect(screen.getByLabelText('Unused leave, days')).toHaveValue('5'))
    const approve = screen.getByTestId('hr-order-approve')
    expect(approve).toBeEnabled()
    expect(approve).not.toHaveAccessibleDescription()
    fireEvent.click(approve)
    await waitFor(() => expect(clientMock.post.mock.calls.map((call) => call[0])).toContain(`${BASE}/orders/order-1/approve`))
  })
})
