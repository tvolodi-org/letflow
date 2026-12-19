// @vitest-environment jsdom
/** HR slice H6, row H6-6 (BP-PLATFORM-61, BP-PLATFORM-62 and BP-PLATFORM-63): the three order forms of
 *  the working time on the order screen of the register.
 *
 *  Every test drives the screen the way the officer does (open the menu "New order", write the form of the
 *  kind, save the draft) and reads what the server was asked for. The employees and the orders of the
 *  fixtures are invented (D-261). */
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
const clientMock = vi.hoisted(() => ({
  get: vi.fn(),
  put: vi.fn(),
  post: vi.fn(),
  patch: vi.fn(),
  delete: vi.fn(),
  postFile: vi.fn(),
  getBlob: vi.fn(),
}))
vi.mock('@/lib/saveBlob', () => ({ saveBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const LIST = '/api/v1/modules/hr/orders'
const SETTINGS = '/api/v1/tenant/settings'
const KINDS = '/api/v1/modules/hr/order-kinds'

/** The writes of orders: the org lookups of the picker also use `post`, so the order calls are filtered. */
const orderPosts = () => clientMock.post.mock.calls.filter((c) => String(c[0]).startsWith('/api/v1/modules/hr/orders'))
const EMPLOYEES = '/api/v1/modules/hr/employees'
const CARD_C1 = { record_id: 'c-1', surname: 'Invented', name: 'Employee', personnel_number: '000001', iin: '900101300123' }

/** The kinds of the register the caller may create, with the start of each one (T-4750): the "New
 *  order" menu of the register is built from this list of the server, so the fake server answers
 *  it. The officer here holds the HR permission, so every kind is offered. */
const REGISTRY = [
  { kind: 'bonus', available: true, start: 'draft', permission: 'HrAccess' },
  { kind: 'cancellation', available: true, start: 'cancel_order', permission: 'HrAccess' },
  {
    kind: 'dismissal',
    available: true,
    start: 'employee_tab',
    tab: 'dismissal',
    types: ['agreement', 'probation_failed'],
    permission: 'HrAccess',
  },
  { kind: 'hiring', available: true, start: 'hiring', permission: 'HrAccess' },
  { kind: 'leave', available: true, start: 'employee_tab', tab: 'leave', permission: 'HrAccess' },
  { kind: 'business_trip', available: true, start: 'draft', permission: 'HrAccess' },
  { kind: 'overtime', available: true, start: 'draft', permission: 'HrAccess' },
  { kind: 'weekend_work', available: true, start: 'draft', permission: 'HrAccess' },
]

/** The officer searches the employee of line `index` by personnel number and picks the match. */
async function pickEmployee(index = 0, text = '000001'): Promise<void> {
  fireEvent.change(document.querySelector(`[name="hr-order-employee-${index}"]`) as HTMLInputElement, {
    target: { value: text },
  })
  fireEvent.click(screen.getByTestId(`hr-order-employee-${index}-search`))
  fireEvent.click(await screen.findByTestId(`hr-order-employee-${index}-opt-0`))
}

process.env.TZ = 'UTC'

/** The fake server of the screens: the register, one order and the settings of the tenant. */
function fakeServer(items: unknown[] = [], one: unknown = {}) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === LIST) return { items, truncated: false }
    if (path === KINDS) return { items: REGISTRY }
    if (path === EMPLOYEES) return { items: [CARD_C1], next_cursor: null }
    if (path === SETTINGS) return { tenant_id: 'tid-hr', app_name: 'Steppe Supply LLP', timezone: 'Asia/Almaty' }
    if (path.startsWith(`${LIST}/`)) return one
    return {}
  })
  clientMock.post.mockResolvedValue({ record_id: 'o-9', kind: 'overtime', state: 'draft' })
  clientMock.patch.mockResolvedValue({ record_id: 'o-9', kind: 'overtime', state: 'draft' })
  clientMock.delete.mockResolvedValue(undefined)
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

/** The officer opens the menu "New order" of the register and chooses the kind of the draft. */
async function startDraft(kind: string): Promise<void> {
  fireEvent.click(screen.getByTestId('hr-orders-new'))
  fireEvent.click(await screen.findByTestId(`hr-orders-new-${kind}`))
}

beforeEach(() => {
  clientMock.get.mockReset()
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  clientMock.delete.mockReset()
  clientMock.postFile.mockReset()
  clientMock.getBlob.mockReset()
})
afterEach(() => cleanup())

