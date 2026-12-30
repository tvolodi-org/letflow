// @vitest-environment jsdom
/** REQ-822 (K7b): the asset count sheet (web/src/modules/assets/counts/AssetCountWork.tsx and its panels) against a fake API. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import type { AccessState } from '@/auth/access/types'
import type { CountLine } from '../counts/assetCounts.api'
import { lineBody, sheetSigners } from '../counts/countSheetModel'
import { assetsMessages } from '../assetsMessages'
import { COUNTS, COUNT_MASTERS, FULL, LIST, READ_ONLY, order } from './assetCountsTestKit'
import { fakeMasters, rec, refusal, renderAssets } from './registerTestKit'

expect.extend(jestDomMatchers)
afterEach(() => cleanup())

const clientMock = vi.hoisted(() => ({ post: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn(), getBlob: vi.fn() }))
vi.mock('@/api/client', () => ({ client: clientMock }))
vi.mock('@/auth/AuthContext', () => ({ useAuth: () => ({ session: { tenant_id: 't1' } }) }))

const line = (n: number, over: Partial<CountLine> = {}): CountLine => ({
  line_no: n,
  kind: 'book',
  asset_id: `a${n}`,
  asset_kind: 'fixed',
  inventory_number: `FA-000${n}`,
  name: `Asset ${n}`,
  description: null,
  book_location_id: 'l1',
  book_material_responsible_id: 'e1',
  book_actual_user_id: null,
  book_quantity: '1',
  counted_quantity: null,
  observed_location_id: null,
  observed_material_responsible_id: null,
  observed_actual_user_id: null,
  condition: null,
  ...over,
})

interface Fake {
  status?: string
  lines?: CountLine[]
  scans?: (unknown | Promise<unknown>)[]
  fail?: Record<string, unknown>
  freeze?: boolean
  /** Pages of the entry log, the first first. */
  entries?: unknown[][]
}

function fake(f: Fake = {}) {
  const current = order({ status: f.status ?? 'counting', sheet_document_id: f.status === 'counted' ? 'sd1' : null, location_ids: ['l1'], freeze_locations: f.freeze ?? false })
  fakeMasters(clientMock, COUNT_MASTERS)
  const masters = clientMock.post.getMockImplementation()!
  clientMock.get.mockImplementation(async (path: string, params?: Record<string, string>) => {
    if (path === `${COUNTS}/c1/lines`) return { rows: f.lines ?? [line(1), line(2)], next_cursor: null }
    if (path === `${COUNTS}/c1/entries`) {
      const page = Number(params?.['cursor'] ?? 0)
      return { rows: f.entries?.[page] ?? [], next_cursor: page + 1 < (f.entries?.length ?? 0) ? String(page + 1) : null }
    }
    if (path === `${COUNTS}/c1`) return current
    if (path === COUNTS) return { rows: [current], next_cursor: null }
    return { rows: [], next_cursor: null }
  })
  const scans = [...(f.scans ?? [])]
  clientMock.post.mockImplementation(async (path: string, body?: Record<string, unknown>) => {
    if (path === '/api/v1/entities/query') return masters(path, body)
    const key = `POST ${path.replace(`${COUNTS}/c1`, '')}`
    if (f.fail && key in f.fail) throw f.fail[key]
    if (path.endsWith('/scan')) {
      const next = await scans.shift()
      if (next instanceof Error || (next as { status?: number } | undefined)?.status !== undefined) throw next
      return next
    }
    return current
  })
  clientMock.put.mockImplementation(async (path: string) => {
    const key = `PUT ${path.replace(`${COUNTS}/c1`, '')}`
    if (f.fail && key in f.fail) throw f.fail[key]
    return line(1)
  })
}

const answer = (outcome: string, text: string, n: number | null, extra: Record<string, unknown> = {}) => ({
  outcome,
  scanned_text: text,
  location_id: 'l1',
  location_code: null,
  location_name: null,
  line: n === null ? null : line(n),
  ...extra,
})

