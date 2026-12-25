// @vitest-environment jsdom
/** T-5113 (GUI audit F9): the stock document list is searched by a part of the document number, the filters and the
 *  search stand in the shared FilterBar, and a list that matches nothing says so (network mocked). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { StockIntlProvider } from '../StockIntlProvider'
import { DocumentList } from '../documents/DocumentList'
import { DOCS, fakeMasters, withPost } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const ROWS = [
  { id: 'd1', kind: 'receipt', state: 'issued', number: 'RC-000042', org_unit_id: 'u1', event_time: '2026-11-03T09:15:00Z' },
  { id: 'd2', kind: 'issue', state: 'draft', number: null, org_unit_id: 'u1', event_time: null },
]

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  fakeMasters(clientMock)
  clientMock.get.mockResolvedValue({ rows: ROWS, next_cursor: null })
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => {
  cleanup()
  vi.useRealTimers()
  useUiLocaleStore.getState().reloadFromEnvironment()
})

/** The calls of the document list, with the query keys they carried. */
function listCalls(): Record<string, string>[] {
  return clientMock.get.mock.calls.filter(([p]) => p === DOCS).map(([, params]) => (params ?? {}) as Record<string, string>)
}

function renderList(selectedId?: string) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider state={withPost}>
        <MemoryRouter>
          <StockIntlProvider>
            <DocumentList selectedId={selectedId} />
          </StockIntlProvider>
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

/** The search waits 300 ms after the last keystroke before it enters the query. */
async function settleDebounce() {
  await act(async () => {
    vi.advanceTimersByTime(300)
  })
}

describe('T-5113 search of the document list', () => {
  it('AC1 the search is the first control of the bar and enters the query only after the debounce', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true })
    renderList()
    await screen.findAllByTestId('document-row')

    const input = screen.getByLabelText('Search by number')
    const bar = screen.getByTestId('filter-bar')
    expect(bar.firstElementChild?.contains(input)).toBe(true)

    const before = listCalls().length
    fireEvent.change(input, { target: { value: 'RC-00' } })
    expect(listCalls().length).toBe(before)

    await settleDebounce()
    await waitFor(() => expect(listCalls().at(-1)).toEqual({ number: 'RC-00' }))
  })

  it('AC1 an empty search is not sent', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true })
    renderList()
    await screen.findAllByTestId('document-row')

    fireEvent.change(screen.getByLabelText('Search by number'), { target: { value: '   ' } })
    await settleDebounce()
    await waitFor(() => expect(listCalls().length).toBe(1))
    expect(listCalls().at(-1)).toEqual({})
  })

  it('AC2 the filters and the search combine, and the clear action resets all of them', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true })
    renderList()
    await screen.findAllByTestId('document-row')

    fireEvent.change(screen.getByLabelText('Kind'), { target: { value: 'receipt' } })
    await waitFor(() => expect(listCalls().at(-1)).toEqual({ kind: 'receipt' }))

    fireEvent.change(screen.getByLabelText('Search by number'), { target: { value: 'RC-00' } })
    await settleDebounce()
    await waitFor(() => expect(listCalls().at(-1)).toEqual({ kind: 'receipt', number: 'RC-00' }))

    expect(screen.getAllByTestId('filter-bar-chip').map((c) => c.textContent)).toEqual(['Number: RC-00', 'Kind: Receipt'])

    fireEvent.click(screen.getByTestId('filter-bar-clear'))
    await settleDebounce()
    await waitFor(() => expect(listCalls().at(-1)).toEqual({}))
    expect(screen.queryAllByTestId('filter-bar-chip')).toHaveLength(0)
    expect(screen.getByLabelText('Search by number')).toHaveValue('')
  })

  it('AC3 a list that matches nothing says so and offers the clear action, not the new document', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true })
    clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
    renderList()
    await screen.findByTestId('document-list')

    fireEvent.change(screen.getByLabelText('Search by number'), { target: { value: 'ZZ' } })
    await settleDebounce()

    await waitFor(() =>
      expect(screen.getByText('No document matches. Clear the search or the filters.')).toBeInTheDocument(),
    )
    expect(screen.queryByRole('button', { name: 'New document' })).toBeNull()
    expect(screen.getByTestId('document-list-clear')).toBeInTheDocument()
  })

  it('AC3 the empty state of a company without documents keeps the new document action', async () => {
    clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
    renderList()
    await screen.findByTestId('document-list')
    expect(await screen.findByText('No stock documents found.')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'New document' })).toBeInTheDocument()
  })

  it('AC2 the selected row keeps its mark when the search keeps it', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true })
    renderList('d1')
    await screen.findAllByTestId('document-row')
    expect(screen.getAllByTestId('document-row')[0]).toHaveAttribute('aria-current', 'true')

    fireEvent.change(screen.getByLabelText('Search by number'), { target: { value: 'RC' } })
    await settleDebounce()
    await waitFor(() => expect(listCalls().at(-1)).toEqual({ number: 'RC' }))
    expect(screen.getAllByTestId('document-row')[0]).toHaveAttribute('aria-current', 'true')
  })

  it('AC4 the search and the empty state speak the language of the user', async () => {
    for (const [locale, label, placeholder, empty] of [
      ['ru', 'Поиск по номеру', 'Часть номера', 'Ни один документ не подходит. Очистите поиск или фильтры.'],
      ['kk', 'Нөмір бойынша іздеу', 'Нөмірдің бөлігі', 'Ешбір құжат сәйкес келмейді. Іздеу немесе сүзгілерді тазалаңыз.'],
    ] as const) {
      clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
      act(() => useUiLocaleStore.getState().setLocaleTransient(locale))
      const view = renderList()
      await screen.findByTestId('document-list')
      expect(screen.getByLabelText(label)).toBeInTheDocument()
      expect(screen.getByPlaceholderText(placeholder)).toBeInTheDocument()

      fireEvent.change(screen.getByLabelText(label), { target: { value: 'ZZ' } })
      await waitFor(() => expect(screen.getByText(empty)).toBeInTheDocument())
      view.unmount()
    }
  })
})
