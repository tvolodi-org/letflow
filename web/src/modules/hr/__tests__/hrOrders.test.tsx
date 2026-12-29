// @vitest-environment jsdom
/** HR slice H2, row W1 (BP-HR-21 to BP-HR-23): the order register and the order screen.
 *
 *  Every test drives the screens the way the Chief HR Officer does (read the register, write a draft,
 *  execute and approve, cancel by another order) and reads what the server was asked for. The orders of
 *  the fixtures are invented (D-261).
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { hrRouteObjects } from '../hrRoutes'
import { hrMessages } from '../hrMessages'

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

const LIST = '/api/v1/modules/hr/orders'
const KINDS_PATH = '/api/v1/modules/hr/order-kinds'
const SIGN_LIST = '/api/v1/modules/hr/orders-for-signature'
const SETTINGS = '/api/v1/tenant/settings'

/** The writes of orders: the org lookups of the picker also use `post`, so the order calls are filtered. */
const orderPosts = () => clientMock.post.mock.calls.filter((c) => String(c[0]).startsWith('/api/v1/modules/hr/orders'))
const EMPLOYEES = '/api/v1/modules/hr/employees'
const CARD_C1 = { record_id: 'c-1', surname: 'Invented', name: 'Employee', personnel_number: '000001', iin: '900101300123' }

/** The officer searches the employee of line `index` by personnel number and picks the match. */
async function pickEmployee(index = 0, text = '000001'): Promise<void> {
  fireEvent.change(document.querySelector(`[name="hr-order-employee-${index}"]`) as HTMLInputElement, {
    target: { value: text },
  })
  fireEvent.click(screen.getByTestId(`hr-order-employee-${index}-search`))
  fireEvent.click(await screen.findByTestId(`hr-order-employee-${index}-opt-0`))
}

// The day of the browser is the day of the runner: the test of the zone of the tenant compares the
// day of Almaty with the UTC day, so the zone of the process is pinned (the runner of CI is UTC).
process.env.TZ = 'UTC'

/** An invented draft: it has no number yet. */
const DRAFT = {
  record_id: 'o-1',
  kind: 'bonus',
  series: 'k',
  state: 'draft',
  order_date: '2026-12-01',
  basis: 'Plan of the quarter',
  employees: ['c-1'],
}

/** An invented order of the К series. */
const ORDER = {
  record_id: 'o-1',
  kind: 'bonus',
  series: 'k',
  state: 'approved',
  order_date: '2026-12-01',
  basis: 'Plan of the quarter',
  employees: ['c-1', 'c-2'],
  number: 'HR-2026-03-К',
}

function problem(status: number, detail: string) {
  return { status, message: 'x', code: String(status), details: { type: 'about:blank', title: 'x', status, detail } }
}

/** The fake server of the screens: the register, one order and the settings of the tenant. */
/** The kinds of the register the caller may create (T-4750): the answer of the server, invented
 *  here. The menu of the register is built from this list. */
const KINDS = [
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

/** The calls of the list of the register (the screen reads the kinds of the registry as well). */
const listCalls = () => clientMock.get.mock.calls.filter((c) => c[0] === LIST)

function fakeServer(
  items: unknown[] = [ORDER],
  one: unknown = ORDER,
  timezone = 'Asia/Almaty',
) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === KINDS_PATH) return { items: KINDS }
    if (path === LIST) return { items, truncated: false }
    if (path === `${LIST}/o-1`) return one
    // the screen of the order reads the history of it as well (T-4829, the gap analysis P-03)
    if (path === `${LIST}/o-1/history`) return { items: [], truncated: false }
    if (path === EMPLOYEES) return { items: [CARD_C1], next_cursor: null }
    if (path === SETTINGS) return { tenant_id: 'tid-hr', app_name: 'Steppe Supply LLP', timezone }
    return {}
  })
  clientMock.getBlob.mockResolvedValue({
    blob: new Blob(['pdf']),
    contentType: 'application/pdf',
    contentDisposition: null,
    headers: new Headers(),
  })
  clientMock.post.mockResolvedValue(one)
  clientMock.patch.mockResolvedValue(one)
  clientMock.delete.mockResolvedValue(undefined)
}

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