const scanPosts = () => clientMock.post.mock.calls.filter(([p]) => p === `${COUNTS}/c1/scan`).map(([, b]) => b)
const open = async (access = FULL) => {
  renderAssets(`${LIST}/c1`, access)
  await screen.findByTestId('count-facts')
}
const scanInput = () => screen.findByTestId<HTMLInputElement>('scan-input')

beforeEach(() => {
  clientMock.post.mockReset()
  clientMock.get.mockReset()
  clientMock.put.mockReset()
  clientMock.getBlob.mockReset()
  act(() => useUiLocaleStore.getState().setLocale('en'))
})

describe('count sheet: the scan field (criterion 1)', () => {
  it('sends on Enter, is emptied, keeps the focus and shows each of the four answers', async () => {
    fake({
      scans: [
        answer('location_set', 'ROOM', null, { location_name: 'Room 1' }),
        answer('counted', 'FA-0001', 1),
        answer('already_counted', 'FA-0001', 1),
        answer('surplus_added', 'FA-0009', 3),
      ],
    })
    await open()
    const input = await scanInput()
    expect(input).toHaveFocus()
    expect(screen.getByTestId('scan-place')).toHaveTextContent('No place scanned yet')
    const expected = [
      ['ROOM', 'Place set: Room 1. Scanned: ROOM'],
      ['FA-0001', 'Counted, line 1. Scanned: FA-0001'],
      ['FA-0001', 'Already counted, line 1. Scanned: FA-0001'],
      ['FA-0009', 'Added as a surplus, line 3. Scanned: FA-0009'],
    ] as const
    for (const [text, shown] of expected) {
      await userEvent.type(input, `${text}{Enter}`)
      expect(input).toHaveValue('')
      expect(input).toHaveFocus()
      await waitFor(() => expect(screen.getByTestId('scan-answer')).toHaveTextContent(shown))
    }
    expect(scanPosts()).toEqual([{ text: 'ROOM' }, { text: 'FA-0001' }, { text: 'FA-0001' }, { text: 'FA-0009' }])
    await waitFor(() => expect(screen.getByTestId('scan-place')).toHaveTextContent('Room 1'))
    expect(screen.getByTestId('count-line-1')).not.toHaveAttribute('data-marked')
  })

  it('empties the field after an unknown code and says the text; the marked line follows a counted scan', async () => {
    fake({ scans: [refusal(422, 'unknown_code'), answer('counted', 'FA-0002', 2)] })
    await open()
    const input = await scanInput()
    await userEvent.type(input, 'nonsense{Enter}')
    expect(input).toHaveValue('')
    await waitFor(() => expect(screen.getByTestId('scan-answer')).toHaveTextContent('Unknown code. Scanned: nonsense'))
    await userEvent.type(input, 'FA-0002{Enter}')
    await waitFor(() => expect(screen.getByTestId('count-line-2')).toHaveAttribute('data-marked', 'scanned'))
  })

  it('keeps a scan made while another is being sent and sends it next, in order', async () => {
    let release: (v: unknown) => void = () => {}
    fake({ scans: [new Promise((r) => (release = r)), answer('counted', 'B', 2)] })
    await open()
    const input = await scanInput()
    await userEvent.type(input, 'A{Enter}B{Enter}')
    expect(input).toHaveValue('')
    expect(scanPosts()).toEqual([{ text: 'A' }])
    release(answer('counted', 'A', 1))
    await waitFor(() => expect(scanPosts()).toEqual([{ text: 'A' }, { text: 'B' }]))
  })

  it('does not offer a repeat without an answer: warns, reloads the lines', async () => {
    fake({ scans: [new TypeError('network')] })
    await open()
    const before = clientMock.get.mock.calls.filter(([p]) => p === `${COUNTS}/c1/lines`).length
    await userEvent.type(await scanInput(), 'FA-0001{Enter}')
    await waitFor(() =>
      expect(screen.getByTestId('scan-answer')).toHaveTextContent('No answer. Check the line before you scan again. Scanned: FA-0001'),
    )
    expect(screen.queryByRole('button', { name: /again|retry/i })).not.toBeInTheDocument()
    expect(scanPosts()).toHaveLength(1)
    await waitFor(() => expect(clientMock.get.mock.calls.filter(([p]) => p === `${COUNTS}/c1/lines`).length).toBeGreaterThan(before))
  })

  it('speaks Russian when the interface does', async () => {
    fake({ scans: [refusal(422, 'location_not_set')] })
    act(() => useUiLocaleStore.getState().setLocale('ru'))
    await open()
    await userEvent.type(await scanInput(), 'FA-0001{Enter}')
    await waitFor(() => expect(screen.getByTestId('scan-answer')).toHaveTextContent('Сначала отсканируйте место. Отсканировано: FA-0001'))
  })
})

