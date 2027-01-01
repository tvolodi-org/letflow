// @vitest-environment jsdom
/** HR slice H5, build row H5-6 (BP-HR-51, BP-HR-52): the tab "Leave" of the employee card (balance
 *  movements, correction, application with the counted days, the holidays line, the end-date helper,
 *  the warnings, the order) and the leave fields of the order screen. Invented people only (D-261). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import HrOrderPage from '../HrOrderPage'
import { HrLeaveTab } from '../HrLeaveTab'
import { HrIntlProvider } from '../hrMessages'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), patch: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const BASE = '/api/v1/modules/hr'
/** The answer of the balance read: the stored sum, the movements and the recalculation. */
const BALANCE = {
  employee_card_id: 'card-1',
  balance: '-3.50',
  movements: [
    { id: 'm1', date: '2026-06-10', kind: 'taken', days: '-5.00' },
    { id: 'm2', date: '2026-05-02', kind: 'correction', days: '1.50', reason: 'Invented opening balance' },
  ],
  as_of: '2026-12-27',
  earned: '4.50',
  recalculated_balance: '1.00',
  accrual: [
    { date: '2026-10-01', days: '1.50' },
    { date: '2026-11-01', days: '1.50' },
    { date: '2026-12-01', days: '1.50' },
  ],
}
/** A card with no assignment row: the accrual starts at the first assignment, so the server sends
 *  no earned days (`earned` is null) and no accrual line. */
const NO_ASSIGNMENT = {
  employee_card_id: 'card-1',
  balance: '3.25',
  movements: [{ id: 'm1', date: '2026-05-02', kind: 'correction', days: '3.25', reason: 'Invented opening balance' }],
  as_of: '2026-12-27',
  earned: null,
  recalculated_balance: '3.25',
  accrual: [],
}
const draft = (days: number, extra: object = {}) => ({
  record_id: 'app-1',
  state: 'draft',
  count: { days, excluded: ['2026-03-09'], setting: 'excluded' },
  balance: '10.00',
  warnings: [],
  ...extra,
})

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
const openForm = async () => {
  wrap(<HrLeaveTab cardId="card-1" working />)
  fireEvent.click(await screen.findByTestId('hr-leave-start'))
}
const fillDates = () => {
  type('Leave from', '2026-03-02')
  type('Leave to', '2026-03-13')
}

beforeEach(() => {
  useUiLocaleStore.setState({ locale: 'en' } as never)
  Object.values(clientMock).forEach((m) => m.mockReset())
  clientMock.get.mockResolvedValue(BALANCE)
})
afterEach(cleanup)