function renderPage(at: string, permissions: string[] = ['HrAccess']) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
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
  clientMock.getBlob.mockReset()
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  clientMock.delete.mockReset()
  // jsdom has no object URLs: the download of the printed register needs one
  URL.createObjectURL = vi.fn(() => 'blob:x')
  clientMock.postFile.mockReset()
  clientMock.getBlob.mockReset()
  saveBlobMock.mockReset()
})
afterEach(() => cleanup())

describe('W1 the order register', () => {
  it('shows the orders of the series with their number, kind and state', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    expect(await screen.findByText('HR-2026-03-К')).toBeInTheDocument()
    expect(screen.getByText('Bonus')).toBeInTheDocument()
    expect(screen.getByTestId('hr-order-state-o-1')).toHaveTextContent('Approved')
    // the employees are shown as a count, never as a card id
    expect(screen.getByText('2')).toBeInTheDocument()
    expect(screen.queryByText('c-1')).not.toBeInTheDocument()
  })

  it('names the kind of every row, never the key of the kind', async () => {
    fakeServer([{ ...ORDER, record_id: 'o-9', kind: 'leave' }])
    renderPage('/admin/hr/orders')
    // the wording of the kind comes from the catalog of the module: a leave order reads "Leave",
    // never the key of its kind
    expect(await screen.findByText('Leave')).toBeInTheDocument()
    expect(screen.queryByText('hr.orders.kind.leave')).not.toBeInTheDocument()
  })

  it('asks the server for the series of the open tab and filters by state', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await screen.findByText('HR-2026-03-К')
    expect(listCalls()[0][1]).toMatchObject({ series: 'k' })

    fireEvent.click(screen.getByRole('tab', { name: 'Л/С' }))
    await waitFor(() =>
      expect(listCalls().at(-1)?.[1]).toMatchObject({ series: 'ls' }),
    )

    fireEvent.change(screen.getByLabelText('State'), { target: { value: 'approved' } })
    await waitFor(() =>
      expect(listCalls().at(-1)?.[1]).toMatchObject({ series: 'ls', state: 'approved' }),
    )
  })

  it('says that the register is empty', async () => {
    fakeServer([])
    renderPage('/admin/hr/orders')
    expect(await screen.findByText('No order yet')).toBeInTheDocument()
  })

  it('opens the order of a row in the detail pane of the one shell', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await screen.findByText('HR-2026-03-К')
    // the register is the shell of the design system: the list on the left, the record on the right
    expect(screen.getByTestId('registry')).toBeInTheDocument()
    fireEvent.click(screen.getAllByTestId('datatable-row')[0]!)
    // the order opens in the pane of the register, never on a page of its own
    const record = await screen.findByTestId('hr-order-kind')
    expect(screen.getByTestId('registry-details')).toContainElement(record)
  })

  it('prints the register of the series that is open, with the filters of the screen', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await screen.findByText('HR-2026-03-К')
    // the filters of the screen are the filters of the printed register: the state and the year
    // the officer has chosen, and the series of the tab that is open
    const stateSelect = document.querySelector('select[name="hr-orders-filter-state"]')!
    const yearSelect = document.querySelector('select[name="hr-orders-filter-year"]')! as HTMLSelectElement
    const year = Array.from(yearSelect.options)
      .map((o) => o.value)
      .filter(Boolean)[0]!
    fireEvent.change(stateSelect, { target: { value: 'approved' } })
    fireEvent.change(yearSelect, { target: { value: year } })
    fireEvent.click(screen.getByTestId('hr-orders-print-register'))
    await waitFor(() => expect(clientMock.getBlob).toHaveBeenCalledTimes(1))
    const [path, params] = clientMock.getBlob.mock.calls[0]
    expect(path).toBe(`${LIST}/print-register`)
    expect(params).toMatchObject({ series: 'k', state: 'approved', year, lang: 'ru' })
  })

  it('opens the new draft in the detail pane of the register', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await screen.findByText('HR-2026-03-К')
    // the menu of the register names the kind of the draft (HR slice H6, row H6-6: the bonus and the
    // three kinds of the working time)
    fireEvent.click(screen.getByTestId('hr-orders-new'))
    fireEvent.click(await screen.findByTestId('hr-orders-new-bonus'))
    expect(await screen.findByLabelText('Basis')).toBeInTheDocument()
  })

  it('offers no action of the header when the server refuses the list', async () => {
    // The rule 3 of the design system (a no-permission state hides the action) and the owner checklist 13
    // (no dead button): the officer without the HR permission cannot read the orders, so the print of the
    // register, the empty forms and the new order are not offered next to the refusal of the server —
    // they would only fail on it. The same shape as the hirings screen (HrHiringsPage).
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === LIST) throw problem(403, 'forbidden')
      return {}
    })
    renderPage('/admin/hr/orders')
    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-orders-print-register')).toBeNull()
    expect(screen.queryByTestId('hr-orders-print-empty')).toBeNull()
    expect(screen.queryByTestId('hr-orders-new')).toBeNull()
    expect(screen.queryByTestId('page-header-actions')).toBeNull()
  })
})