describe('count sheet: lines', () => {
  it('has three states (none pressed at the start) and sends the typed difference with Found', async () => {
    fake()
    await open()
    const card = await screen.findByTestId('count-line-1')
    expect(within(card).getByTestId('line-found-1')).toHaveAttribute('aria-pressed', 'false')
    expect(within(card).getByTestId('line-not-found-1')).toHaveAttribute('aria-pressed', 'false')
    await userEvent.click(within(card).getByTestId('line-differs-1'))
    await userEvent.selectOptions(within(card).getByLabelText('Condition'), 'damaged')
    expect(clientMock.put).not.toHaveBeenCalled()
    await userEvent.click(within(card).getByTestId('line-found-1'))
    await waitFor(() => expect(clientMock.put).toHaveBeenCalledWith(`${COUNTS}/c1/lines/1`, { found: true, condition: 'damaged' }))
  })

  it('a counted line saves a changed difference with all its values', async () => {
    fake({ lines: [line(1, { counted_quantity: '1', observed_location_id: 'l2' })] })
    await open()
    const card = await screen.findByTestId('count-line-1')
    expect(within(card).getByTestId('line-found-1')).toHaveAttribute('aria-pressed', 'true')
    await userEvent.click(within(card).getByTestId('line-differs-1'))
    await userEvent.selectOptions(within(card).getByLabelText('Condition'), 'in_use')
    await waitFor(() =>
      expect(clientMock.put).toHaveBeenCalledWith(`${COUNTS}/c1/lines/1`, { found: true, observed_location_id: 'l2', condition: 'in_use' }),
    )
  })

  it('a low-value line takes a whole number only', async () => {
    fake({ lines: [line(1, { asset_kind: 'low_value', book_quantity: '4' })] })
    await open()
    const input = await screen.findByTestId('line-quantity-1')
    await userEvent.type(input, '2.5{Enter}')
    expect(screen.getByText('Enter a whole number, 0 or more.')).toBeInTheDocument()
    expect(clientMock.put).not.toHaveBeenCalled()
    await userEvent.clear(input)
    await userEvent.type(input, '3{Enter}')
    await waitFor(() => expect(clientMock.put).toHaveBeenCalledWith(`${COUNTS}/c1/lines/1`, { counted_quantity: '3' }))
  })

  it('shows the server refusal of a line at the line', async () => {
    fake({ fail: { 'PUT /lines/1': refusal(422, 'not_commission_member') } })
    await open()
    await userEvent.click(await screen.findByTestId('line-found-1'))
    expect(await within(screen.getByTestId('count-line-1')).findByRole('alert')).toHaveTextContent('Only the commission chair and members')
  })

  it('has an empty state', async () => {
    fake({ lines: [] })
    await open()
    expect(await screen.findByText('No lines')).toBeInTheDocument()
  })

  it('has a load error of the lines with a retry', async () => {
    fake()
    const get = clientMock.get.getMockImplementation()!
    clientMock.get.mockImplementation(async (path: string) => {
      if (path === `${COUNTS}/c1/lines`) throw refusal(500)
      return get(path)
    })
    await open()
    const banner = await screen.findByRole('alert')
    const before = clientMock.get.mock.calls.length
    await userEvent.click(within(banner).getByRole('button', { name: 'Retry' }))
    await waitFor(() => expect(clientMock.get.mock.calls.length).toBeGreaterThan(before))
  })

  it('adds a found item without a card: description and quantity are required', async () => {
    fake()
    await open()
    await userEvent.click(await screen.findByTestId('found-show'))
    await userEvent.click(screen.getByTestId('found-add'))
    expect(screen.getByText('Choose an asset card or enter a description.')).toBeInTheDocument()
    await userEvent.type(screen.getByTestId('found-description'), 'Old chair')
    await userEvent.type(screen.getByTestId('found-quantity'), '2')
    await userEvent.click(screen.getByTestId('found-add'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(`${COUNTS}/c1/surplus-lines`, { description: 'Old chair', counted_quantity: '2' }),
    )
  })
})

const ME: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['AssetsRead', 'AssetsCountOrder', 'AssetsCountRecord'], user_id: 'u1' },
}
const placeScan = (n: number, place: string, who = 'u1') => ({
  entry_no: n,
  line_no: null,
  action: 'scan',
  method: 'scan',
  scanned_text: 'ROOM',
  scan_outcome: 'location_set',
  location_id: place,
  entered_by: who,
  entered_by_employee_id: null,
  entered_at: '2026-11-10T05:00:00Z',
})
/** Makes one read answer by `respond` instead of the fake. */
function override(path: string, respond: (params?: Record<string, string>) => Promise<unknown> | undefined) {
  const get = clientMock.get.getMockImplementation()!
  clientMock.get.mockImplementation(async (p: string, params?: Record<string, string>) => {
    if (p === path) {
      const mine = respond(params)
      if (mine !== undefined) return mine
    }
    return get(p, params)
  })
}

