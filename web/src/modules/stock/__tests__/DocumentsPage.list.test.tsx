// @vitest-environment jsdom
/** C2 — GH 3769 / REQ-722: the stock document list (network mocked). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { stockMessages } from '../stockMessages'
import { DOC_KINDS } from '../documents/documentsModel'
import { DOCS, LIST, fakeMasters, queryBodies, refusal, renderStock, withAtom, withPost } from './stockTestKit'
import type { AccessState } from '@/auth/access/types'

/** T-3454: a caller that may create every kind (the inspection needs `StockInspect`, not `StockPost`). */
const withEveryKind: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['StockRead', 'StockPost', 'StockInspect'] },
}

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const ROW = { id: 'd1', kind: 'receipt', state: 'posted', number: 'RC-1', org_unit_id: 'u1', event_time: '2026-11-04T05:00:00Z' }
const DRAFT = { id: 'd2', kind: 'issue', state: 'draft', number: null, org_unit_id: 'u-gone', event_time: '2026-11-04T06:00:00Z' }

function listCalls(): Record<string, string>[] {
  return clientMock.get.mock.calls.filter(([p]) => p === DOCS).map(([, q]) => (q ?? {}) as Record<string, string>)
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  fakeMasters(clientMock)
  clientMock.get.mockResolvedValue({ next_cursor: null, rows: [ROW, DRAFT] })
})
afterEach(() => {
  cleanup()
  useUiLocaleStore.getState().reloadFromEnvironment()
})

describe('C2-a rows', () => {
  it('shows number, draft mark, kind, time in Asia/Almaty, org unit name and state word', async () => {
    renderStock(LIST)
    await screen.findByText('RC-1')
    expect(listCalls()).toEqual([{}])
    expect(screen.getByText('Nov 4, 2026 10:00')).toBeInTheDocument()
    await waitFor(() => expect(screen.getAllByTestId('document-row')[0]).toHaveTextContent('Main store'))
    expect(screen.getByText('u-gone')).toBeInTheDocument()
    expect(screen.getAllByText('Draft').length).toBeGreaterThan(0)
    expect(screen.getAllByText('Posted').length).toBeGreaterThan(0)
  })
})

describe('GH 4873 confirmed quick count in the list', () => {
  for (const lang of ['en', 'ru', 'kk'] as const) {
    it(`shows the state of a count equal to the book as a ${lang} label, not the raw word`, async () => {
      useUiLocaleStore.getState().setLocaleTransient(lang)
      clientMock.get.mockResolvedValue({
        next_cursor: null,
        rows: [{ id: 'q1', kind: 'quick_count', state: 'confirmed', number: 'QCT-0', org_unit_id: 'u1', event_time: '2026-11-04T05:00:00Z' }],
      })
      renderStock(LIST)
      await screen.findByText('QCT-0')
      const label = stockMessages[lang]['stock.doc.state.confirmed']
      expect(label).toBeTruthy()
      expect(screen.getByTestId('document-row')).toHaveTextContent(label!)
      expect(screen.getByTestId('document-row')).not.toHaveTextContent('confirmed')
    })
  }
})

describe('C2-b0 kinds (REQ-723)', () => {
  it('offers the six kinds and the new ones send only kind', async () => {
    renderStock(LIST)
    await screen.findByText('RC-1')
    const opts = within(screen.getByLabelText('Kind')).getAllByRole('option').map((o) => (o as HTMLOptionElement).value)
    expect(opts).toEqual(expect.arrayContaining(['receipt', 'issue', 'write_off', 'transfer', 'hand_over', 'return']))
    for (const k of ['transfer', 'hand_over', 'return']) {
      fireEvent.change(screen.getByLabelText('Kind'), { target: { value: k } })
      await waitFor(() => expect(listCalls().at(-1)).toEqual({ kind: k }))
    }
  })
})

describe('C2-b filters', () => {
  it('each filter sends only its own key and clearing removes it', async () => {
    renderStock(LIST)
    await screen.findByText('RC-1')
    await screen.findByRole('option', { name: 'Main store' })
    fireEvent.change(screen.getByLabelText('Kind'), { target: { value: 'write_off' } })
    await waitFor(() => expect(listCalls().at(-1)).toEqual({ kind: 'write_off' }))
    fireEvent.change(screen.getByLabelText('State'), { target: { value: 'issued' } })
    fireEvent.change(screen.getByLabelText('Org unit'), { target: { value: 'u1' } })
    await waitFor(() => expect(listCalls().at(-1)).toEqual({ kind: 'write_off', state: 'issued', org_unit_id: 'u1' }))
    fireEvent.change(screen.getByLabelText('Kind'), { target: { value: '' } })
    await waitFor(() => expect(listCalls().at(-1)).toEqual({ state: 'issued', org_unit_id: 'u1' }))
  })
})