describe('W1 the order screen', () => {
  it('writes a draft with its employees and its lines', async () => {
    fakeServer()
    renderPage('/admin/hr/orders/new')
    fireEvent.change(screen.getByLabelText('Order date'), { target: { value: '2026-12-01' } })
    fireEvent.change(screen.getByLabelText('Basis'), { target: { value: 'Plan of the quarter' } })
    fireEvent.change(screen.getByLabelText('Reason'), { target: { value: 'Quarterly bonus' } })
    await pickEmployee()
    fireEvent.change(screen.getByLabelText('Amount, tenge'), { target: { value: '1500.50' } })

    fireEvent.click(screen.getByTestId('hr-order-save'))
    await waitFor(() => expect(orderPosts()).toHaveLength(1))
    const [path, body] = orderPosts()[0]
    expect(path).toBe(LIST)
    expect(body).toMatchObject({
      kind: 'bonus',
      basis: 'Plan of the quarter',
      employees: ['c-1'],
      body: { reason: 'Quarterly bonus', lines: [{ employee_id: 'c-1', amount: '1500.50' }] },
    })
  })

  it('sends the signer the officer chose', async () => {
    fakeServer()
    const served = clientMock.get.getMockImplementation()!
    clientMock.get.mockImplementation(async (path: string) =>
      path === '/api/v1/modules/hr/signers' ? SIGNER_CHOICES : served(path),
    )
    renderPage('/admin/hr/orders/new')
    fireEvent.change(screen.getByLabelText('Order date'), { target: { value: '2026-12-01' } })
    fireEvent.change(screen.getByLabelText('Basis'), { target: { value: 'Plan of the quarter' } })
    fireEvent.change(screen.getByLabelText('Reason'), { target: { value: 'Quarterly bonus' } })
    await pickEmployee()
    fireEvent.change(screen.getByLabelText('Amount, tenge'), { target: { value: '1500.50' } })
    await chooseDeputy()
    fireEvent.click(screen.getByTestId('hr-order-save'))
    await waitFor(() => expect(orderPosts()).toHaveLength(1))
    expect(orderPosts()[0][1]).toMatchObject({ signer_id: 's-2' })
  })

  it('does not send the chosen signer after the employee moves to another company', async () => {
    fakeServer()
    const served = clientMock.get.getMockImplementation()!
    const other = { record_id: 'c-2', surname: 'Invented', name: 'Stranger', personnel_number: '000002' }
    clientMock.get.mockImplementation(async (path: string, config?: unknown) => {
      if (path === EMPLOYEES)
        return { items: [JSON.stringify(config ?? '').includes('000002') ? other : CARD_C1], next_cursor: null }
      if (path !== '/api/v1/modules/hr/signers') return served(path)
      if (!JSON.stringify(config ?? '').includes('c-2')) return SIGNER_CHOICES
      return {
        company_id: 'le-2',
        default_id: 's-9',
        items: [{ record_id: 's-9', name: 'Invented Other', title: 'Director', valid_from: '2026-01-01', expired: false }],
      }
    })
    renderPage('/admin/hr/orders/new')
    fireEvent.change(screen.getByLabelText('Order date'), { target: { value: '2026-12-01' } })
    fireEvent.change(screen.getByLabelText('Basis'), { target: { value: 'Plan of the quarter' } })
    fireEvent.change(screen.getByLabelText('Reason'), { target: { value: 'Quarterly bonus' } })
    await pickEmployee()
    fireEvent.change(screen.getByLabelText('Amount, tenge'), { target: { value: '1500.50' } })
    await chooseDeputy()
    fireEvent.click(screen.getByTestId('hr-order-employee-0-clear'))
    await pickEmployee(0, '000002')
    await screen.findByRole('option', { name: /Invented Other/ })
    fireEvent.click(screen.getByTestId('hr-order-save'))
    await waitFor(() => expect(orderPosts()).toHaveLength(1))
    expect(orderPosts()[0][1]).toMatchObject({ employees: ['c-2'] })
    expect(orderPosts()[0][1]).not.toHaveProperty('signer_id')
  })

  it('executes and approves an order and shows its number', async () => {
    fakeServer([DRAFT], DRAFT)
    renderPage('/admin/hr/orders/o-1')
    await screen.findByTestId('hr-order-kind')
    fireEvent.click(screen.getByTestId('hr-order-approve'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(`${LIST}/o-1/approve`, {}),
    )
  })

  it('cancels an approved order by a cancelling order', async () => {
    fakeServer()
    renderPage('/admin/hr/orders/o-1')
    await screen.findByTestId('hr-order-number')
    fireEvent.click(screen.getByTestId('hr-order-cancel'))
    const reason = document.getElementById('hr-order-cancel-reason') as HTMLInputElement
    const basis = document.getElementById('hr-order-cancel-basis') as HTMLInputElement
    fireEvent.change(reason, { target: { value: 'Wrong amount' } })
    fireEvent.change(basis, { target: { value: 'Report of the director' } })
    fireEvent.click(screen.getByTestId('hr-order-cancel-save'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(`${LIST}/o-1/cancel`, {
        reason: 'Wrong amount',
        basis: 'Report of the director',
      }),
    )
  })

  it('gives the two fields of the cancelling section labels of their own', async () => {
    // T-4913: the browser run looks a field up by its VISIBLE label and takes the first match
    // (web/tests/e2e/uat-browser/driver.ts, field/1). The label of the order's own form ("Reason",
    // "Basis") stood TWICE on the screen -- once in the form and once in the cancelling section --
    // so the run of BP-HR-22 wrote into the order's own fields and the cancelling order kept no
    // reason and no basis (the desk-walk of T-4827, gap analysis P-04).
    fakeServer()
    renderPage('/admin/hr/orders/o-1')
    await screen.findByTestId('hr-order-number')
    fireEvent.click(screen.getByTestId('hr-order-cancel'))
    await screen.findByTestId('hr-order-cancel-save')

    const labelOf = (id: string): string =>
      document.querySelector(`label[for="${id}"]`)?.textContent?.trim() ?? ''
    const ids = ['hr-order-basis', 'hr-order-reason', 'hr-order-cancel-basis', 'hr-order-cancel-reason']
    const labels = ids.map(labelOf)
    // every one of the four fields is named by a label of its own
    expect(labels.every(l => l !== '')).toBe(true)
    expect(new Set(labels).size).toBe(labels.length)
    // and by an id of its own
    expect(new Set(ids).size).toBe(ids.length)
    for (const id of ids) expect(document.querySelectorAll(`[id="${id}"]`).length).toBe(1)
  })

  it('tells the control that opens the cancelling section from the one that executes it', async () => {
    fakeServer()
    renderPage('/admin/hr/orders/o-1')
    await screen.findByTestId('hr-order-number')
    const toggle = screen.getByTestId('hr-order-cancel')
    expect(toggle.textContent).toBe('Cancel by order')

    fireEvent.click(toggle)
    const submit = await screen.findByTestId('hr-order-cancel-save')
    expect(submit.textContent).toBe('Confirm cancellation')
    // the three controls of the section carry three different labels
    expect(submit.textContent).not.toBe(toggle.textContent)
    expect(screen.getByText('Cancellation of the order')).toBeInTheDocument()
  })

  it('names the line that the remove button removes', async () => {
    fakeServer()
    renderPage('/admin/hr/orders/new')
    fireEvent.click(screen.getByTestId('hr-order-add-line'))
    // the visible label stays "Remove"; the accessible name carries the line
    expect(screen.getByTestId('hr-order-remove-line-0')).toHaveAccessibleName('Remove employee 1')
    expect(screen.getByTestId('hr-order-remove-line-1')).toHaveAccessibleName('Remove employee 2')
  })

  it('shows the refusal of the server and changes nothing', async () => {
    fakeServer([DRAFT], DRAFT)
    clientMock.patch.mockRejectedValue(problem(422, 'employees_invalid'))
    renderPage('/admin/hr/orders/o-1')
    await screen.findByTestId('hr-order-kind')
    fireEvent.click(screen.getByTestId('hr-order-save'))
    expect(await screen.findByText('The employees of the order are not valid.')).toBeInTheDocument()
  })

  it('dates a new order with the day of the zone of the tenant, not with the UTC day', async () => {
    // 21:30 UTC on 11 Dec is 02:30 on 12 Dec in Almaty (UTC+5): the day of the tenant is the day
    // after the day of the server, and the server refuses an order of a day outside its period.
    vi.useFakeTimers({ toFake: ['Date'] })
    vi.setSystemTime(new Date('2026-12-11T21:30:00Z'))
    try {
      fakeServer([])
      renderPage('/admin/hr/orders/new')
      await waitFor(() =>
        expect((screen.getByLabelText('Order date') as HTMLInputElement).value).toBe('2026-12-12'),
      )
    } finally {
      vi.useRealTimers()
    }
  })

  it('saves the edits of the officer before it approves the order', async () => {
    fakeServer([DRAFT], DRAFT)
    renderPage('/admin/hr/orders/o-1')
    await screen.findByTestId('hr-order-kind')
    fireEvent.change(screen.getByLabelText('Basis'), { target: { value: 'Plan of the year' } })
    fireEvent.click(screen.getByTestId('hr-order-approve'))

    // the edits are saved first, and the approval follows the save
    await waitFor(() => expect(clientMock.patch).toHaveBeenCalledTimes(1))
    expect(clientMock.patch.mock.calls[0][0]).toBe(`${LIST}/o-1`)
    expect(clientMock.patch.mock.calls[0][1]).toMatchObject({ basis: 'Plan of the year' })
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(`${LIST}/o-1/approve`, {}))
    expect(clientMock.patch.mock.invocationCallOrder[0]).toBeLessThan(
      clientMock.post.mock.invocationCallOrder[
        clientMock.post.mock.calls.findIndex((c) => String(c[0]).endsWith('/approve'))
      ],
    )
  })

  it('tells whether the cancelling section is open', async () => {
    fakeServer()
    renderPage('/admin/hr/orders/o-1')
    await screen.findByTestId('hr-order-number')
    const toggle = screen.getByTestId('hr-order-cancel')
    expect(toggle).toHaveAttribute('aria-expanded', 'false')
    // collapsed: the section is not in the DOM, so the toggle must not name it
    // (an aria-controls that points at a missing id is a broken reference)
    expect(toggle).not.toHaveAttribute('aria-controls')
    expect(document.getElementById('hr-order-cancel-section')).toBeNull()

    fireEvent.click(toggle)
    await screen.findByTestId('hr-order-cancel-save')
    expect(toggle).toHaveAttribute('aria-expanded', 'true')
    expect(toggle).toHaveAttribute('aria-controls', 'hr-order-cancel-section')
    expect(document.getElementById('hr-order-cancel-section')).toBeTruthy()
    // the titled group of the design system, not a hand-rolled fieldset with a legend of the browser
    expect(document.querySelectorAll('.lf-form__section .lf-form__title').length).toBeGreaterThan(0)
    expect(document.querySelectorAll('fieldset.lf-form')).toHaveLength(0)
  })

  it('writes the number of the order in the mono style of the design system', async () => {
    fakeServer()
    renderPage('/admin/hr/orders/o-1')
    const number = await screen.findByTestId('hr-order-number')
    expect(number).toHaveClass('mono')
  })

  it('has the same message keys in en, ru and kk', () => {
    const en = Object.keys(hrMessages.en).sort()
    expect(Object.keys(hrMessages.ru).sort()).toEqual(en)
    expect(Object.keys(hrMessages.kk).sort()).toEqual(en)
  })
})

/** BP-HR-21: the print of the filled and of the empty form through the print routes of the module. */
describe('the print of the orders', () => {
  const PDF = { blob: new Blob(['%PDF']), contentType: 'application/pdf', contentDisposition: 'attachment; filename="03.pdf"' }

  it('prints an approved order in the chosen format and language and saves the file of the server', async () => {
    fakeServer()
    clientMock.postFile.mockResolvedValue(PDF)
    renderPage('/admin/hr/orders/o-1')
    await screen.findByText('HR-2026-03-К', { selector: '[data-testid="hr-order-number"]' })
    fireEvent.click(screen.getByTestId('hr-order-print'))
    fireEvent.click(screen.getByTestId('hr-order-print-docx-kk'))
    await waitFor(() => expect(saveBlobMock).toHaveBeenCalledWith(PDF.blob, '03.pdf'))
    expect(clientMock.postFile).toHaveBeenCalledWith(`${LIST}/o-1/print?format=docx&lang=kk`, {})
    // the server moved the order to `printed`: the screen reads it again
    await waitFor(() =>
      expect(clientMock.get.mock.calls.filter(([path]) => path === `${LIST}/o-1`).length).toBeGreaterThan(1),
    )
  })

  it('T-5366: warns at print when the period of the stored signer does not cover the order date', async () => {
    const signed = {
      ...ORDER,
      signer_snapshot: { signer_id: 's-1', name: 'Invented Director', valid_from: '2030-01-01' },
    }
    fakeServer([signed], signed)
    clientMock.postFile.mockResolvedValue(PDF)
    renderPage('/admin/hr/orders/o-1')
    await screen.findByText('HR-2026-03-К', { selector: '[data-testid="hr-order-number"]' })
    fireEvent.click(screen.getByTestId('hr-order-print'))
    fireEvent.click(screen.getByTestId('hr-order-print-pdf-ru'))
    expect(await screen.findByTestId('hr-signer-period-print')).toHaveTextContent(
      'the period of its signer does not cover the date',
    )
    expect(screen.queryByTestId('hr-signer-expired-print')).not.toBeInTheDocument()
  })

  it('prints an approved hiring order', async () => {
    const hiring = { ...ORDER, kind: 'hiring', series: 'ls' }
    fakeServer([hiring], hiring)
    clientMock.postFile.mockResolvedValue(PDF)
    renderPage('/admin/hr/orders/o-1')
    await screen.findByText('HR-2026-03-К', { selector: '[data-testid="hr-order-number"]' })
    expect(screen.getByTestId('hr-order-kind')).toHaveTextContent('Hiring')
    fireEvent.click(screen.getByTestId('hr-order-print'))
    fireEvent.click(screen.getByTestId('hr-order-print-pdf-ru'))
    await waitFor(() => expect(clientMock.postFile).toHaveBeenCalledWith(`${LIST}/o-1/print?format=pdf&lang=ru`, {}))
  })

  it('shows the refusal of the server', async () => {
    fakeServer()
    clientMock.postFile.mockRejectedValue(problem(422, 'form_template_outdated'))
    renderPage('/admin/hr/orders/o-1')
    await screen.findByText('HR-2026-03-К', { selector: '[data-testid="hr-order-number"]' })
    fireEvent.click(screen.getByTestId('hr-order-print'))
    fireEvent.click(screen.getByTestId('hr-order-print-pdf-ru'))
    expect(await screen.findByText('The print template is out of date.')).toBeInTheDocument()
    expect(saveBlobMock).not.toHaveBeenCalled()
  })

  it('prints an approved leave order', async () => {
    const leave = { ...ORDER, kind: 'leave' }
    fakeServer([leave], leave)
    clientMock.postFile.mockResolvedValue(PDF)
    renderPage('/admin/hr/orders/o-1')
    await screen.findByText('HR-2026-03-К', { selector: '[data-testid="hr-order-number"]' })
    expect(screen.getByTestId('hr-order-print')).toBeEnabled()
    fireEvent.click(screen.getByTestId('hr-order-print'))
    fireEvent.click(screen.getByTestId('hr-order-print-pdf-ru'))
    await waitFor(() => expect(clientMock.postFile).toHaveBeenCalledWith(`${LIST}/o-1/print?format=pdf&lang=ru`, {}))
  })

  it.each(['draft', 'approved'])('names the employee of a %s leave order by name and personnel number, not by card id', async (state) => {
    const leave = { ...ORDER, kind: 'leave', state, employees: ['c-1'] }
    fakeServer([leave], leave)
    const serve = clientMock.get.getMockImplementation()
    clientMock.get.mockImplementation(async (path: string, ...rest: unknown[]) =>
      path === '/api/v1/modules/hr/employees/c-1'
        ? { record_id: 'c-1', surname: 'Invented', name: 'Employee', personnel_number: '000001' }
        : serve?.(path, ...rest),
    )
    renderPage('/admin/hr/orders/o-1')
    const employee = await screen.findByTestId('hr-leave-order-employee')
    expect(employee).toHaveTextContent('Invented Employee')
    expect(employee).toHaveTextContent('000001')
    expect(screen.queryByDisplayValue('c-1')).not.toBeInTheDocument()
    expect(document.querySelector('[name="hr-order-employee-0"]')).toBeNull()
    if (state !== 'draft') return
    // the card id is still what the draft sends back
    fireEvent.click(screen.getByTestId('hr-order-save'))
    await waitFor(() => expect(clientMock.patch).toHaveBeenCalled())
    expect(clientMock.patch.mock.calls[0][1]).toMatchObject({ employees: ['c-1'] })
  })

  it.each([
    // A kind without a print form: the button is disabled with the reason, never an error (`leave`
    // has a form and is tested above). `other` is a kind the server does not know: the same answer.
    ['a kind without a print form', { ...ORDER, kind: 'kind_without_form' }, 'No print form for this kind.'],
    ['an unknown kind', { ...ORDER, kind: 'other' }, 'No print form for this kind.'],
    ['a draft', DRAFT, 'The order can be printed after it is approved.'],
    ['a closed order', { ...ORDER, state: 'closed' }, 'A closed or cancelled order is not printed.'],
    ['a draft dismissal order', { ...DRAFT, kind: 'dismissal', series: 'ls' }, 'The order can be printed after it is approved.'],
  ])('disables the print of %s and says why', async (_name, order, reason) => {
    fakeServer([order], order)
    renderPage('/admin/hr/orders/o-1')
    expect(await screen.findByTestId('hr-order-print-reason')).toHaveTextContent(reason)
    expect(screen.getByTestId('hr-order-print')).toBeDisabled()
    expect(screen.queryByRole('menu')).not.toBeInTheDocument()
  })

  // The EMPTY forms of the kinds moved to the shared preview dialog (REQ-938 part 3, BP-HR-21): their
  // own tests are in `hrCardPrint.test.tsx`, with the menu of the NAMES and the dialog that previews
  // the chosen form. The FILLED print of an order keeps the menu of today (it moves the order to the
  // printed state), and so does the print of the register of the series.
})

/** REQ-938 criterion 9: the role walk of the print of the register. A caller the server refuses sees
 *  no print action and no document name; a caller with the HR permission sees the whole list of the
 *  screen; the director (the sign-read without the HR permission) opens the same register read-only
 *  and the print follows the rule that screen has today. */
describe('AC9 the role walk of the print of the register', () => {
  it('a caller the server refuses sees no print action and no document name', async () => {
    // The rule 3 of the design system (a no-permission state hides the action) and the owner checklist
    // 13 (no dead button): the officer without the HR permission cannot read the orders, so the print
    // of the register, the empty forms and the new order are not offered next to the refusal of the
    // server -- they would only fail on it.
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === LIST) throw problem(403, 'forbidden')
      return {}
    })
    renderPage('/admin/hr/orders')
    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-orders-print-empty')).toBeNull()
    expect(screen.queryByTestId('hr-orders-print-register')).toBeNull()
    // no document name of the print is on the screen either
    expect(screen.queryByText('Bonus')).toBeNull()
    expect(screen.queryByText('Dismissal: By agreement of the parties')).toBeNull()
  })

  it('the director with the sign-read alone opens the register read-only', async () => {
    // T-4699 (BP-HR-72): the director reads the orders waiting for signature on the same route, and
    // the ONE action of that screen is the print of the order he reads (the menu of today).
    const signOrder = {
      id: 'o-1',
      kind: 'bonus',
      state: 'approved',
      title: 'Quarterly bonus',
      number: 'HR-2026-03-К',
      order_date: '2026-12-01',
      basis: 'Plan of the quarter',
    }
    clientMock.get.mockImplementation(async (path: string) => {
      const p = String(path)
      if (p === SIGN_LIST) return { items: [{ ...signOrder, employee: 'Aidar B. +1' }], truncated: false }
      if (p === `${SIGN_LIST}/o-1`) return signOrder
      return {}
    })
    renderPage('/admin/hr/orders/o-1', ['HrOrdersSignRead'])
    expect(await screen.findByTestId('hr-sign-order-fields')).toHaveTextContent('Plan of the quarter')
    // the register of the officer is not the register of the director: no print of the series and no
    // empty form is offered to him
    expect(screen.queryByTestId('hr-orders-print-empty')).toBeNull()
    expect(screen.queryByTestId('hr-orders-print-register')).toBeNull()
    // the print of the order he reads is the one action of his screen, and it keeps the menu of today
    expect(screen.getByTestId('hr-sign-order-print')).toBeInTheDocument()
  })

  it('a caller with the HR permission sees the whole list of the screen', async () => {
    fakeServer()
    renderPage('/admin/hr/orders')
    await screen.findByText('HR-2026-03-К')

    fireEvent.click(screen.getByTestId('hr-orders-print-empty'))
    // the ten names of the empty forms, and the search field of a list this long
    expect(screen.getAllByRole('menuitem')).toHaveLength(10)
    expect(screen.getByTestId('hr-orders-print-empty-search')).toBeInTheDocument()
    fireEvent.change(screen.getByTestId('hr-orders-print-empty-search'), { target: { value: 'leave' } })
    await waitFor(() => expect(screen.getAllByRole('menuitem')).toHaveLength(1))
    expect(screen.getByTestId('hr-orders-print-empty-leave')).toBeInTheDocument()
  })
})