describe('count sheet: the current place after a reload', () => {
  it("shows the caller's last place of the log, not another person's", async () => {
    fake({ entries: [[placeScan(1, 'l2'), placeScan(2, 'l1', 'u2')]] })
    await open(ME)
    await waitFor(() => expect(screen.getByTestId('scan-place')).toHaveTextContent('Room 2'))
  })

  it('loads every page of the log before it tells the place', async () => {
    fake({ entries: [[placeScan(1, 'l1')], [placeScan(201, 'l2')]] })
    await open(ME)
    await waitFor(() => expect(screen.getByTestId('scan-place')).toHaveTextContent('Room 2'))
  })

  it.each([
    ['is still loading', () => new Promise(() => {})],
    ['failed to load', () => Promise.reject(refusal(500))],
  ])('does not claim that there is no place while the log %s', async (_, respond) => {
    fake()
    override(`${COUNTS}/c1/entries`, respond)
    await open(ME)
    await screen.findByTestId('count-line-1')
    expect(screen.queryByText('No place scanned yet')).not.toBeInTheDocument()
    expect(screen.queryByTestId('scan-place')).not.toBeInTheDocument()
  })

  it('does not claim that there is no place when a later page of the log fails', async () => {
    fake({ entries: [[], []] })
    override(`${COUNTS}/c1/entries`, (params) => (params?.['cursor'] ? Promise.reject(refusal(500)) : undefined))
    await open(ME)
    await screen.findByTestId('count-line-1')
    await waitFor(() => expect(clientMock.get.mock.calls.some(([, p]) => (p as Record<string, string>)?.['cursor'] === '1')).toBe(true))
    expect(screen.queryByTestId('scan-place')).not.toBeInTheDocument()
  })
})

