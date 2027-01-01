// @vitest-environment jsdom
/** L1–L11 — BP-STOCK-56 part 2: the low-stock screen (network mocked). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { fakeMasters, refusal, renderStock, withAtom, withPost } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const PATH = '/admin/stock/low-stock'
const URL = '/api/v1/modules/stock/minimums'
const BELOW = { id: 'm1', sku: 'i1', item_code: 'B-8', item_name: 'Bolt M8', location: 'l1', location_code: 'SH-A', location_name: 'Shelf A', minimum: '10', on_hand: '4', shortfall: '6', below: true, updated_at: '2026-12-01T05:00:00Z' }
const OK = { ...BELOW, id: 'm2', sku: 'i2', item_code: 'N-8', item_name: 'Nut M8', minimum: '2', on_hand: '9', shortfall: '0', below: false }

function serve(rows: unknown[]) {
  clientMock.get.mockImplementation(async (_p: string, params?: Record<string, string>) => ({
    rows: params?.['below'] ? rows.filter((r) => (r as { below: boolean }).below) : rows,
    cutoff_seq: 42,
    count: rows.length,
  }))
}
function minimumCalls() {
  return clientMock.get.mock.calls.filter(([p]) => p === URL).map(([, params]) => params as Record<string, string> | undefined)
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  fakeMasters(clientMock)
  serve([BELOW, OK])
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => cleanup())

describe('L1/L2 list and filter', () => {
  it('asks for below=true by default, shows code and name and the pill; filter off asks without it', async () => {
    renderStock(PATH, withPost)
    const table = await screen.findByRole('table')
    expect(await within(table).findByText('B-8 — Bolt M8')).toBeInTheDocument()
    expect(within(table).queryByText('N-8 — Nut M8')).toBeNull()
    expect(within(table).getByText('Below minimum')).toBeInTheDocument()
    expect(minimumCalls()[0]).toEqual({ below: 'true' })
    fireEvent.click(screen.getByLabelText('Below minimum only'))
    expect(await within(screen.getByRole('table')).findByText('N-8 — Nut M8')).toBeInTheDocument()
    expect(within(screen.getByRole('table')).getByText('OK')).toBeInTheDocument()
    expect(minimumCalls().some((p) => p === undefined)).toBe(true)
  })
})

describe('L3 set or replace', () => {
  it('Save of an open row sends the three keys and keeps the row selected', async () => {
    clientMock.put.mockResolvedValue({ ...BELOW, minimum: '7' })
    renderStock(PATH, withPost)
    fireEvent.click(await screen.findByText('B-8 — Bolt M8'))
    const input = await screen.findByLabelText('Minimum')
    fireEvent.change(input, { target: { value: '7' } })
    fireEvent.click(screen.getByRole('button', { name: 'Save' }))
    await waitFor(() => expect(clientMock.put).toHaveBeenCalledWith(URL, { sku: 'i1', location: 'l1', minimum: '7' }))
    expect(await screen.findByTestId('detail-header')).toBeInTheDocument()
  })
  it('L4 New minimum: item, place and a number; the new row is selected', async () => {
    clientMock.put.mockResolvedValue({ ...BELOW, id: 'm9' })
    renderStock(PATH, withPost)
    fireEvent.click(await screen.findByRole('button', { name: 'New minimum' }))
    const pick = async (label: string, text: string) => {
      const select = await screen.findByLabelText(label)
      await waitFor(() => expect(within(select).getByRole('option', { name: text })).toBeInTheDocument())
      fireEvent.change(select, { target: { value: (within(select).getByRole('option', { name: text }) as HTMLOptionElement).value } })
    }
    await pick('Item', 'Bolt M8')
    await pick('Storage place', 'Shelf A')
    fireEvent.change(screen.getByLabelText('Minimum'), { target: { value: '5' } })
    fireEvent.click(screen.getByRole('button', { name: 'Save' }))
    await waitFor(() => expect(clientMock.put).toHaveBeenCalledWith(URL, { sku: 'i1', location: 'l1', minimum: '5' }))
  })
})

describe('L5 delete', () => {
  it('asks first; confirm sends DELETE, cancel sends nothing', async () => {
    clientMock.delete.mockResolvedValue(undefined)
    renderStock(PATH, withPost)
    fireEvent.click(await screen.findByText('B-8 — Bolt M8'))
    fireEvent.click(await screen.findByRole('button', { name: 'Delete' }))
    fireEvent.click(await screen.findByRole('button', { name: 'Cancel' }))
    expect(clientMock.delete).not.toHaveBeenCalled()
    fireEvent.click(screen.getByRole('button', { name: 'Delete' }))
    const dialog = await screen.findByTestId('confirm-dialog')
    fireEvent.click(within(dialog).getByRole('button', { name: 'Delete' }))
    await waitFor(() => expect(clientMock.delete).toHaveBeenCalledWith(`${URL}/m1`))
  })
})

describe('L6 permission', () => {
  it('StockRead only: no New minimum, no Save or Delete', async () => {
    renderStock(PATH, withAtom)
    fireEvent.click(await screen.findByText('B-8 — Bolt M8'))
    await screen.findByTestId('detail-header')
    expect(screen.queryByRole('button', { name: 'New minimum' })).toBeNull()
    expect(screen.queryByRole('button', { name: 'Save' })).toBeNull()
    expect(screen.queryByRole('button', { name: 'Delete' })).toBeNull()
  })
  it('L7 the route refuses a user without StockRead', async () => {
    renderStock(PATH, { status: 'ready', info: { roles: [], platform_tenant: false, permissions: [] } })
    await waitFor(() => expect(screen.queryByText('Low stock')).toBeNull())
    expect(clientMock.get).not.toHaveBeenCalledWith(URL, expect.anything())
  })
})

describe('L8 empty states', () => {
  it('filter on and nothing below: message and Show all; filter off and none: No minimums', async () => {
    serve([])
    renderStock(PATH, withPost)
    expect(await screen.findByText('Nothing is below its minimum.')).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: 'Show all minimums' }))
    expect(await screen.findByText('No minimums are set yet.')).toBeInTheDocument()
    expect(minimumCalls().some((p) => p === undefined)).toBe(true)
  })
})

describe('L9 refusals', () => {
  it('a 404 on the list is the info banner, not a raw error, without Retry', async () => {
    clientMock.get.mockRejectedValue(refusal(404))
    renderStock(PATH, withPost)
    expect(await screen.findByText('Not found. The record may have been deleted, or the link is old.')).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'Retry' })).toBeNull()
  })
  it('a 404 on Save shows the form message', async () => {
    clientMock.put.mockRejectedValue(refusal(404))
    renderStock(PATH, withPost)
    fireEvent.click(await screen.findByText('B-8 — Bolt M8'))
    fireEvent.change(await screen.findByLabelText('Minimum'), { target: { value: '3' } })
    fireEvent.click(screen.getByRole('button', { name: 'Save' }))
    expect(await screen.findByText('Item or storage place not found. It may have been deleted, or the link is old.')).toBeInTheDocument()
  })
  it('L10 a 422 minimum_invalid shows next to the field; master_inactive in a banner; a bad number sends nothing', async () => {
    clientMock.put.mockRejectedValueOnce(refusal(422, 'minimum_invalid')).mockRejectedValueOnce(refusal(422, 'master_inactive'))
    renderStock(PATH, withPost)
    fireEvent.click(await screen.findByText('B-8 — Bolt M8'))
    const input = await screen.findByLabelText('Minimum')
    fireEvent.change(input, { target: { value: '-1' } })
    fireEvent.click(screen.getByRole('button', { name: 'Save' }))
    expect(await screen.findByText('Enter a number, zero or more, up to 6 decimals.')).toBeInTheDocument()
    expect(clientMock.put).not.toHaveBeenCalled()
    fireEvent.change(input, { target: { value: '3' } })
    fireEvent.click(screen.getByRole('button', { name: 'Save' }))
    expect(await screen.findByText('Enter a number, zero or more, up to 6 decimals.')).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: 'Save' }))
    expect(await screen.findByText('The item or the storage place is not active.')).toBeInTheDocument()
  })
})

describe('L11 states and language', () => {
  it('a 500 shows Retry that refetches', async () => {
    clientMock.get.mockRejectedValueOnce(refusal(500))
    renderStock(PATH, withPost)
    fireEvent.click(await screen.findByRole('button', { name: 'Retry' }))
    await waitFor(() => expect(minimumCalls().length).toBe(2))
  })
  it('the title follows the UI language', async () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderStock(PATH, withPost)
    expect(await screen.findByRole('heading', { name: 'Ниже минимума' })).toBeInTheDocument()
  })
})