/** The list pages in order; the preferences read of the workspace (T-1391) is answered apart so it takes none of them. */
function listPages(...pages: unknown[]) {
  const queue = [...pages]
  clientMock.get.mockImplementation(async (path: string) => (path === '/api/v1/me/preferences' ? {} : queue.shift()))
}

describe('C2-c paging', () => {
  it('Load more sends the cursor with the same filters, appends, and hides at the end', async () => {
    listPages({ next_cursor: 'c2', rows: [ROW] }, { next_cursor: null, rows: [{ ...DRAFT, id: 'd3', number: 'IS-2' }] })
    renderStock(LIST)
    await screen.findByText('RC-1')
    fireEvent.click(screen.getByTestId('load-more'))
    await screen.findByText('IS-2')
    expect(listCalls()).toEqual([{}, { cursor: 'c2' }])
    expect(screen.getByText('RC-1')).toBeInTheDocument()
    expect(screen.queryByTestId('load-more')).not.toBeInTheDocument()
  })
})

describe('C2-d names', () => {
  it('reads org unit names with record_id in the ids of each page, once per page', async () => {
    listPages({ next_cursor: 'c2', rows: [ROW, { ...ROW, id: 'dx', number: 'RC-9' }] }, { next_cursor: null, rows: [DRAFT] })
    renderStock(LIST)
    await screen.findByText('RC-9')
    fireEvent.click(screen.getByTestId('load-more'))
    await screen.findByText('u-gone')
    const ins = queryBodies(clientMock, 'org_unit').filter((b) => JSON.stringify(b).includes('"in"'))
    expect(ins.map((b) => b['filters'])).toEqual([
      [{ field: 'record_id', op: 'in', value: ['u1'] }],
      [{ field: 'record_id', op: 'in', value: ['u-gone'] }],
    ])
  })
})

describe('NM-S1 header New menu', () => {
  it('lists every kind in the header, none in the list pane, and the chosen kind opens its form', async () => {
    clientMock.get.mockResolvedValue({ next_cursor: null, rows: [ROW] })
    renderStock(LIST, withEveryKind)
    await screen.findAllByTestId('document-row')
    expect(within(screen.getByTestId('document-list')).queryByRole('button', { name: /New document/ })).toBeNull()
    fireEvent.click(within(screen.getByTestId('page-header-actions')).getByTestId('document-new'))
    const items = within(screen.getByRole('menu', { name: 'New document' })).getAllByRole('menuitem')
    expect(items).toHaveLength(DOC_KINDS.length)
    fireEvent.click(screen.getByRole('menuitem', { name: 'Transfer' }))
    const form = await screen.findByTestId('document-form')
    await waitFor(() => expect(within(form).getByLabelText('Kind')).toHaveValue('transfer'))
  })
})

describe('C2-e states', () => {
  it('empty state, error with retry, not found, and the New button by atom', async () => {
    clientMock.get.mockResolvedValue({ next_cursor: null, rows: [] })
    renderStock(LIST, withPost)
    expect(await screen.findByText('No stock documents found.')).toBeInTheDocument()
    expect(screen.getAllByRole('button', { name: 'New document' }).length).toBeGreaterThan(0)
    expect(within(screen.getByTestId('page-header-actions')).getByTestId('document-new')).toBeInTheDocument()
    cleanup()
    renderStock(LIST, withAtom)
    await screen.findByText('No stock documents found.')
    expect(screen.queryByRole('button', { name: 'New document' })).not.toBeInTheDocument()
    cleanup()
    clientMock.get.mockReset()
    clientMock.get.mockRejectedValueOnce(refusal(500))
    clientMock.get.mockResolvedValue({ next_cursor: null, rows: [ROW] })
    renderStock(LIST)
    fireEvent.click(await screen.findByRole('button', { name: 'Retry' }))
    await screen.findByText('RC-1')
    cleanup()
    clientMock.get.mockReset()
    clientMock.get.mockRejectedValue(refusal(404))
    renderStock(LIST)
    expect(await screen.findByText('This view is not available to you.')).toBeInTheDocument()
  })
})