describe('H6-6 the three order forms of the working time', () => {
  it('opens the draft of the kind the officer chose in the menu of the register', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await startDraft('overtime')
    // the form of the overtime: the date and the hours of the work, and the consent as the basis
    expect(await screen.findByLabelText('Date of the work')).toBeInTheDocument()
    expect(screen.getByLabelText('Hours')).toBeInTheDocument()
    expect(screen.getByLabelText('The consent of the employee (the basis of the order)')).toBeInTheDocument()
    // the reason belongs to the bonus order, not to this one
    expect(screen.queryByLabelText('Reason')).not.toBeInTheDocument()
  })

  it('writes a work on a day off order with its dates, its hours and its consent', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await startDraft('weekend_work')
    expect(await screen.findByLabelText('Date of the work')).toBeInTheDocument()
    fireEvent.change(screen.getByLabelText('Date of the work'), { target: { value: '2026-12-05' } })
    fireEvent.change(screen.getByLabelText('Hours'), { target: { value: '8' } })
    fireEvent.click(screen.getByTestId('hr-order-add-date'))
    fireEvent.change(screen.getByLabelText('Next date of the work'), { target: { value: '2026-12-06' } })
    fireEvent.change(screen.getByLabelText('Hours of the next date'), { target: { value: '4' } })
    fireEvent.click(screen.getByLabelText('The consent of the employee is obtained'))
    fireEvent.change(screen.getByLabelText('Basis'), { target: { value: 'UAT: the order of the head' } })
    await pickEmployee()

    fireEvent.click(screen.getByTestId('hr-order-save'))
    await waitFor(() => expect(orderPosts()).toHaveLength(1))
    const [path, body] = orderPosts()[0]
    expect(path).toBe(LIST)
    expect(body).toMatchObject({
      kind: 'weekend_work',
      basis: 'UAT: the order of the head',
      employees: ['c-1'],
      body: {
        dates: [{ date: '2026-12-05', hours: '8' }, { date: '2026-12-06', hours: '4' }],
        consent: true,
        pay_note: '',
      },
    })
  })

  it('drops the typed text of a removed date row: the row that moves up does not inherit it', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await startDraft('weekend_work')
    const first = await screen.findByLabelText('Date of the work')
    fireEvent.click(screen.getByTestId('hr-order-add-date'))
    // a partial date is kept as text by the field while the value of the row stays empty
    fireEvent.change(first, { target: { value: '2026-1' } })
    expect(first).toHaveValue('2026-1')
    fireEvent.click(screen.getByTestId('hr-order-remove-date-0'))
    expect(screen.queryByLabelText('Next date of the work')).not.toBeInTheDocument()
    expect(screen.getByLabelText('Date of the work')).toHaveValue('')
  })

  it('writes an overtime order with its date and its hours', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await startDraft('overtime')
    fireEvent.change(await screen.findByLabelText('Date of the work'), { target: { value: '2026-12-05' } })
    fireEvent.change(screen.getByLabelText('Hours'), { target: { value: '2.50' } })
    fireEvent.change(screen.getByLabelText('The consent of the employee (the basis of the order)'), {
      target: { value: 'UAT: consent of the employee' },
    })
    await pickEmployee()

    fireEvent.click(screen.getByTestId('hr-order-save'))
    await waitFor(() => expect(orderPosts()).toHaveLength(1))
    const [, body] = orderPosts()[0]
    expect(body).toMatchObject({
      kind: 'overtime',
      employees: ['c-1'],
      body: { date: '2026-12-05', hours: '2.50', pay_multiplier: '' },
    })
  })

  it('warns over 2 hours of overtime on one day, and not at 2 hours', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await startDraft('overtime')
    const hours = await screen.findByLabelText('Hours')
    fireEvent.change(hours, { target: { value: '2' } })
    expect(screen.queryByTestId('hr-order-overtime-warning')).not.toBeInTheDocument()
    fireEvent.change(hours, { target: { value: '2.5' } })
    expect(screen.getByTestId('hr-order-overtime-warning')).toHaveTextContent('More than 2 hours of overtime on one day')
  })

  it('refuses an overtime order without the consent of the employee, without a request', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await startDraft('overtime')
    fireEvent.change(await screen.findByLabelText('Date of the work'), { target: { value: '2026-12-05' } })
    fireEvent.click(screen.getByTestId('hr-order-save'))
    expect(await screen.findByText('Write the consent of the employee: it is the basis of the order.')).toBeInTheDocument()
    expect(orderPosts()).toHaveLength(0)
  })

  it('names the empty date of an overtime order under its field, without a request', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await startDraft('overtime')
    fireEvent.change(await screen.findByLabelText('The consent of the employee (the basis of the order)'), {
      target: { value: 'UAT: consent of the employee' },
    })
    fireEvent.click(screen.getByTestId('hr-order-save'))
    expect(await screen.findAllByText('Write the date.')).toHaveLength(1)
    expect(orderPosts()).toHaveLength(0)
  })

  it('names the empty start and end of a trip under their fields, without a request', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await startDraft('business_trip')
    fireEvent.change(await screen.findByLabelText('Basis'), { target: { value: 'UAT: the order of the head' } })
    fireEvent.click(screen.getByTestId('hr-order-save'))
    expect(await screen.findAllByText('Write the date.')).toHaveLength(2)
    fireEvent.change(screen.getByLabelText('Start date'), { target: { value: '2026-12-07' } })
    expect(screen.getAllByText('Write the date.')).toHaveLength(1)
    expect(orderPosts()).toHaveLength(0)
  })

  it('says one calendar day for a trip of one day', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await startDraft('business_trip')
    fireEvent.change(await screen.findByLabelText('Start date'), { target: { value: '2026-12-07' } })
    fireEvent.change(screen.getByLabelText('End date'), { target: { value: '2026-12-07' } })
    expect(await screen.findByText('The trip lasts 1 calendar day.')).toBeInTheDocument()
  })

  it('shows the count of the calendar days of a trip and writes the trip', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await startDraft('business_trip')
    fireEvent.change(await screen.findByLabelText('Destination'), { target: { value: 'Astana' } })
    fireEvent.change(screen.getByLabelText('Start date'), { target: { value: '2026-12-07' } })
    fireEvent.change(screen.getByLabelText('End date'), { target: { value: '2026-12-10' } })
    // both ends are counted: the trip of four days
    expect(await screen.findByText('The trip lasts 4 calendar days.')).toBeInTheDocument()
    fireEvent.change(screen.getByLabelText('Basis'), { target: { value: 'UAT: the order of the head' } })
    await pickEmployee()

    fireEvent.click(screen.getByTestId('hr-order-save'))
    await waitFor(() => expect(orderPosts()).toHaveLength(1))
    const [, body] = orderPosts()[0]
    expect(body).toMatchObject({
      kind: 'business_trip',
      employees: ['c-1'],
      body: { destination: 'Astana', from: '2026-12-07', to: '2026-12-10' },
    })
  })

  it('starts another kind empty: the basis and the employees of the last draft are not carried over', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await startDraft('weekend_work')
    fireEvent.change(await screen.findByLabelText('Basis'), { target: { value: 'UAT: the order of the head' } })
    await pickEmployee()
    fireEvent.click(screen.getByTestId('hr-order-add-line'))
    await startDraft('overtime')
    expect(
      await screen.findByLabelText('The consent of the employee (the basis of the order)'),
    ).toHaveValue('')
    expect(document.querySelectorAll('[name^="hr-order-employee-"]')).toHaveLength(1)
    expect(document.querySelector('[name="hr-order-employee-0"]')).toHaveValue('')
  })

  it('starts the same kind again empty: the destination of the last draft is not carried over', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await startDraft('business_trip')
    fireEvent.change(await screen.findByLabelText('Destination'), { target: { value: 'Astana' } })
    await startDraft('business_trip')
    await waitFor(() => expect(screen.getByLabelText('Destination')).toHaveValue(''))
  })

  it('starts a new draft empty while a saved order is open', async () => {
    const saved = {
      record_id: 'o-7',
      kind: 'overtime',
      series: 'k',
      state: 'draft',
      order_date: '2026-12-05',
      basis: 'UAT: the consent of the employee',
      body: { date: '2026-12-05', hours: '2.50' },
      employees: ['c-1'],
    }
    fakeServer([saved], saved)
    renderPage('/admin/hr/orders/o-7')
    await waitFor(() =>
      expect(screen.getByLabelText('The consent of the employee (the basis of the order)')).toHaveValue(saved.basis),
    )
    await startDraft('overtime')
    await waitFor(() =>
      expect(screen.getByLabelText('The consent of the employee (the basis of the order)')).toHaveValue(''),
    )
    expect(document.querySelector('[name="hr-order-employee-0"]')).toHaveValue('')
    expect(screen.getByLabelText('Hours')).toHaveValue('')
  })

  it('edits a saved time draft and sends the whole body of its kind back', async () => {
    const saved = {
      record_id: 'o-7',
      kind: 'business_trip',
      series: 'p',
      state: 'draft',
      order_date: '2026-12-05',
      basis: 'UAT: the order of the head',
      body: {
        destination: 'Astana',
        purpose: 'Talks',
        from: '2026-12-07',
        to: '2026-12-10',
        daily_rate: '12000',
        expense_lines: 'Train',
      },
      employees: ['c-1'],
    }
    fakeServer([saved], saved)
    renderPage('/admin/hr/orders/o-7')
    await waitFor(() => expect(screen.getByLabelText('Destination')).toHaveValue('Astana'))
    fireEvent.change(screen.getByLabelText('Purpose'), { target: { value: 'Audit' } })
    fireEvent.click(screen.getByTestId('hr-order-save'))
    await waitFor(() => expect(clientMock.patch).toHaveBeenCalledTimes(1))
    const [path, body] = clientMock.patch.mock.calls[0]
    expect(path).toBe(`${LIST}/o-7`)
    expect(body.employees).toEqual(['c-1'])
    expect(body.body).toEqual({ ...saved.body, purpose: 'Audit' })
  })

  it.each(['weekend_work', 'overtime', 'business_trip'])(
    'enables the print of an approved %s order and offers its cancelling order',
    async (kind) => {
      const approved = {
        record_id: 'o-8',
        kind,
        series: kind === 'business_trip' ? 'p' : 'k',
        state: 'approved',
        order_date: '2026-12-05',
        basis: 'UAT: the order of the head',
        body: {},
        employees: ['c-1'],
      }
      fakeServer([approved], approved)
      renderPage('/admin/hr/orders/o-8')
      expect(await screen.findByTestId('hr-order-print')).toBeEnabled()
      fireEvent.click(screen.getByTestId('hr-order-cancel'))
      fireEvent.click(await screen.findByTestId('hr-order-cancel-save'))
      await waitFor(() =>
        expect(clientMock.post).toHaveBeenCalledWith(`${LIST}/o-8/cancel`, { reason: '', basis: '' }),
      )
    },
  )

  it('deletes the draft of a kind of the working time', async () => {
    const draft = {
      record_id: 'o-7',
      kind: 'overtime',
      series: 'k',
      state: 'draft',
      order_date: '2026-12-05',
      basis: 'UAT: the consent of the employee',
      body: { date: '2026-12-05', hours: '2.50' },
      employees: ['c-1'],
    }
    fakeServer([draft], draft)
    renderPage('/admin/hr/orders/o-7')
    await screen.findByTestId('hr-order-kind')
    fireEvent.click(screen.getByTestId('hr-order-delete'))
    await waitFor(() => expect(clientMock.delete).toHaveBeenCalledWith(`${LIST}/o-7`))
  })

  it('shows the refusal of the server with its own words', async () => {
    const refusals: [string, string][] = [
      ['dates_required', 'Name at least one day of the work.'],
      ['date_is_working_day', 'That day is a working day: this order is for a day off or a holiday.'],
      ['hours_invalid', 'The hours must be more than zero and at most 24, with a dot and at most two decimals.'],
      ['consent_required', 'Write the consent of the employee: it is the basis of the order.'],
      ['period_invalid', 'The end of the trip must not be before its start, and a trip lasts at most 366 days.'],
      ['destination_required', 'Write the destination of the trip.'],
    ]
    for (const [detail, text] of refusals) {
      fakeServer()
      clientMock.post.mockRejectedValue({
        status: 422,
        message: 'x',
        code: '422',
        details: { type: 'about:blank', title: 'x', status: 422, detail },
      })
      const view = renderPage('/admin/hr/orders')
      await startDraft('overtime')
      fireEvent.change(await screen.findByLabelText('Date of the work'), { target: { value: '2026-12-05' } })
      fireEvent.change(screen.getByLabelText('The consent of the employee (the basis of the order)'), {
        target: { value: 'UAT: consent of the employee' },
      })
      fireEvent.click(screen.getByTestId('hr-order-save'))
      expect(await screen.findByText(text)).toBeInTheDocument()
      view.unmount()
    }
  })
})