describe('count sheet: a save in flight', () => {
  it('takes no other change of the line until it is answered', async () => {
    fake({ lines: [line(1, { counted_quantity: '1' })] })
    let release: (v: unknown) => void = () => {}
    clientMock.put.mockImplementation(() => new Promise((r) => (release = r)))
    await open()
    const card = await screen.findByTestId('count-line-1')
    await userEvent.click(within(card).getByTestId('line-differs-1'))
    await userEvent.selectOptions(within(card).getByLabelText('Condition'), 'damaged')
    const inputs = () => [...card.querySelectorAll('input, select')]
    expect(inputs().length).toBeGreaterThanOrEqual(4)
    for (const input of inputs()) expect(input).toBeDisabled()
    release(line(1))
    await waitFor(() => expect(within(card).getByLabelText('Condition')).toBeEnabled())
  })

  it('takes no other quantity until it is answered', async () => {
    fake({ lines: [line(1, { asset_kind: 'low_value', book_quantity: '4' })] })
    clientMock.put.mockImplementation(() => new Promise(() => {}))
    await open()
    const input = await screen.findByTestId('line-quantity-1')
    await userEvent.type(input, '3{Enter}')
    await waitFor(() => expect(input).toBeDisabled())
  })

  it.each(['line-found-1', 'line-not-found-1'])('gives the focus back to the scan field after %s', async (button) => {
    fake()
    await open()
    await userEvent.click(await screen.findByTestId(button))
    await waitFor(() => expect(screen.getByTestId('scan-input')).toHaveFocus())
  })
})

describe('count sheet: what a scan does to a line', () => {
  it('a scan that counts the line sends the values the person typed with it', async () => {
    fake({ lines: [line(1)] })
    let scanned = false
    const post = clientMock.post.getMockImplementation()!
    clientMock.post.mockImplementation(async (path: string, body?: Record<string, unknown>) => {
      const res = await post(path, body)
      if (path === `${COUNTS}/c1/scan`) scanned = true
      return res
    })
    override(`${COUNTS}/c1/lines`, () =>
      Promise.resolve({ rows: [line(1, scanned ? { counted_quantity: '1' } : {})], next_cursor: null }),
    )
    await open()
    const card = await screen.findByTestId('count-line-1')
    await userEvent.click(within(card).getByTestId('line-differs-1'))
    await userEvent.selectOptions(within(card).getByLabelText('Condition'), 'damaged')
    expect(clientMock.put).not.toHaveBeenCalled()
    await userEvent.type(await scanInput(), 'FA-0001{Enter}')
    await waitFor(() => expect(clientMock.put).toHaveBeenCalledWith(`${COUNTS}/c1/lines/1`, { found: true, condition: 'damaged' }))
  })

  it('does not call the place of the book a difference', async () => {
    fake({ lines: [line(1, { counted_quantity: '1', observed_location_id: 'l1' })] })
    await open()
    const card = await screen.findByTestId('count-line-1')
    expect(card.querySelector('.lf-btn-row .lf-hint')).toBeNull()
  })

  it('does not call the condition of the book a difference', async () => {
    fake({ lines: [line(1, { counted_quantity: '1', condition: 'in_use' })] })
    await open()
    const card = await screen.findByTestId('count-line-1')
    expect(card.querySelector('.lf-btn-row .lf-hint')).toBeNull()
  })

  it('calls a place that is not the place of the book a difference', async () => {
    fake({ lines: [line(1, { counted_quantity: '1', observed_location_id: 'l2' })] })
    await open()
    const card = await screen.findByTestId('count-line-1')
    expect(card.querySelector('.lf-btn-row .lf-hint')).toHaveTextContent('Room 2')
  })

  it('does not call the place of the book a difference in a read-only sheet', async () => {
    fake({ status: 'counted', lines: [line(1, { counted_quantity: '1', observed_location_id: 'l1' })] })
    await open()
    const card = await screen.findByTestId('count-line-1')
    expect(card).not.toHaveTextContent('Differs from the book')
  })

  it('a refused value does not stay on the line as if it were saved', async () => {
    fake({ lines: [line(1, { counted_quantity: '1' })], fail: { 'PUT /lines/1': refusal(422, 'employee_inactive') } })
    await open()
    const card = await screen.findByTestId('count-line-1')
    await userEvent.click(within(card).getByTestId('line-differs-1'))
    await userEvent.selectOptions(within(card).getByLabelText('Condition'), 'damaged')
    await waitFor(() => expect(within(card).getByRole('alert')).toBeInTheDocument())
    expect(within(card).getByLabelText('Condition')).toHaveValue('')
  })

  it('keeps the lines it has when a later page fails', async () => {
    fake({ lines: [line(1)] })
    override(`${COUNTS}/c1/lines`, (params) =>
      params?.['cursor'] ? Promise.reject(refusal(500)) : Promise.resolve({ rows: [line(1)], next_cursor: 'p2' }),
    )
    await open()
    await screen.findByTestId('count-line-1')
    await userEvent.click(screen.getByTestId('load-more'))
    await screen.findByRole('alert')
    expect(screen.getByTestId('count-line-1')).toBeInTheDocument()
  })
})

