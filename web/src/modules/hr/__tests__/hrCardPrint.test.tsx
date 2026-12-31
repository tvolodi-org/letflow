// @vitest-environment jsdom
/** HR slice H3, row B10 (BP-HR-35): the print of the documents of the card through the SHARED print
 *  dialog (REQ-938, T-5098), and the print of the EMPTY FORMS of the kinds of the register
 *  (BP-HR-21, REQ-938 part 3).
 *
 *  The menu of a screen lists the NAMES of the six card documents only -- no format and no language in
 *  an entry (the menu of today crossed a document with four choices). Choosing a name opens the shared
 *  dialog (`web/src/components/ui/PrintPreviewDialog.tsx::PrintAction`): it previews the document in the
 *  chosen language and offers save PDF, save Word and print.
 *
 *  The FILLED print hangs on the card itself (the hiring application, the labour contract, the
 *  tax-deduction statement, the personal sheet and the two dismissal documents); the EMPTY print hangs
 *  on the list of the cards, because it needs no card. The TEN empty forms of the kinds hang on the
 *  register of the orders: the menu of the register lists the names of the ten forms, and the dialog
 *  previews the chosen one.
 *
 *  Invented people only (D-261). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { hrRouteObjects } from '../hrRoutes'
import { hrQueryKeys } from '../hrQueryKeys'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({
  get: vi.fn(),
  post: vi.fn(),
  patch: vi.fn(),
  put: vi.fn(),
  postFile: vi.fn(),
  getBlob: vi.fn(),
}))
const saveBlobMock = vi.hoisted(() => vi.fn())
vi.mock('@/lib/saveBlob', () => ({ saveBlob: saveBlobMock }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const entitiesMock = vi.hoisted(() => ({ queryRecords: vi.fn() }))
vi.mock('@/api/entities', () => ({ entitiesApi: { queryRecords: entitiesMock.queryRecords } }))

const EMPLOYEES_PATH = '/api/v1/modules/hr/employees'
const ORDERS_PATH = '/api/v1/modules/hr/orders'
const ORDER_KINDS_PATH = '/api/v1/modules/hr/order-kinds'
/** T-5464: the answer of the server that says which languages of a form come out of ONE file. */
const PRINT_LANGUAGES_PATH = `${EMPLOYEES_PATH}/print-languages`

/** The ten names of the empty forms of the register, in the order of the menu
 *  (`hrPrint.ts::EMPTY_PRINT_FORMS`: one entry per template, so a dismissal order has one per type).
 *  The name of a dismissal form carries the type after the kind -- the wording the menu of today
 *  grouped them with. */
const EMPTY_FORM_NAMES = [
  'Bonus',
  'Cancellation',
  'Dismissal: By agreement of the parties',
  'Dismissal: Negative probation result',
  'Hiring',
  'Leave',
  'Work on a day off',
  'Overtime',
  'Business trip',
  'Transfer',
]

/** The six card documents of the menu, in the order of the menu (BP-HR-35). The names come from the
 *  catalogue of the module (`hrMessages.ts`), so the menu shows them in the language of the screen. */
const NAMES = [
  'Hiring application',
  'Labour contract',
  'Tax-deduction statement',
  'Personal sheet',
  'Dismissal application',
  'Notice of a negative probation result',
]

/** An invented card of the company (D-261: no real person). */
const CARD = {
  record_id: 'card-1',
  personnel_number: '000001',
  org_unit_id: 'unit-1',
  position_id: 'pos-1',
  surname: 'Invented',
  name: 'Employee',
  patronymic: 'Testovich',
  gender: 'male',
  status: 'working',
}

/** The fake server: the card of the company, the list of the cards and the print languages.
 *
 *  `forms` is the answer of T-5464: the languages of a form that come out of ONE file (the labour
 *  contract is one Word file with a Kazakh and a Russian column, so the paper is the same whatever
 *  the language). Empty by default: every form prints a file per language and the dialog asks the
 *  language, as it did before. */
