// @vitest-environment jsdom
/** HR slice H3, row B10 (BP-HR-35): the print of the documents of the card.
 *
 *  The FILLED print of a card document hangs on the card itself (the hiring application, the labour
 *  contract, the tax-deduction statement and the personal sheet); the EMPTY print hangs on the list
 *  of the cards, because it needs no card. The menu offers the format and the language, and the
 *  file of the server is saved under the name of the server.
 *
 *  Invented people only (D-261). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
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

const PDF = {
  blob: new Blob(['%PDF']),
  contentType: 'application/pdf',
  contentDisposition: 'attachment; filename="hr_contract.pdf"',
}

function fakeServer() {
  clientMock.get.mockImplementation(async (path: string) => {
    const p = String(path)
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
  clientMock.put.mockReset()
  clientMock.postFile.mockReset()
  clientMock.getBlob.mockReset()
  saveBlobMock.mockReset()
})
afterEach(() => cleanup())

describe('B10 the print of the documents of the card', () => {
  it('prints the filled form of a document of the card in the chosen format and language', async () => {
    fakeServer()
    clientMock.getBlob.mockResolvedValue(PDF)
    renderPage('/admin/hr/employees/card-1')
    await screen.findByText('Invented Employee Testovich')

    fireEvent.click(screen.getByTestId('hr-employee-card-print'))
    fireEvent.click(screen.getByTestId('hr-employee-card-print-hr_contract-pdf-ru'))

    await waitFor(() => expect(saveBlobMock).toHaveBeenCalledWith(PDF.blob, 'hr_contract.pdf'))
    expect(clientMock.getBlob).toHaveBeenCalledWith(`${EMPLOYEES_PATH}/card-1/print`, {
      form: 'hr_contract',
      format: 'pdf',
      lang: 'ru',
    })
  })

  it('prints the empty form of a document from the list of the cards', async () => {
    fakeServer()
    clientMock.getBlob.mockResolvedValue(PDF)
    renderPage('/admin/hr/employees')
    await screen.findByText('Invented Employee Testovich')

    fireEvent.click(screen.getByTestId('hr-employees-print-empty'))
    fireEvent.click(screen.getByTestId('hr-employees-print-empty-hr_app_hire-docx-kk'))

    await waitFor(() => expect(saveBlobMock).toHaveBeenCalled())
    expect(clientMock.getBlob).toHaveBeenCalledWith(`${EMPLOYEES_PATH}/print-empty`, {
      form: 'hr_app_hire',
      format: 'docx',
      lang: 'kk',
    })
  })

  it.each(['hr_app_dismissal', 'hr_notice_dismissal'])('prints the dismissal form %s filled from the card', async (form) => {
    fakeServer()
    clientMock.getBlob.mockResolvedValue(PDF)
    renderPage('/admin/hr/employees/card-1')
    await screen.findByText('Invented Employee Testovich')

    fireEvent.click(screen.getByTestId('hr-employee-card-print'))
    fireEvent.click(screen.getByTestId(`hr-employee-card-print-${form}-pdf-kk`))

    await waitFor(() =>
      expect(clientMock.getBlob).toHaveBeenCalledWith(`${EMPLOYEES_PATH}/card-1/print`, { form, format: 'pdf', lang: 'kk' }),
    )
  })

  it.each(['hr_app_dismissal', 'hr_notice_dismissal'])('prints the dismissal form %s empty from the list', async (form) => {
    fakeServer()
    clientMock.getBlob.mockResolvedValue(PDF)
    renderPage('/admin/hr/employees')
    await screen.findByText('Invented Employee Testovich')

    fireEvent.click(screen.getByTestId('hr-employees-print-empty'))
    fireEvent.click(screen.getByTestId(`hr-employees-print-empty-${form}-docx-ru`))

    await waitFor(() =>
      expect(clientMock.getBlob).toHaveBeenCalledWith(`${EMPLOYEES_PATH}/print-empty`, { form, format: 'docx', lang: 'ru' }),
    )
  })

  const REFUSED = { details: { detail: 'form_template_outdated' } }
  const REFUSED_TEXT = /The print template is out of date|Шаблон печатной формы устарел/

  it('shows the refusal of a filled print on the card', async () => {
    fakeServer()
    clientMock.getBlob.mockRejectedValue(REFUSED)
    renderPage('/admin/hr/employees/card-1')
    await screen.findByText('Invented Employee Testovich')
    expect(screen.queryByText(REFUSED_TEXT)).toBeNull()

    fireEvent.click(screen.getByTestId('hr-employee-card-print'))
    fireEvent.click(screen.getByTestId('hr-employee-card-print-hr_contract-pdf-ru'))

    expect(await screen.findByText(REFUSED_TEXT)).toBeInTheDocument()
    expect(saveBlobMock).not.toHaveBeenCalled()
  })

  it('shows the refusal of an empty print on the list of the cards', async () => {
    fakeServer()
    clientMock.getBlob.mockRejectedValue(REFUSED)
    renderPage('/admin/hr/employees')
    await screen.findByText('Invented Employee Testovich')
    expect(screen.queryByText(REFUSED_TEXT)).toBeNull()

    fireEvent.click(screen.getByTestId('hr-employees-print-empty'))
    fireEvent.click(screen.getByTestId('hr-employees-print-empty-hr_app_hire-docx-kk'))

    expect(await screen.findByText(REFUSED_TEXT)).toBeInTheDocument()
    expect(saveBlobMock).not.toHaveBeenCalled()
  })
})
