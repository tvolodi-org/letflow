// @vitest-environment jsdom
/** BP-STOCK-59 / X4 slice X2: the Documents tab of the conclusion panel (network mocked): the list, the four
 *  actions, the states of the design section 1.1 and the rule of the state of the conclusion. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { fakeMasters, refusal, renderStock, withAll, withAtom, withPost } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn(), getBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const PAGE = '/admin/stock/conclusions'
const API = '/api/v1/modules/stock/conclusions'
const FILES = `${API}/c1/attachments`

const VIEW = {
  id: 'c1', number: 'KZ-17', conclusion_date: '2026-01-10', name: 'KZ-17 от 10.01.2026', kind: 'export',
  tnved_code: '8413', valid_from: '2026-01-10', valid_to: '2027-01-05', state: 'draft', validity: null,
  issued_by: 'Ministry', note: 'For the pumps', items: [],
}
const FILE = {
  id: 'f1', position: 1, is_main: true, file_name: 'scan.pdf', content_type: 'application/pdf',
  byte_size: 1048576, inserted_at: '2026-01-10T05:00:00Z', uploaded_by: 'u1', uploaded_by_label: 'Aigul B.',
}
const list = (over: Record<string, unknown> = {}) => ({
  conclusion_id: 'c1', state: 'draft', attachments: [FILE], can_write: true,
  limits: { max_files: 5, max_bytes: 10485760 }, ...over,
})

/** The server of the test: the register, the record and the list of the files. */
function serve(files: Record<string, unknown> | null = list(), state = 'draft') {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === API) return { rows: [], total: 0 }
    if (path === `${API}/c1`) return { ...VIEW, state }
    if (path === FILES) {
      if (files === null) throw refusal(500)
      return files
    }
    return {}
  })
}

const pdf = () => new File(['%PDF-1.4'], 'scan.pdf', { type: 'application/pdf' })

/** Opens the Documents tab of the panel of the record. */
async function openTab(access = withAll) {
  renderStock(`${PAGE}/c1`, access)
  await screen.findByTestId('detail-header')
  fireEvent.click(screen.getByRole('tab', { name: 'Documents' }))
}

beforeEach(() => {
  for (const f of Object.values(clientMock)) f.mockReset()
  fakeMasters(clientMock)
  const masters = clientMock.post.getMockImplementation()!
  clientMock.post.mockImplementation(async (path: string, body: unknown) =>
    path.startsWith(API) ? { id: 'c1' } : masters(path, body))
  clientMock.put.mockResolvedValue(FILE)
  clientMock.delete.mockResolvedValue(undefined)
  clientMock.getBlob.mockResolvedValue({ blob: new Blob(['%PDF-1.4']), contentType: 'application/pdf', contentDisposition: null, headers: new Headers() })
  serve()
  useUiLocaleStore.getState().setLocaleTransient('en')
  Object.assign(URL, { createObjectURL: vi.fn(() => 'blob:x'), revokeObjectURL: vi.fn() })
})
afterEach(() => cleanup())

describe('the list of the files', () => {
  it('names the file, its kind, its size, the day and the who', async () => {
    await openTab()
    const row = await screen.findByRole('row', { name: /scan\.pdf/ })
    expect(within(row).getByText('PDF')).toBeInTheDocument()
    expect(within(row).getByText('1 MB')).toBeInTheDocument()
    expect(within(row).getByText('Aigul B.')).toBeInTheDocument()
    expect(within(row).getByText('Main')).toBeInTheDocument()
  })

  it('an empty conclusion says that there is no file yet and offers the Add button', async () => {
    serve(list({ attachments: [] }))
    await openTab()
    expect(await screen.findByTestId('conclusion-docs-empty')).toHaveTextContent('No file yet')
    expect(screen.getByTestId('conclusion-docs-add')).toBeInTheDocument()
  })

  it('the list that does not load shows the error and the Retry button', async () => {
    serve(null)
    await openTab()
    expect(await screen.findByRole('button', { name: /retry/i })).toBeInTheDocument()
    expect(screen.queryByTestId('conclusion-docs-empty')).toBeNull()
  })

  it('the list that loads shows the skeleton', async () => {
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === FILES) return new Promise(() => undefined)
      if (path === `${API}/c1`) return { ...VIEW }
      return { rows: [], total: 0 }
    })
    renderStock(`${PAGE}/c1`, withAll)
    await screen.findByTestId('detail-header')
    expect(await screen.findAllByTestId('skeleton')).not.toHaveLength(0)
  })
})