function fakeServer(forms: Record<string, string[]> = {}) {
  clientMock.get.mockImplementation(async (path: string) => {
    const p = String(path)
    if (p === PRINT_LANGUAGES_PATH) return { forms }
    if (p.startsWith(`${EMPLOYEES_PATH}/card-1`)) return CARD
    if (p.startsWith(EMPLOYEES_PATH)) return { items: [CARD], next_cursor: null }
    return {}
  })
  entitiesMock.queryRecords.mockImplementation(async (type: string) => ({
    items:
      type === 'org_unit'
        ? [{ record_id: 'unit-1', field_values: { name: 'Invented Unit', code: 'U-1' } }]
        : [{ record_id: 'pos-1', field_values: { name: 'Invented Position', code: 'P-1' } }],
    next_cursor: null,
  }))
}

/** The answer of the print route: the file under the name of its own Content-Disposition header. */
function printAnswer(form: string, format: string) {
  return {
    blob: new Blob([`${form}.${format}`]),
    contentType: format === 'pdf' ? 'application/pdf' : 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    contentDisposition: `attachment; filename="${form}.${format}"`,
  }
}

/** The register of the orders (BP-HR-21): the list of the series and the registry of the kinds the
 *  "New order" menu is built from. The register holds no order of the run: the print of an empty form
 *  needs none. */
function fakeRegister() {
  clientMock.get.mockImplementation(async (path: string) => {
    const p = String(path)
    if (p === ORDER_KINDS_PATH) return { items: [] }
    if (p === ORDERS_PATH) return { items: [], truncated: false }
    if (p === '/api/v1/tenant/settings') {
      return { tenant_id: 'tid-hr', app_name: 'Steppe Supply LLP', timezone: 'Asia/Almaty' }
    }
    return {}
  })
}