describe('count sheet: the focus after a save', () => {
  it('gives the focus back to the scan field after a quantity is sent with Enter', async () => {
    fake({ lines: [line(1, { asset_kind: 'low_value', book_quantity: '4' })] })
    await open()
    const input = await screen.findByTestId('line-quantity-1')
    await userEvent.type(input, '3{Enter}')
    await waitFor(() => expect(clientMock.put).toHaveBeenCalledWith(`${COUNTS}/c1/lines/1`, { counted_quantity: '3' }))
    await waitFor(() => expect(screen.getByTestId('scan-input')).toHaveFocus())
  })

  it('gives the focus back to the scan field after a differs value is saved', async () => {
    fake({ lines: [line(1, { counted_quantity: '1' })] })
    await open()
    const card = await screen.findByTestId('count-line-1')
    await userEvent.click(within(card).getByTestId('line-differs-1'))
    await userEvent.selectOptions(within(card).getByLabelText('Condition'), 'damaged')
    await waitFor(() => expect(screen.getByTestId('scan-input')).toHaveFocus())
  })
})

describe('count sheet: the found item', () => {
  it('says that there was no answer when the add is not answered', async () => {
    fake({ fail: { 'POST /surplus-lines': new TypeError('network') } })
    await open()
    await userEvent.click(await screen.findByTestId('found-show'))
    await userEvent.type(screen.getByTestId('found-description'), 'Old chair')
    await userEvent.type(screen.getByTestId('found-quantity'), '2')
    await userEvent.click(screen.getByTestId('found-add'))
    await waitFor(() => expect(screen.getByText('No answer. Check the lines before you add it again.')).toBeInTheDocument())
  })

  it('marks the place as optional when the found item has no card', async () => {
    fake()
    await open()
    await userEvent.click(await screen.findByTestId('found-show'))
    expect(screen.getByTestId('found-place').querySelector('.lf-label__opt')).not.toBeNull()
  })

  it('says that the asset card cannot be read when the card is gone', async () => {
    fake({ fail: { 'POST /surplus-lines': refusal(404) } })
    const post = clientMock.post.getMockImplementation()!
    clientMock.post.mockImplementation(async (path: string, body?: Record<string, unknown>) => {
      if (path === '/api/v1/entities/query' && body?.['entity_type'] === 'assets_card') {
        return { items: [rec('a9', 'assets_card', { inventory_number: 'FA-0009', name: 'Old chair', kind: 'intangible' })], next_cursor: null }
      }
      return post(path, body)
    })
    await open()
    await userEvent.click(await screen.findByTestId('found-show'))
    const input = screen.getByTestId('found-card-input')
    fireEvent.focus(input)
    fireEvent.change(input, { target: { value: 'FA-0009' } })
    await userEvent.click(await screen.findByTestId('found-card-option-a9'))
    await userEvent.click(screen.getByTestId('found-add'))
    await waitFor(() => expect(screen.getByText('The asset card cannot be read.')).toBeInTheDocument())
  })
})