describe('the four actions', () => {
  it('Add sends the file to the server and reads the list again', async () => {
    await openTab(withPost)
    const file = pdf()
    fireEvent.change(screen.getByTestId('conclusion-docs-file'), { target: { files: [file] } })
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(FILES, expect.any(FormData)))
    const body = clientMock.post.mock.calls.find(([p]) => p === FILES)![1] as FormData
    expect((body.get('file') as File).name).toBe('scan.pdf')
    await waitFor(() => expect(clientMock.get.mock.calls.filter(([p]) => p === FILES).length).toBeGreaterThan(1))
  })

  it('Open reads the bytes and opens them in a new tab', async () => {
    const click = vi.spyOn(HTMLAnchorElement.prototype, 'click').mockImplementation(() => undefined)
    await openTab(withAtom)
    fireEvent.click(await screen.findByTestId('conclusion-docs-open-f1'))
    await waitFor(() => expect(clientMock.getBlob).toHaveBeenCalledWith(`${FILES}/f1/content`))
    await waitFor(() => expect(click).toHaveBeenCalledTimes(1))
    expect(click.mock.contexts[0]).toHaveAttribute('target', '_blank')
    click.mockRestore()
  })

  it('Replace sends the new file to the row of the file', async () => {
    await openTab(withPost)
    const file = pdf()
    fireEvent.click(await screen.findByTestId('conclusion-docs-replace-f1'))
    fireEvent.change(screen.getByTestId('conclusion-docs-file'), { target: { files: [file] } })
    await waitFor(() => expect(clientMock.put).toHaveBeenCalledWith(`${FILES}/f1`, expect.any(FormData)))
    const body = clientMock.put.mock.calls[0][1] as FormData
    expect((body.get('file') as File).name).toBe('scan.pdf')
  })

  it('Delete asks first and deletes only after the confirmation', async () => {
    await openTab(withPost)
    fireEvent.click(await screen.findByTestId('conclusion-docs-delete-f1'))
    expect(clientMock.delete).not.toHaveBeenCalled()
    fireEvent.click(within(screen.getByTestId('confirm-dialog')).getByRole('button', { name: 'Delete' }))
    await waitFor(() => expect(clientMock.delete).toHaveBeenCalledWith(`${FILES}/f1`))
  })
})

describe('the refusals of the server', () => {
  const refuse = (status: number, reason: string) => {
    clientMock.post.mockImplementation(async (path: string) => {
      if (path === FILES) throw refusal(status, reason)
      return { id: 'c1' }
    })
  }

  it('a file that is too big is refused at the Add button', async () => {
    refuse(422, 'document_too_large')
    await openTab(withPost)
    fireEvent.change(screen.getByTestId('conclusion-docs-file'), { target: { files: [pdf()] } })
    expect(await screen.findByText('The file is bigger than 10 MB.')).toBeInTheDocument()
  })

  it('a file of the wrong kind is refused at the Add button', async () => {
    refuse(422, 'document_type_not_allowed')
    await openTab(withPost)
    fireEvent.change(screen.getByTestId('conclusion-docs-file'), { target: { files: [pdf()] } })
    expect(await screen.findByText('This is not a PDF or a picture.')).toBeInTheDocument()
  })
})

describe('who may do what', () => {
  it('a reader without the write permission sees the list and no Add button', async () => {
    serve(list({ can_write: false }))
    await openTab(withAtom)
    expect(await screen.findByText('scan.pdf')).toBeInTheDocument()
    expect(screen.queryByTestId('conclusion-docs-add')).toBeNull()
    expect(screen.getByText('You can read the files, but not change them.')).toBeInTheDocument()
  })

  it('a registered conclusion takes a new file, but its files are never replaced or deleted', async () => {
    serve(list({ state: 'registered' }), 'registered')
    await openTab(withPost)
    expect(await screen.findByTestId('conclusion-docs-add')).toBeInTheDocument()
    expect(screen.queryByTestId('conclusion-docs-replace-f1')).toBeNull()
    expect(screen.queryByTestId('conclusion-docs-delete-f1')).toBeNull()
    expect(screen.getByText('A registered conclusion is not changed: its files stay as they are.')).toBeInTheDocument()
  })

  it('a cancelled conclusion takes no file', async () => {
    serve(list({ state: 'cancelled' }), 'cancelled')
    await openTab(withPost)
    expect(await screen.findByText('A cancelled conclusion takes no file.')).toBeInTheDocument()
    expect(screen.queryByTestId('conclusion-docs-add')).toBeNull()
  })
})