function renderPage(at: string, qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })) {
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

/** The name of the employee is on the screen TWICE by design: in the row of the list and in the
 *  heading of the card that is open (the card is the pane of the list of the cards). A wait on the
 *  TEXT finds both of them and refuses to choose -- and which of the two arrives first depends on
 *  the timing of the queries -- so the wait names the element it means. */
async function waitForEmployeeRow(): Promise<void> {
  await screen.findByRole('cell', { name: 'Invented Employee Testovich' })
}

/** The card that is open: its heading carries the name of the employee. */
async function waitForEmployeeCard(): Promise<void> {
  await screen.findByRole('heading', { name: 'Invented Employee Testovich' })
}

beforeEach(() => {
  clientMock.get.mockReset()
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  clientMock.put.mockReset()
  clientMock.postFile.mockReset()
  clientMock.getBlob.mockReset()
  saveBlobMock.mockReset()
  // The interface is in English: the print of a document is in the language of the DOCUMENT (Russian
  // and Kazakh only -- the HR print routes know no other), not in the language of the interface.
  useUiLocaleStore.getState().setLocaleTransient('en')
  // jsdom does not make an object URL of a blob; the preview of the dialog needs one.
  URL.createObjectURL = vi.fn(() => 'blob:hr-print-preview')
  URL.revokeObjectURL = vi.fn()
})
afterEach(() => cleanup())

describe('B10 the print of the documents of the card', () => {
  it.each<[string, string, string, () => Promise<void>]>([
    ['the list of the cards', '/admin/hr/employees', 'hr-employees-print-empty', waitForEmployeeRow],
    ['the card of the employee', '/admin/hr/employees/card-1', 'hr-employee-card-print', waitForEmployeeCard],
  ])('AC1: the menu of %s lists the six names, no format and no language', async (_what, at, testId, wait) => {
    fakeServer()
    renderPage(at)
    await wait()

    fireEvent.click(screen.getByTestId(testId))
    const items = screen.getAllByRole('menuitem')
    expect(items.map(item => item.textContent)).toEqual(NAMES)
    for (const item of items) {
      const text = (item.textContent ?? '').toLowerCase()
      expect(text).not.toContain('pdf')
      expect(text).not.toContain('docx')
      expect(text).not.toContain('word')
      expect(text).not.toContain('russian')
      expect(text).not.toContain('kazakh')
    }
  })

  it('T-5366: the dialog warns about the signer when the print of the contract says so', async () => {
    fakeServer()
    clientMock.getBlob.mockImplementation(async (_path: string, params: { form: string; format: string }) => ({
      ...printAnswer(params.form, params.format),
      headers: new Headers({ 'x-letflow-hr-signer-warning': 'period;expired=2026-02-01' }),
    }))
    renderPage('/admin/hr/employees/card-1')
    await waitForEmployeeCard()

    fireEvent.click(screen.getByTestId('hr-employee-card-print'))
    fireEvent.click(screen.getByTestId('hr-employee-card-print-hr_contract'))

    const notice = await screen.findByTestId('hr-employee-card-print-notice')
    expect(notice).toHaveTextContent('the period of its signer does not cover the date')
    expect(notice).toHaveTextContent('The power of attorney of this signer expired on')
  })

  it('AC3: choosing a name reads the preview with format=pdf in the language of the document', async () => {
    fakeServer()
    clientMock.getBlob.mockImplementation(async (_path: string, params: { form: string; format: string }) =>
      printAnswer(params.form, params.format),
    )
    renderPage('/admin/hr/employees/card-1')
    await waitForEmployeeCard()

    fireEvent.click(screen.getByTestId('hr-employee-card-print'))
    fireEvent.click(screen.getByTestId('hr-employee-card-print-hr_contract'))

    // The interface is in English, the document has no English: the preview is read in Russian.
    await waitFor(() =>
      expect(clientMock.getBlob).toHaveBeenCalledWith(`${EMPLOYEES_PATH}/card-1/print`, {
        form: 'hr_contract',
        format: 'pdf',
        lang: 'ru',
      }),
    )
    expect(await screen.findByTestId('hr-employee-card-print-preview')).toBeInTheDocument()
  })

  // T-5464 (the follow-up of T-5358): the language is asked only when it changes the paper. The
  // labour contract is ONE Word file with a Kazakh and a Russian column: whatever language the
  // caller asks for, the same paper comes out, so the dialog asks no language and says in one
  // line that the paper holds both. The server says which forms share one file; the screen carries
  // no list of form names.
  it('T-5464: the labour contract of ONE file for both languages asks no language', async () => {
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    fakeServer({ hr_contract: ['kk', 'ru'] })
    clientMock.getBlob.mockImplementation(async (_path: string, params: { form: string; format: string }) =>
      printAnswer(params.form, params.format),
    )
    renderPage('/admin/hr/employees/card-1', qc)
    await waitForEmployeeCard()

    // the answer of the server is read before the menu is used
    await waitFor(() => expect(clientMock.get).toHaveBeenCalledWith(PRINT_LANGUAGES_PATH))
    await waitFor(() =>
      expect(qc.getQueryData(hrQueryKeys.printLanguages('tid-hr'))).toEqual({ forms: { hr_contract: ['kk', 'ru'] } }),
    )

    fireEvent.click(screen.getByTestId('hr-employee-card-print'))
    fireEvent.click(screen.getByTestId('hr-employee-card-print-hr_contract'))

    const dialog = await screen.findByTestId('hr-employee-card-print-dialog')
    // no language field: the paper does not change with the language
    expect(within(dialog).queryByLabelText('Language')).toBeNull()
    expect(screen.getByTestId('hr-employee-card-print-one-paper')).toHaveTextContent('In Kazakh and Russian')
  })

  it.each<[string, string, string, string, () => Promise<void>]>([
    [
      'the list of the cards',
      '/admin/hr/employees',
      'hr-employees-print-empty',
      `${EMPLOYEES_PATH}/print-empty`,
      waitForEmployeeRow,
    ],
    [
      'the card of the employee',
      '/admin/hr/employees/card-1',
      'hr-employee-card-print',
      `${EMPLOYEES_PATH}/card-1/print`,
      waitForEmployeeCard,
    ],
  ])(
    'AC3: the Kazakh of the dialog is the language of the preview and of the Word file (%s)',
    async (_what, at, testId, path, wait) => {
      fakeServer()
      clientMock.getBlob.mockImplementation(async (_path: string, params: { form: string; format: string }) =>
        printAnswer(params.form, params.format),
      )
      renderPage(at)
      await wait()

      fireEvent.click(screen.getByTestId(testId))
      fireEvent.click(screen.getByTestId(`${testId}-hr_contract`))

      // The dialog opens in the language of the interface (English) and the HR documents have no
      // English: the select of the dialog offers Russian and Kazakh, and the choice is the language
      // of the read.
      const dialog = await screen.findByTestId(`${testId}-dialog`)
      const select = within(dialog).getByLabelText('Language') as HTMLSelectElement
      expect(Array.from(select.options).map((o) => o.value)).toEqual(['ru', 'kk'])
      fireEvent.change(select, { target: { value: 'kk' } })

      await waitFor(() =>
        expect(clientMock.getBlob).toHaveBeenCalledWith(path, { form: 'hr_contract', format: 'pdf', lang: 'kk' }),
      )

      fireEvent.click(await screen.findByTestId(`${testId}-save-word`))
      await waitFor(() =>
        expect(clientMock.getBlob).toHaveBeenCalledWith(path, { form: 'hr_contract', format: 'docx', lang: 'kk' }),
      )
      await waitFor(() => expect(saveBlobMock).toHaveBeenCalledWith(expect.anything(), 'hr_contract.docx'))
    },
  )

  it.each<[string, string, string, string, () => Promise<void>]>([
    [
      'the list of the cards',
      '/admin/hr/employees',
      'hr-employees-print-empty',
      `${EMPLOYEES_PATH}/print-empty`,
      waitForEmployeeRow,
    ],
    [
      'the card of the employee',
      '/admin/hr/employees/card-1',
      'hr-employee-card-print',
      `${EMPLOYEES_PATH}/card-1/print`,
      waitForEmployeeCard,
    ],
  ])(
    'AC3: the interface in Kazakh opens the preview in Kazakh (%s)',
    async (_what, at, testId, path, wait) => {
      // The interface in the language the document has: the preview opens in it, with no choice made.
      useUiLocaleStore.getState().setLocaleTransient('kk')
      fakeServer()
      clientMock.getBlob.mockImplementation(async (_path: string, params: { form: string; format: string }) =>
        printAnswer(params.form, params.format),
      )
      renderPage(at)
      await wait()

      fireEvent.click(screen.getByTestId(testId))
      fireEvent.click(screen.getByTestId(`${testId}-hr_contract`))

      await waitFor(() =>
        expect(clientMock.getBlob).toHaveBeenCalledWith(path, { form: 'hr_contract', format: 'pdf', lang: 'kk' }),
      )
    },
  )

  it('AC10: the Escape of the print dialog closes the dialog and keeps the card open', async () => {
    fakeServer()
    clientMock.getBlob.mockImplementation(async (_path: string, params: { form: string; format: string }) =>
      printAnswer(params.form, params.format),
    )
    renderPage('/admin/hr/employees/card-1')
    await waitForEmployeeCard()

    fireEvent.click(screen.getByTestId('hr-employee-card-print'))
    fireEvent.click(screen.getByTestId('hr-employee-card-print-hr_contract'))
    const dialog = await screen.findByTestId('hr-employee-card-print-dialog')

    // The Escape belongs to the dialog (REQ-938 criterion 10): the dialog closes and the focus comes back
    // to the trigger. The card is the pane of the list of the cards, and the pane closes on an Escape of
    // its own -- so the card must stay open under the dialog that runs inside it.
    fireEvent.keyDown(dialog, { key: 'Escape' })

    await waitFor(() => expect(screen.queryByTestId('hr-employee-card-print-dialog')).toBeNull())
    expect(screen.getByTestId('hr-employee-card-print')).toBeInTheDocument()
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId('hr-employee-card-print')))
  })

  it('AC3: the empty print of the list is read in the language of the document too', async () => {
    fakeServer()
    clientMock.getBlob.mockImplementation(async (_path: string, params: { form: string; format: string }) =>
      printAnswer(params.form, params.format),
    )
    renderPage('/admin/hr/employees')
    await waitForEmployeeRow()

    fireEvent.click(screen.getByTestId('hr-employees-print-empty'))
    fireEvent.click(screen.getByTestId('hr-employees-print-empty-hr_app_hire'))

    await waitFor(() =>
      expect(clientMock.getBlob).toHaveBeenCalledWith(`${EMPLOYEES_PATH}/print-empty`, {
        form: 'hr_app_hire',
        format: 'pdf',
        lang: 'ru',
      }),
    )
  })

  it('AC6: Save Word calls the route with format=docx and saves the file under the name of its own header', async () => {
    fakeServer()
    clientMock.getBlob.mockImplementation(async (_path: string, params: { form: string; format: string }) =>
      printAnswer(params.form, params.format),
    )
    renderPage('/admin/hr/employees')
    await waitForEmployeeRow()

    fireEvent.click(screen.getByTestId('hr-employees-print-empty'))
    fireEvent.click(screen.getByTestId('hr-employees-print-empty-hr_app_hire'))
    fireEvent.click(await screen.findByTestId('hr-employees-print-empty-save-word'))

    await waitFor(() =>
      expect(clientMock.getBlob).toHaveBeenCalledWith(`${EMPLOYEES_PATH}/print-empty`, {
        form: 'hr_app_hire',
        format: 'docx',
        lang: 'ru',
      }),
    )
    await waitFor(() => expect(saveBlobMock).toHaveBeenCalledWith(expect.anything(), 'hr_app_hire.docx'))
  })

  it('AC6: Save Word of the filled print of the card calls the route of the card', async () => {
    fakeServer()
    clientMock.getBlob.mockImplementation(async (_path: string, params: { form: string; format: string }) =>
      printAnswer(params.form, params.format),
    )
    renderPage('/admin/hr/employees/card-1')
    await waitForEmployeeCard()

    fireEvent.click(screen.getByTestId('hr-employee-card-print'))
    fireEvent.click(screen.getByTestId('hr-employee-card-print-hr_contract'))
    fireEvent.click(await screen.findByTestId('hr-employee-card-print-save-word'))

    await waitFor(() =>
      expect(clientMock.getBlob).toHaveBeenCalledWith(`${EMPLOYEES_PATH}/card-1/print`, {
        form: 'hr_contract',
        format: 'docx',
        lang: 'ru',
      }),
    )
    await waitFor(() => expect(saveBlobMock).toHaveBeenCalledWith(expect.anything(), 'hr_contract.docx'))
  })

  it.each(['hr_app_dismissal', 'hr_notice_dismissal'])('prints the dismissal form %s filled from the card', async (form) => {
    fakeServer()
    clientMock.getBlob.mockImplementation(async (_path: string, params: { form: string; format: string }) =>
      printAnswer(params.form, params.format),
    )
    renderPage('/admin/hr/employees/card-1')
    await waitForEmployeeCard()

    fireEvent.click(screen.getByTestId('hr-employee-card-print'))
    fireEvent.click(screen.getByTestId(`hr-employee-card-print-${form}`))

    await waitFor(() =>
      expect(clientMock.getBlob).toHaveBeenCalledWith(`${EMPLOYEES_PATH}/card-1/print`, { form, format: 'pdf', lang: 'ru' }),
    )
  })

  it.each(['hr_app_dismissal', 'hr_notice_dismissal'])('prints the dismissal form %s empty from the list', async (form) => {
    fakeServer()
    clientMock.getBlob.mockImplementation(async (_path: string, params: { form: string; format: string }) =>
      printAnswer(params.form, params.format),
    )
    renderPage('/admin/hr/employees')
    await waitForEmployeeRow()

    fireEvent.click(screen.getByTestId('hr-employees-print-empty'))
    fireEvent.click(screen.getByTestId(`hr-employees-print-empty-${form}`))

    await waitFor(() =>
      expect(clientMock.getBlob).toHaveBeenCalledWith(`${EMPLOYEES_PATH}/print-empty`, { form, format: 'pdf', lang: 'ru' }),
    )
  })

  const REFUSED = { details: { detail: 'form_template_outdated' } }
  const REFUSED_TEXT = /The print template is out of date|Шаблон печатной формы устарел/

  it('shows the refusal of a filled print on the card', async () => {
    fakeServer()
    clientMock.getBlob.mockRejectedValue(REFUSED)
    renderPage('/admin/hr/employees/card-1')
    await waitForEmployeeCard()
    expect(screen.queryByText(REFUSED_TEXT)).toBeNull()

    fireEvent.click(screen.getByTestId('hr-employee-card-print'))
    fireEvent.click(screen.getByTestId('hr-employee-card-print-hr_contract'))

    expect(await screen.findByText(REFUSED_TEXT)).toBeInTheDocument()
    expect(saveBlobMock).not.toHaveBeenCalled()
  })

  it('shows the refusal of an empty print on the list of the cards', async () => {
    fakeServer()
    clientMock.getBlob.mockRejectedValue(REFUSED)
    renderPage('/admin/hr/employees')
    await waitForEmployeeRow()
    expect(screen.queryByText(REFUSED_TEXT)).toBeNull()

    fireEvent.click(screen.getByTestId('hr-employees-print-empty'))
    fireEvent.click(screen.getByTestId('hr-employees-print-empty-hr_app_hire'))

    expect(await screen.findByText(REFUSED_TEXT)).toBeInTheDocument()
    expect(saveBlobMock).not.toHaveBeenCalled()
  })
})