describe('count sheet: the actions of each state', () => {
  it('ordered: opens after one question', async () => {
    fake({ status: 'ordered' })
    await open()
    await userEvent.click(await screen.findByTestId('count-open'))
    expect(clientMock.post.mock.calls.some(([p]) => p === `${COUNTS}/c1/open`)).toBe(false)
    await userEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Open the count' }))
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(`${COUNTS}/c1/open`))
  })

  it('ordered with a freeze: the question says that the places are frozen', async () => {
    fake({ status: 'ordered', freeze: true })
    await open()
    await userEvent.click(await screen.findByTestId('count-open'))
    expect(screen.getByRole('dialog')).toHaveTextContent(assetsMessages.en['assets.sheet.confirm.open.freeze']!)
  })

  it('counted: a page of lines that fails is not told as still loading', async () => {
    fake({ status: 'counted' })
    override(`${COUNTS}/c1/lines`, (params) =>
      params?.['cursor'] ? Promise.reject(refusal(500)) : Promise.resolve({ rows: [line(1)], next_cursor: 'p2' }),
    )
    await open()
    await screen.findByRole('alert')
    expect(screen.queryByText('Loading all lines to list who must sign.')).not.toBeInTheDocument()
    expect(screen.queryByTestId('count-sign')).not.toBeInTheDocument()
  })

  it('ordered: the refusal of the server is shown in words at the action', async () => {
    fake({ status: 'ordered', fail: { 'POST /open': refusal(422, 'not_chair') } })
    await open()
    await userEvent.click(await screen.findByTestId('count-open'))
    await userEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Open the count' }))
    expect(await within(screen.getByTestId('count-open-action')).findByRole('alert')).toHaveTextContent('Only the commission chair')
  })

  it('close with lines not counted says so and marks the first such line', async () => {
    fake({ lines: [line(1, { counted_quantity: '1' }), line(2)], fail: { 'POST /close': refusal(422, 'lines_not_counted') } })
    await open()
    await userEvent.click(await screen.findByTestId('count-close'))
    await userEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Close the count' }))
    expect(await within(screen.getByTestId('count-close-action')).findByRole('alert')).toHaveTextContent('Some lines are not counted yet.')
    await waitFor(() => expect(screen.getByTestId('count-line-2')).toHaveAttribute('data-marked', 'uncounted'))
    expect(screen.getByTestId('count-line-1')).not.toHaveAttribute('data-marked')
  })

  it('counted: lines read only, print, and the signatures of exactly the required people', async () => {
    fake({ status: 'counted', lines: [line(1, { counted_quantity: '1', observed_material_responsible_id: 'e2' })] })
    await open()
    expect(await screen.findByTestId('count-print')).toBeInTheDocument()
    expect(screen.queryByTestId('line-found-1')).not.toBeInTheDocument()
    expect(screen.queryByTestId('scan-input')).not.toBeInTheDocument()
    expect(screen.getByTestId('line-result-1')).toHaveTextContent('Found')
    const button = await screen.findByTestId('count-mark-signed')
    expect(button).toBeDisabled()
    expect(screen.getByText('Tick every person first.')).toBeInTheDocument()
    const ticks = within(screen.getByTestId('count-sign')).getAllByRole('checkbox')
    expect(ticks).toHaveLength(3) // chair e1, members e2 and e3; the responsible people are in the commission
    for (const tick of ticks) await userEvent.click(tick)
    await userEvent.click(button)
    await userEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Mark the sheet as signed' }))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(`${COUNTS}/c1/sheet-signatures`, { signer_employee_ids: ['e1', 'e2', 'e3'] }),
    )
  })

  it('counted: the print menu offers Inv-8 and the plain sheet, and reads the print route', async () => {
    fake({ status: 'counted' })
    clientMock.getBlob.mockResolvedValue({ blob: new Blob(['x']), contentDisposition: null })
    URL.createObjectURL = vi.fn(() => 'blob:x')
    URL.revokeObjectURL = vi.fn()
    await open()
    await userEvent.click(await screen.findByTestId('count-print'))
    expect(screen.getByTestId('count-print-inv8')).toHaveTextContent('Inv-8')
    await userEvent.click(screen.getByTestId('count-print-sheet'))
    await waitFor(() => expect(clientMock.getBlob).toHaveBeenCalledWith(`${COUNTS}/c1/print/sheet`, { lang: 'en' }))
  })

  it('without AssetsCountRecord the panels show no action', async () => {
    fake()
    await open(READ_ONLY)
    await screen.findByTestId('count-line-1')
    for (const id of ['scan-input', 'line-found-1', 'found-show', 'count-close']) expect(screen.queryByTestId(id)).not.toBeInTheDocument()
  })
})

