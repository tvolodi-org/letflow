// @vitest-environment jsdom
/** T-4699 (BP-HR-72): the director reads and prints the orders waiting for signature in the EXISTING order
 *  register, read-only. The panel under test is `web/src/modules/hr/HrSignOrders.tsx` (the route objects
 *  of `../hrRoutes` mount it). The orders of the fixtures are invented (D-261). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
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
const saveBlobMock = vi.hoisted(() => vi.fn())
vi.mock('@/lib/saveBlob', () => ({ saveBlob: saveBlobMock }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const BASE = '/api/v1/modules/hr'
const ROW = {
  id: 'o-1',
  kind: 'bonus',
  number: 'HR-2026-03-К',
  order_date: '2026-12-01',
  employee: 'Aidar B. +1',
  state: 'approved',
}
const ONE = {
  id: 'o-1',
  kind: 'bonus',
  state: 'approved',
  title: 'Quarter bonus',
  number: 'HR-2026-03-К',
  order_date: '2026-12-01',
  basis: 'Plan of the quarter',
}

function fakeServer(listStatus?: number, oneStatus?: number, order?: Record<string, unknown>) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === `${BASE}/orders-for-signature`) {
      if (listStatus) throw { status: listStatus, message: 'x' }
      return { items: [ROW], truncated: false }
    }
    if (path === `${BASE}/orders-for-signature/o-1`) {
      if (oneStatus) throw { status: oneStatus, message: 'x' }
      return { ...ONE, ...order }
    }
    if (path === '/api/v1/tenant/settings') return { tenant_id: 'tid-hr', timezone: 'Asia/Almaty' }
    return { items: [], truncated: false }
  })
  clientMock.postFile.mockResolvedValue({ blob: new Blob(['pdf']), contentType: 'application/pdf', contentDisposition: null })
}

function renderAt(at: string, permissions: string[]) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  const Routes = () => useRoutes(hrRouteObjects)
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions } }}>
        <MemoryRouter initialEntries={[at]}>
          <Routes />
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  saveBlobMock.mockReset()
})
afterEach(() => cleanup())

describe('the director reads the order register', () => {
  it('shows the waiting orders with the D3 columns, from the sign-read route only', async () => {
    fakeServer()
    renderAt('/admin/hr/orders', ['HrOrdersSignRead'])
    expect(await screen.findByText('Orders waiting for signature')).toBeInTheDocument()
    expect(await screen.findByText('HR-2026-03-К')).toBeInTheDocument()
    expect(screen.getByText('Aidar B. +1')).toBeInTheDocument()
    expect(screen.getByText('Bonus')).toBeInTheDocument()
    expect(screen.getByTestId('hr-order-state-o-1')).toHaveTextContent('Approved')
    // the ready filter is on by default
    expect(screen.getByLabelText('State')).toHaveValue('waiting')
    const paths = clientMock.get.mock.calls.map((c) => c[0] as string)
    expect(paths).toContain(`${BASE}/orders-for-signature`)
    expect(paths).not.toContain(`${BASE}/orders`)
  })

  it('opens the order read-only: printed fields, one Print action, no write buttons', async () => {
    fakeServer()
    renderAt('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    expect(await screen.findByTestId('hr-sign-order-fields')).toHaveTextContent('Plan of the quarter')
    expect(screen.getByTestId('hr-sign-order-print')).toBeInTheDocument()
    for (const id of ['hr-orders-new', 'hr-orders-print-register', 'hr-orders-print-empty', 'hr-order-print']) {
      expect(screen.queryByTestId(id)).not.toBeInTheDocument()
    }
    for (const name of [/approve/i, /execute/i, /cancel/i, /delete/i, /save/i, /close/i]) {
      expect(screen.queryByRole('button', { name })).not.toBeInTheDocument()
    }
  })

  it('prints on the sign-read route', async () => {
    fakeServer()
    renderAt('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    fireEvent.click(await screen.findByTestId('hr-sign-order-print'))
    fireEvent.click((await screen.findAllByRole('menuitem'))[0])
    await waitFor(() => expect(clientMock.postFile).toHaveBeenCalled())
    expect(clientMock.postFile.mock.calls[0][0]).toContain(`${BASE}/orders-for-signature/o-1/print?format=pdf`)
    expect(clientMock.post).not.toHaveBeenCalled()
  })

  it('shows the ordinary not-found state when the server answers 404', async () => {
    fakeServer(undefined, 404)
    renderAt('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    expect(await screen.findByText('The order could not be loaded.')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-sign-order-print')).not.toBeInTheDocument()
  })
})

describe('the panel of the order draws what the answer carries (REQ-950)', () => {
  it('draws the names of the employees as the server sends them: one string', async () => {
    fakeServer(undefined, undefined, { employees: 'Aidar B., Saule K.' })
    renderAt('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    const fields = await screen.findByTestId('hr-sign-order-fields')
    expect(screen.getByTestId('hr-sign-order-employees')).toHaveTextContent('Aidar B., Saule K.')
    expect(fields).toHaveTextContent('Employees')
  })

  it('draws the lines of the order: the employee and the amount of every line', async () => {
    fakeServer(undefined, undefined, {
      employees: 'Aidar B., Saule K.',
      lines: [
        { no: '1', employee: 'Aidar B.', amount: '1500.50' },
        { no: '2', employee: 'Saule K.', amount: '2500.00' },
      ],
    })
    renderAt('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    const lines = await screen.findByTestId('hr-sign-order-lines')
    expect(within(lines).getByText('Employee')).toBeInTheDocument()
    expect(within(lines).getByText('Amount')).toBeInTheDocument()
    expect(within(lines).getByText('Aidar B.')).toBeInTheDocument()
    expect(within(lines).getByText('1500.50')).toBeInTheDocument()
    expect(within(lines).getByText('Saule K.')).toBeInTheDocument()
    expect(within(lines).getByText('2500.00')).toBeInTheDocument()
  })

  it('draws the fields of the kind of a transfer order', async () => {
    fakeServer(undefined, undefined, {
      kind: 'transfer',
      employees: 'Aidar B.',
      lines: [],
      new_unit: 'Производство',
      new_position: 'Инженер',
      from_date: '01.02.2026',
    })
    renderAt('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    const fields = await screen.findByTestId('hr-sign-order-fields')
    // a kind without lines still shows the names of its employees (criterion 1: every kind)
    expect(screen.getByTestId('hr-sign-order-employees')).toHaveTextContent('Aidar B.')
    expect(within(fields).getByText('New department')).toBeInTheDocument()
    expect(within(fields).getByText('Производство')).toBeInTheDocument()
    expect(within(fields).getByText('New position')).toBeInTheDocument()
    expect(within(fields).getByText('Инженер')).toBeInTheDocument()
    expect(within(fields).getByText('The date the move begins')).toBeInTheDocument()
    expect(within(fields).getByText('2026-02-01')).toBeInTheDocument()
    // a kind without lines shows no table of lines at all
    expect(screen.queryByTestId('hr-sign-order-lines')).not.toBeInTheDocument()
    expect(screen.queryByTestId('hr-sign-order-days')).not.toBeInTheDocument()
  })

  it('draws the fields of the kind of a cancelling order', async () => {
    fakeServer(undefined, undefined, {
      kind: 'cancellation',
      employees: 'Aidar B.',
      lines: [],
      cancels_number: '№ 01-К',
      cancels_date: '03.01.2026',
    })
    renderAt('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    const fields = await screen.findByTestId('hr-sign-order-fields')
    expect(within(fields).getByText('Number of the cancelled order')).toBeInTheDocument()
    expect(within(fields).getByText('№ 01-К')).toBeInTheDocument()
    expect(within(fields).getByText('Date of the cancelled order')).toBeInTheDocument()
    expect(within(fields).getByText('2026-01-03')).toBeInTheDocument()
  })

  it('draws the days, the consent and the pay note of a weekend work', async () => {
    fakeServer(undefined, undefined, {
      kind: 'weekend_work',
      employees: 'Aidar B.',
      lines: [],
      dates: [
        { no: '1', date: '09.01.2026', hours: '8' },
        { no: '2', date: '10.01.2026', hours: '4' },
      ],
      consent: '+',
      pay_note: 'Аванс',
    })
    renderAt('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    const days = await screen.findByTestId('hr-sign-order-days')
    expect(within(days).getByText('Date')).toBeInTheDocument()
    expect(within(days).getByText('Hours')).toBeInTheDocument()
    expect(within(days).getByText('2026-01-09')).toBeInTheDocument()
    expect(within(days).getByText('8')).toBeInTheDocument()
    expect(within(days).getByText('2026-01-10')).toBeInTheDocument()
    expect(within(days).getByText('4')).toBeInTheDocument()
    const fields = await screen.findByTestId('hr-sign-order-fields')
    expect(within(fields).getByText('The consent of the employee is obtained')).toBeInTheDocument()
    expect(within(fields).getByText('+')).toBeInTheDocument()
    expect(within(fields).getByText('The order of the payment')).toBeInTheDocument()
    expect(within(fields).getByText('Аванс')).toBeInTheDocument()
  })

  it('draws the consent of a weekend work that was NOT obtained: the row is there', async () => {
    fakeServer(undefined, undefined, {
      kind: 'weekend_work',
      employees: 'Aidar B.',
      lines: [],
      dates: [],
      // the server sends the empty string when the consent was not obtained
      consent: '',
      pay_note: '',
    })
    renderAt('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    const fields = await screen.findByTestId('hr-sign-order-fields')
    // the row of the consent is drawn even though the value is empty: the director reads "no
    // consent" and not "no data"
    expect(within(fields).getByText('The consent of the employee is obtained')).toBeInTheDocument()
    expect(within(fields).getByTestId('hr-sign-order-field-consent')).toHaveTextContent('—')
    // the same holds for a text field of the kind whose value is empty
    expect(within(fields).getByText('The order of the payment')).toBeInTheDocument()
    expect(within(fields).getByTestId('hr-sign-order-field-pay_note')).toHaveTextContent('—')
    // a field of another kind is not in the answer and is not drawn
    expect(within(fields).queryByTestId('hr-sign-order-field-new_unit')).not.toBeInTheDocument()
  })

  it('draws the fields of the kind of an overtime order', async () => {
    fakeServer(undefined, undefined, {
      kind: 'overtime',
      employees: 'Aidar B.',
      lines: [],
      work_date: '05.01.2026',
      work_hours: '4',
      pay_multiplier: '1.5',
    })
    renderAt('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    const fields = await screen.findByTestId('hr-sign-order-fields')
    // a kind without lines still shows the names of its employees (criterion 1: every kind)
    expect(screen.getByTestId('hr-sign-order-employees')).toHaveTextContent('Aidar B.')
    expect(within(fields).getByText('Date of the work')).toBeInTheDocument()
    expect(within(fields).getByText('2026-01-05')).toBeInTheDocument()
    expect(within(fields).getByText('Hours')).toBeInTheDocument()
    expect(within(fields).getByText('4')).toBeInTheDocument()
    expect(within(fields).getByText('The coefficient of the payment')).toBeInTheDocument()
    expect(within(fields).getByText('1.5')).toBeInTheDocument()
  })

  it('draws the fields of the kind of a business trip', async () => {
    fakeServer(undefined, undefined, {
      kind: 'business_trip',
      employees: 'Aidar B.',
      lines: [],
      destination: 'Астана',
      purpose: 'Совещание',
      trip_from: '12.01.2026',
      trip_to: '14.01.2026',
      trip_days: '3',
      daily_rate: '9000.00',
      expense_lines: 'Проезд и проживание',
    })
    renderAt('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    const fields = await screen.findByTestId('hr-sign-order-fields')
    expect(within(fields).getByText('Destination')).toBeInTheDocument()
    expect(within(fields).getByText('Астана')).toBeInTheDocument()
    expect(within(fields).getByText('Purpose')).toBeInTheDocument()
    expect(within(fields).getByText('Совещание')).toBeInTheDocument()
    expect(within(fields).getByText('Start date')).toBeInTheDocument()
    expect(within(fields).getByText('2026-01-12')).toBeInTheDocument()
    expect(within(fields).getByText('End date')).toBeInTheDocument()
    expect(within(fields).getByText('2026-01-14')).toBeInTheDocument()
    expect(within(fields).getByText('Days of the trip')).toBeInTheDocument()
    expect(within(fields).getByText('3')).toBeInTheDocument()
    expect(within(fields).getByText('The daily rate')).toBeInTheDocument()
    expect(within(fields).getByText('9000.00')).toBeInTheDocument()
    expect(within(fields).getByText('The expense lines')).toBeInTheDocument()
    expect(within(fields).getByText('Проезд и проживание')).toBeInTheDocument()
  })

  it('draws the fields of the kind of a dismissal order', async () => {
    fakeServer(undefined, undefined, {
      kind: 'dismissal',
      employees: 'Aidar B.',
      lines: [],
      contract_number: 'Д-2026-14',
      contract_date: '12.01.2026',
      compensation_days: '10',
      compensation_days_words: 'десять дней',
      compensation_amount: '120000.00',
      compensation_amount_words: 'сто двадцать тысяч тенге 00 тиын',
      basis_date: '13.01.2026',
      basis_number: '№ 02-П',
    })
    renderAt('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    const fields = await screen.findByTestId('hr-sign-order-fields')
    expect(within(fields).getByText('Contract number')).toBeInTheDocument()
    expect(within(fields).getByText('Д-2026-14')).toBeInTheDocument()
    expect(within(fields).getByText('Contract date')).toBeInTheDocument()
    expect(within(fields).getByText('2026-01-12')).toBeInTheDocument()
    expect(within(fields).getByText('Compensation days')).toBeInTheDocument()
    expect(within(fields).getByText('10')).toBeInTheDocument()
    expect(within(fields).getByText('Compensation days in words')).toBeInTheDocument()
    expect(within(fields).getByText('десять дней')).toBeInTheDocument()
    expect(within(fields).getByText('Compensation amount')).toBeInTheDocument()
    expect(within(fields).getByText('120000.00')).toBeInTheDocument()
    expect(within(fields).getByText('Compensation amount in words')).toBeInTheDocument()
    expect(within(fields).getByText('сто двадцать тысяч тенге 00 тиын')).toBeInTheDocument()
    expect(within(fields).getByText('Date of the basis document')).toBeInTheDocument()
    expect(within(fields).getByText('2026-01-13')).toBeInTheDocument()
    expect(within(fields).getByText('Number of the basis document')).toBeInTheDocument()
    expect(within(fields).getByText('№ 02-П')).toBeInTheDocument()
  })

  it('draws the salary in words and the acquaintance word of a hiring order', async () => {
    fakeServer(undefined, undefined, {
      kind: 'hiring',
      employees: 'Aidar B.',
      lines: [],
      salary_words: 'один миллион пятьсот тысяч тенге 00 тиын',
      acquaintance: 'Ознакомлен',
    })
    renderAt('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    const fields = await screen.findByTestId('hr-sign-order-fields')
    expect(within(fields).getByText('Salary in words')).toBeInTheDocument()
    expect(within(fields).getByText('один миллион пятьсот тысяч тенге 00 тиын')).toBeInTheDocument()
    expect(within(fields).getByText('Acquaintance')).toBeInTheDocument()
    expect(within(fields).getByText('Ознакомлен')).toBeInTheDocument()
  })
})

describe('the other readers of the register', () => {
  it('keeps the full register for the Chief HR Officer, with one more filter', async () => {
    fakeServer()
    renderAt('/admin/hr/orders', ['HrAccess', 'HrOrdersSignRead'])
    expect(await screen.findByTestId('hr-orders-new')).toBeInTheDocument()
    expect(screen.getByLabelText('State')).toHaveValue('')
    expect(screen.getByRole('option', { name: 'Waiting for signature' })).toBeInTheDocument()
    expect(clientMock.get.mock.calls.map((c) => c[0])).not.toContain(`${BASE}/orders-for-signature`)
  })

  it('refuses a user with neither permission', async () => {
    fakeServer()
    renderAt('/admin/hr/orders', ['TasksRead'])
    await waitFor(() => expect(screen.queryByTestId('hr-orders-new')).not.toBeInTheDocument())
    expect(screen.queryByText('Orders waiting for signature')).not.toBeInTheDocument()
    expect(clientMock.get).not.toHaveBeenCalled()
  })
})