describe('the balance of the card', () => {
  it('reads the balance with the accrual lines of the months of service and shows the sum and the movements', async () => {
    wrap(<HrLeaveTab cardId="card-1" working />)
    expect(await screen.findByTestId('hr-leave-balance')).toHaveTextContent('-3.50')
    expect(clientMock.get).toHaveBeenCalledWith(`${BASE}/employees/card-1/leave-balance?accrual=months`)
    expect(screen.getAllByText('Taken').length).toBeGreaterThan(0)
    expect(screen.getAllByText('Invented opening balance').length).toBeGreaterThan(0)
    // The hint says that the earned days are added to the balance of the card.
    expect(
      screen.getByText('Days taken, returned and corrected. The days earned by service are added to the balance of the card.'),
    ).toBeInTheDocument()
  })

  it('shows the recalculated balance, the earned days, the day it is valid for and the accrual lines', async () => {
    wrap(<HrLeaveTab cardId="card-1" working />)
    expect(await screen.findByTestId('hr-leave-recalculated')).toHaveTextContent('1.00')
    expect(screen.getByTestId('hr-leave-earned')).toHaveTextContent('4.50')
    const asOf = screen.getByTestId('hr-leave-as-of').textContent ?? ''
    expect(asOf).toContain('2026')
    expect(asOf).toContain('27')
    expect(screen.getByText('Accrual by month')).toBeInTheDocument()
    const lines = within(screen.getByTestId('hr-leave-accrual')).getAllByTestId('datatable-cell-days')
    expect(lines.map((cell) => cell.textContent)).toEqual(['1.50', '1.50', '1.50'])
    // The lines add up to the earned days.
    const sum = lines.reduce((acc, cell) => acc + Number(cell.textContent), 0).toFixed(2)
    expect(sum).toBe('4.50')
    expect(screen.getByTestId('hr-leave-earned')).toHaveTextContent(sum)
  })

  it('a card without an assignment shows the recalculated balance, no earned-days line and no accrual line', async () => {
    clientMock.get.mockResolvedValue(NO_ASSIGNMENT)
    wrap(<HrLeaveTab cardId="card-1" working />)
    expect(await screen.findByTestId('hr-leave-recalculated')).toHaveTextContent('3.25')
    expect(screen.queryByTestId('hr-leave-earned')).not.toBeInTheDocument()
    expect(within(screen.getByTestId('hr-leave-accrual')).queryAllByTestId('datatable-row')).toHaveLength(0)
    expect(screen.getByText('No full month of service yet, so there is no accrual line.')).toBeInTheDocument()
  })

  it('an answer without the accrual key shows the empty accrual and does not break the card', async () => {
    // A copy of the answer of a server that does not know the query `accrual=months` carries no
    // accrual key at all: the tab shows the empty accrual instead of dying on it.
    clientMock.get.mockResolvedValue({ ...BALANCE, accrual: undefined })
    wrap(<HrLeaveTab cardId="card-1" working />)
    expect(await screen.findByTestId('hr-leave-recalculated')).toHaveTextContent('1.00')
    expect(screen.getByTestId('hr-leave-earned')).toHaveTextContent('4.50')
    expect(within(screen.getByTestId('hr-leave-accrual')).queryAllByTestId('datatable-row')).toHaveLength(0)
    expect(screen.getByText('No full month of service yet, so there is no accrual line.')).toBeInTheDocument()
  })

  it('a failed read shows the load error with the retry', async () => {
    clientMock.get.mockRejectedValue({ status: 500 })
    wrap(<HrLeaveTab cardId="card-1" working />)
    expect(await screen.findByText('The leave balance could not be loaded.')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Try again' })).toBeInTheDocument()
  })

  it('a caller without the HR access is refused by the server and the tab shows the notice of the SPA', async () => {
    clientMock.get.mockRejectedValue({ status: 403 })
    wrap(<HrLeaveTab cardId="card-1" working />)
    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-leave-balance')).not.toBeInTheDocument()
  })

  it('offers no leave to an employee who does not work, and says why', async () => {
    wrap(<HrLeaveTab cardId="card-1" working={false} />)
    await screen.findByTestId('hr-leave-balance')
    expect(screen.queryByTestId('hr-leave-start')).not.toBeInTheDocument()
    expect(screen.getByTestId('hr-leave-not-working')).toHaveTextContent('only to a working employee')
  })

  it('a correction sends the days with a dot and the reason; a refusal of R7 is shown', async () => {
    wrap(<HrLeaveTab cardId="card-1" working />)
    fireEvent.click(await screen.findByTestId('hr-leave-correct'))
    type('Days to add', '1,5')
    clientMock.post.mockRejectedValueOnce({ details: { detail: 'reason_required' } })
    fireEvent.click(screen.getByTestId('hr-leave-correction-save'))
    expect(await screen.findByText('Write the reason for the correction.')).toBeInTheDocument()
    type('Reason for the correction', 'Invented reason')
    clientMock.post.mockResolvedValueOnce({ id: 'm3' })
    fireEvent.click(screen.getByTestId('hr-leave-correction-save'))
    await waitFor(() => expect(screen.queryByTestId('hr-leave-correction')).not.toBeInTheDocument())
    expect(clientMock.post).toHaveBeenLastCalledWith(`${BASE}/employees/card-1/leave-balance/corrections`, {
      days: '1.5',
      reason: 'Invented reason',
    })
  })
})

describe('the leave application', () => {
  it('saves a draft and shows the counted days, the holidays not counted and the balance', async () => {
    await openForm()
    fillDates()
    clientMock.post.mockResolvedValueOnce(draft(11))
    fireEvent.click(screen.getByTestId('hr-leave-save'))
    expect(await screen.findByTestId('hr-leave-days')).toHaveTextContent('11')
    expect(screen.getByTestId('hr-leave-holidays')).toHaveTextContent('Public holidays not counted: 1')
    expect(screen.getByTestId('hr-leave-preview-balance')).toHaveTextContent('10.00')
    expect(clientMock.post).toHaveBeenCalledWith(
      `${BASE}/leave-applications`,
      expect.objectContaining({ employee_id: 'card-1', leave_type: 'annual_leave', date_from: '2026-03-02', date_to: '2026-03-13' }),
    )
  })

  it('shows the warnings of the server: balance exceeded, a colleague on leave, no calendar', async () => {
    await openForm()
    fillDates()
    clientMock.post.mockResolvedValueOnce(
      draft(11, {
        warnings: [{ code: 'balance_exceeded', excess: '1.00' }, { code: 'colleague_on_leave' }, { code: 'calendar_missing', year: 2027 }],
      }),
    )
    fireEvent.click(screen.getByTestId('hr-leave-save'))
    expect(await screen.findByTestId('hr-leave-warning-balance_exceeded')).toHaveTextContent('by 1.00 days')
    expect(screen.getByTestId('hr-leave-warning-colleague_on_leave')).toBeInTheDocument()
    expect(screen.getByTestId('hr-leave-warning-calendar_missing')).toHaveTextContent('2027')
  })

  it('shows a refusal of the server (R4) and keeps the form', async () => {
    await openForm()
    fillDates()
    clientMock.post.mockRejectedValueOnce({ details: { detail: 'leave_overlap' } })
    fireEvent.click(screen.getByTestId('hr-leave-save'))
    expect(await screen.findByText('The employee already has an approved leave in this period.')).toBeInTheDocument()
    expect(screen.getByTestId('hr-leave-save')).toBeInTheDocument()
  })

  it('the end-date helper moves the end on by the days the server did not count', async () => {
    await openForm()
    type('Leave from', '2026-03-02')
    type('Days of leave', '10')
    clientMock.post.mockResolvedValueOnce(draft(9))
    clientMock.patch.mockResolvedValueOnce(draft(10))
    fireEvent.click(screen.getByTestId('hr-leave-propose'))
    await waitFor(() => expect(screen.getByLabelText('Leave to')).toHaveValue('2026-03-12'))
    expect(clientMock.post.mock.calls[0]?.[1]).toMatchObject({ date_to: '2026-03-11' })
    expect(clientMock.patch).toHaveBeenCalledWith(`${BASE}/leave-applications/app-1`, expect.objectContaining({ date_to: '2026-03-12' }))
  })

  it('the end-date helper goes past a first span that holds only public holidays', async () => {
    await openForm()
    type('Leave from', '2026-03-21')
    type('Days of leave', '3')
    const zero = { details: { detail: 'leave_days_zero' } }
    clientMock.post.mockRejectedValueOnce(zero).mockRejectedValueOnce(zero).mockResolvedValueOnce(draft(1))
    clientMock.patch.mockResolvedValueOnce(draft(3))
    fireEvent.click(screen.getByTestId('hr-leave-propose'))
    await waitFor(() => expect(screen.getByLabelText('Leave to')).toHaveValue('2026-03-27'))
    expect(clientMock.post.mock.calls.map((c) => c[1].date_to)).toEqual(['2026-03-23', '2026-03-24', '2026-03-25'])
    expect(clientMock.patch).toHaveBeenCalledWith(`${BASE}/leave-applications/app-1`, expect.objectContaining({ date_to: '2026-03-27' }))
    expect(screen.queryByText('This period has no day of leave to count.')).not.toBeInTheDocument()
  })

  it('a change after the count hides the old count and holds the approval until it is counted again', async () => {
    await openForm()
    fillDates()
    clientMock.post.mockResolvedValueOnce(draft(11))
    fireEvent.click(screen.getByTestId('hr-leave-save'))
    await screen.findByTestId('hr-leave-days')
    type('Leave to', '2026-03-20')
    expect(screen.queryByTestId('hr-leave-preview')).not.toBeInTheDocument()
    expect(screen.getByTestId('hr-leave-approve')).toBeDisabled()
    expect(screen.getByTestId('hr-leave-recount')).toBeInTheDocument()
    clientMock.patch.mockResolvedValueOnce(draft(16))
    fireEvent.click(screen.getByTestId('hr-leave-save'))
    expect(await screen.findByTestId('hr-leave-days')).toHaveTextContent('16')
    expect(screen.getByTestId('hr-leave-approve')).toBeEnabled()
    expect(screen.queryByTestId('hr-leave-recount')).not.toBeInTheDocument()
  })

  it('approves the draft and creates the leave order from it', async () => {
    await openForm()
    fillDates()
    clientMock.post.mockResolvedValueOnce(draft(11))
    fireEvent.click(screen.getByTestId('hr-leave-save'))
    await screen.findByTestId('hr-leave-approve')
    clientMock.post.mockResolvedValueOnce({ record_id: 'app-1', state: 'approved', counted_days: 11 })
    fireEvent.click(screen.getByTestId('hr-leave-approve'))
    expect(await screen.findByTestId('hr-leave-approved')).toHaveTextContent('Days counted: 11')
    clientMock.post.mockResolvedValueOnce({ record_id: 'order-9' })
    fireEvent.click(screen.getByTestId('hr-leave-create-order'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenLastCalledWith(
        `${BASE}/orders`,
        expect.objectContaining({ kind: 'leave', employees: ['card-1'], body: { application_id: 'app-1' } }),
      ),
    )
  })

  it('an application that is not needed gives an order with the typed dates', async () => {
    await openForm()
    fireEvent.click(screen.getByLabelText('No application is needed'))
    type('Why no application is needed', 'Invented reason')
    clientMock.post.mockResolvedValueOnce({ record_id: 'app-2', state: 'not_needed' })
    fireEvent.click(screen.getByTestId('hr-leave-mark-not-needed'))
    await screen.findByTestId('hr-leave-not-needed-done')
    expect(screen.getByTestId('hr-leave-create-order')).toBeDisabled()
    fillDates()
    clientMock.post.mockResolvedValueOnce({ record_id: 'order-9' })
    fireEvent.click(screen.getByTestId('hr-leave-create-order'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenLastCalledWith(
        `${BASE}/orders`,
        expect.objectContaining({
          body: { application_id: 'app-2', leave_type: 'annual_leave', date_from: '2026-03-02', date_to: '2026-03-13' },
        }),
      ),
    )
  })
})

describe('the leave order', () => {
  const order = (state: string, body: object, extra: object = {}) => ({
    record_id: 'order-9',
    kind: 'leave',
    series: 'k',
    state,
    order_date: '2026-02-20',
    basis: 'Invented application',
    employees: ['card-1'],
    body: { application_id: 'app-1', leave_type: 'annual_leave', date_from: '2026-03-02', date_to: '2026-03-13', ...body },
    ...extra,
  })

  it('a draft shows the fields with the count, and a save keeps the cited application', async () => {
    clientMock.get.mockResolvedValue(order('draft', {}, { count: { days: 11, excluded: ['2026-03-09'], setting: 'excluded' }, balance: '10.00' }))
    clientMock.patch.mockResolvedValue(order('draft', {}))
    wrap(<HrOrderPage orderId="order-9" />)
    expect(await screen.findByTestId('hr-leave-days')).toHaveTextContent('11')
    type('Pay with the salary of month', 'February')
    fireEvent.click(screen.getByTestId('hr-order-save'))
    await waitFor(() =>
      expect(clientMock.patch).toHaveBeenCalledWith(
        `${BASE}/orders/order-9`,
        expect.objectContaining({
          employees: ['card-1'],
          body: { application_id: 'app-1', leave_type: 'annual_leave', date_from: '2026-03-02', date_to: '2026-03-13', pay_month: 'February' },
        }),
      ),
    )
  })

  it('a cleared pay month is sent as null, so the server does not take it from the application again', async () => {
    clientMock.get.mockResolvedValue(order('draft', { pay_month: 'February' }))
    clientMock.patch.mockResolvedValue(order('draft', {}))
    wrap(<HrOrderPage orderId="order-9" />)
    await waitFor(() => expect(screen.getByLabelText('Pay with the salary of month')).toHaveValue('February'))
    type('Pay with the salary of month', '')
    fireEvent.click(screen.getByTestId('hr-order-save'))
    await waitFor(() => expect(clientMock.patch).toHaveBeenCalled())
    expect(clientMock.patch.mock.calls[0]?.[1].body.pay_month).toBeNull()
  })

  it('a refused approval names the year without a calendar (R5)', async () => {
    clientMock.get.mockResolvedValue(order('draft', {}))
    clientMock.post.mockRejectedValue({ details: { detail: 'calendar_missing', year: 2027 } })
    wrap(<HrOrderPage orderId="order-9" />)
    fireEvent.click(await screen.findByTestId('hr-order-approve'))
    expect(await screen.findByText('The working calendar for year 2027 is not entered.')).toBeInTheDocument()
  })

  it('an approved order shows the stored count', async () => {
    clientMock.get.mockResolvedValue(order('approved', { counted_days: 11, excluded_holidays: 1 }))
    wrap(<HrOrderPage orderId="order-9" />)
    expect(await screen.findByTestId('hr-leave-order-stored')).toHaveTextContent('Days counted: 11. Public holidays not counted: 1.')
  })
})

// T-5634: the dates of the leave tab are the day of the tenant (the server's `today`), not the browser's.
describe('the day of the tenant (T-5634)', () => {
  /** A day no browser clock can show. */
  const TENANT_TODAY = '2031-01-01'

  it('dates the application and its leave order on the day of the tenant', async () => {
    clientMock.get.mockImplementation(async (path: string) =>
      path.startsWith(`${BASE}/working-calendar`)
        ? { items: [], year: 2031, source: 'company', schedule: { hours_per_day: 8 }, today: TENANT_TODAY }
        : BALANCE,
    )
    await openForm()
    await waitFor(() => expect(screen.getByLabelText('Application date')).toHaveValue(TENANT_TODAY))
    fillDates()
    clientMock.post.mockResolvedValueOnce(draft(10))
    fireEvent.click(screen.getByTestId('hr-leave-save'))
    await screen.findByTestId('hr-leave-approve')
    clientMock.post.mockResolvedValueOnce({ record_id: 'app-1', state: 'approved', counted_days: 10 })
    fireEvent.click(screen.getByTestId('hr-leave-approve'))
    await screen.findByTestId('hr-leave-approved')
    clientMock.post.mockResolvedValueOnce({ record_id: 'order-9' })
    fireEvent.click(screen.getByTestId('hr-leave-create-order'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenLastCalledWith(`${BASE}/orders`, expect.objectContaining({ order_date: TENANT_TODAY })),
    )
    expect(clientMock.post).toHaveBeenCalledWith(
      `${BASE}/leave-applications`,
      expect.objectContaining({ application_date: TENANT_TODAY }),
    )
  })
})