/** BP-HR-21 (REQ-938 part 3): the TEN empty forms of the kinds print through the shared preview
 *  dialog. The menu of the register lists the NAMES of the forms only -- the menu of today crossed a
 *  form with four choices (format and language), so the register offered forty entries. */
describe('BP-HR-21 the empty forms of the kinds of the register', () => {
  it('AC1: the menu of the register lists the ten names, no format and no language', async () => {
    fakeRegister()
    renderPage('/admin/hr/orders')
    await screen.findByTestId('hr-orders-print-empty')

    fireEvent.click(screen.getByTestId('hr-orders-print-empty'))
    const items = screen.getAllByRole('menuitem')
    expect(items.map(item => item.textContent)).toEqual(EMPTY_FORM_NAMES)
    for (const item of items) {
      const text = (item.textContent ?? '').toLowerCase()
      expect(text).not.toContain('pdf')
      expect(text).not.toContain('docx')
      expect(text).not.toContain('word')
      expect(text).not.toContain('russian')
      expect(text).not.toContain('kazakh')
    }
  })

  it('AC2: the list of ten names is searchable: the search field shows and filters', async () => {
    fakeRegister()
    renderPage('/admin/hr/orders')
    await screen.findByTestId('hr-orders-print-empty')

    fireEvent.click(screen.getByTestId('hr-orders-print-empty'))
    // ten names are above the threshold of the shared component: the menu shows a search field
    expect(screen.getByTestId('hr-orders-print-empty-search')).toBeInTheDocument()
    expect(screen.getAllByRole('menuitem')).toHaveLength(10)

    fireEvent.change(screen.getByTestId('hr-orders-print-empty-search'), { target: { value: 'dismissal' } })
    await waitFor(() => expect(screen.getAllByRole('menuitem')).toHaveLength(2))
    expect(screen.getByTestId('hr-orders-print-empty-dismissal-agreement')).toBeInTheDocument()
    expect(screen.getByTestId('hr-orders-print-empty-dismissal-probation_failed')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-orders-print-empty-bonus')).toBeNull()

    fireEvent.change(screen.getByTestId('hr-orders-print-empty-search'), { target: { value: 'transfer' } })
    await waitFor(() => expect(screen.getAllByRole('menuitem')).toHaveLength(1))
    expect(screen.getByTestId('hr-orders-print-empty-transfer')).toBeInTheDocument()
  })

  it('AC3/AC4: choosing a name reads the preview with format=pdf and offers Russian and Kazakh only', async () => {
    fakeRegister()
    clientMock.getBlob.mockImplementation(
      async (_path: string, params: { kind: string; format: string; lang: string }) => ({
        blob: new Blob(['%PDF']),
        contentType: 'application/pdf',
        contentDisposition: `attachment; filename="hr_order_${params.kind}_empty.${params.format}"`,
      }),
    )
    renderPage('/admin/hr/orders')
    await screen.findByTestId('hr-orders-print-empty')

    fireEvent.click(screen.getByTestId('hr-orders-print-empty'))
    fireEvent.click(screen.getByTestId('hr-orders-print-empty-bonus'))

    // The interface is in English and the form has no English: the preview opens in Russian, and it
    // is read with format=pdf -- the only format a browser can show.
    await waitFor(() =>
      expect(clientMock.getBlob).toHaveBeenCalledWith(`${ORDERS_PATH}/print-empty`, {
        kind: 'bonus',
        format: 'pdf',
        lang: 'ru',
      }),
    )
    const dialog = await screen.findByTestId('hr-orders-print-empty-dialog')
    const select = within(dialog).getByLabelText('Language') as HTMLSelectElement
    expect(Array.from(select.options).map(o => o.value)).toEqual(['ru', 'kk'])
    expect(await screen.findByTestId('hr-orders-print-empty-preview')).toBeInTheDocument()
  })

  it('the empty dismissal form sends its type with the preview and with the Word file', async () => {
    // The server has one template per type of the dismissal and refuses the empty form of a dismissal
    // without its type: the type travels with EVERY call of the route.
    fakeRegister()
    clientMock.getBlob.mockImplementation(
      async (_path: string, params: { kind: string; type?: string; format: string; lang: string }) => ({
        blob: new Blob([`${params.kind}.${params.format}`]),
        contentType: 'application/pdf',
        contentDisposition: `attachment; filename="hr_order_${params.kind}_empty.${params.format}"`,
      }),
    )
    renderPage('/admin/hr/orders')
    await screen.findByTestId('hr-orders-print-empty')

    fireEvent.click(screen.getByTestId('hr-orders-print-empty'))
    fireEvent.click(screen.getByTestId('hr-orders-print-empty-dismissal-agreement'))

    await waitFor(() =>
      expect(clientMock.getBlob).toHaveBeenCalledWith(`${ORDERS_PATH}/print-empty`, {
        kind: 'dismissal',
        type: 'agreement',
        format: 'pdf',
        lang: 'ru',
      }),
    )

    fireEvent.click(await screen.findByTestId('hr-orders-print-empty-save-word'))
    await waitFor(() =>
      expect(clientMock.getBlob).toHaveBeenCalledWith(`${ORDERS_PATH}/print-empty`, {
        kind: 'dismissal',
        type: 'agreement',
        format: 'docx',
        lang: 'ru',
      }),
    )
    await waitFor(() => expect(saveBlobMock).toHaveBeenCalledWith(expect.anything(), 'hr_order_dismissal_empty.docx'))
  })

  it('the form of a kind without a type is asked for without a type', async () => {
    fakeRegister()
    clientMock.getBlob.mockImplementation(
      async (_path: string, params: { kind: string; format: string; lang: string }) => ({
        blob: new Blob(['%PDF']),
        contentType: 'application/pdf',
        contentDisposition: `attachment; filename="hr_order_${params.kind}_empty.${params.format}"`,
      }),
    )
    renderPage('/admin/hr/orders')
    await screen.findByTestId('hr-orders-print-empty')

    fireEvent.click(screen.getByTestId('hr-orders-print-empty'))
    fireEvent.click(screen.getByTestId('hr-orders-print-empty-hiring'))

    await waitFor(() =>
      expect(clientMock.getBlob).toHaveBeenCalledWith(`${ORDERS_PATH}/print-empty`, {
        kind: 'hiring',
        format: 'pdf',
        lang: 'ru',
      }),
    )
  })
})