describe('count sheet: after the one look at the screens', () => {
  it('folds the facts of the order while counting, and leaves them open otherwise', async () => {
    fake()
    await open()
    const fold = screen.getByTestId('count-facts-fold')
    expect(fold).not.toHaveAttribute('open')
    expect(within(fold).getByText('Order details')).toBeInTheDocument()
    cleanup()
    fake({ status: 'ordered' })
    await open()
    expect(screen.queryByTestId('count-facts-fold')).not.toBeInTheDocument()
  })

  it('shows the current place in normal text with the name in bold', async () => {
    fake({ scans: [answer('location_set', 'ROOM', null, { location_name: 'Room 1' })] })
    await open()
    await userEvent.type(await scanInput(), 'ROOM{Enter}')
    await waitFor(() => expect(screen.getByTestId('scan-place').querySelector('strong')).not.toBeNull())
    expect(screen.getByTestId('scan-place')).not.toHaveClass('lf-hint')
  })

  it('tells the progress from the loaded lines', async () => {
    fake({ lines: [line(1, { counted_quantity: '1' }), line(2, { counted_quantity: '0' }), line(3)] })
    await open()
    expect(await screen.findByTestId('count-progress')).toHaveTextContent('Counted 2 of 3')
  })

  it('marks the pressed answer with a check mark', async () => {
    fake({ lines: [line(1, { counted_quantity: '1' })] })
    await open()
    expect((await screen.findByTestId('line-found-1')).querySelector('svg')).not.toBeNull()
    expect(screen.getByTestId('line-not-found-1').querySelector('svg')).toBeNull()
  })

  it('a line not found has no "differs"; the typed values stay and come back with Found', async () => {
    fake({ lines: [line(1, { counted_quantity: '0', condition: 'damaged' })] })
    await open()
    const card = await screen.findByTestId('count-line-1')
    expect(within(card).queryByTestId('line-differs-1')).not.toBeInTheDocument()
    expect(card).not.toHaveTextContent('Damaged')
    await userEvent.click(within(card).getByTestId('line-found-1'))
    await waitFor(() => expect(clientMock.put).toHaveBeenCalledWith(`${COUNTS}/c1/lines/1`, { found: true, condition: 'damaged' }))
  })
})

describe('count sheet model', () => {
  it('sends every value of a line and leaves the empty ones out', () => {
    expect(lineBody({ found: true }, { location: 'l1', responsible: '', user: 'u', condition: '' })).toEqual({
      found: true,
      observed_location_id: 'l1',
      observed_actual_user_id: 'u',
    })
    expect(lineBody({ quantity: '0' }, { location: '', responsible: '', user: '', condition: '' })).toEqual({ counted_quantity: '0' })
  })

  it('lists chair, members and every other responsible person once', () => {
    const o = order({ chair_employee_id: 'c', member_employee_ids: ['m', 'c'] })
    const signers = sheetSigners(o, [
      line(1, { book_material_responsible_id: 'z', observed_material_responsible_id: 'a' }),
      line(2, { book_material_responsible_id: 'm', observed_material_responsible_id: 'z' }),
    ])
    expect(signers.map((s) => [s.id, s.role])).toEqual([['c', 'chair'], ['m', 'member'], ['a', 'responsible'], ['z', 'responsible']])
  })
})
