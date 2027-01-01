// @vitest-environment jsdom
/** T-1402: the Items screen on the lf-registry layout, through the module's route objects and RequirePermission
 *  (D-098: the real path, not the component alone). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { fakeServer, rec, renderLots, withAtom, withoutAtom } from '../../__tests__/catalogItemsTestKit'
import { catalogItemsMessages } from '../../catalogItemsMessages'
import type { AccessState } from '@/auth/access/types'
import { phoneMedia } from '@/test-utils/phoneLayout'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-items' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const UOM = '11111111-1111-4111-8111-111111111111'
const LOC = '22222222-2222-4222-8222-222222222222'
const OU = '33333333-3333-4333-8333-333333333333'
const LOT = '44444444-4444-4444-8444-444444444444'
const I1 = '55555555-5555-4555-8555-555555555551'
const I2 = '55555555-5555-4555-8555-555555555552'
const I3 = '55555555-5555-4555-8555-555555555553'

function data() {
  return {
    catalog_item: [
      rec(I1, 'catalog_item', { code: 'BOLT', name: 'Steel bolt', base_uom_id: UOM, kind: 'material', tracking_policy: 'lot', default_location_id: LOC }),
      rec(I2, 'catalog_item', { code: 'NUT', name: 'Hex nut', base_uom_id: UOM, kind: 'material' }),
      rec(I3, 'catalog_item', { code: 'OLD', name: 'Old part', base_uom_id: UOM, kind: 'material', active: false }),
    ],
    catalog_uom: [rec(UOM, 'catalog_uom', { code: 'PCS', name: 'Piece' })],
    location_node: [rec(LOC, 'location_node', { code: 'A-01', name: 'Aisle one' })],
    org_unit: [rec(OU, 'org_unit', { code: 'WH', name: 'Warehouse' })],
    catalog_lot: [rec(LOT, 'catalog_lot', { code: 'LOT-7' })],
  }
}

type Gets = { balances?: unknown; movements?: unknown; balancesError?: { status: number }; movementsError?: { status: number } }

function setup(gets: Gets = {}) {
  clientMock.post.mockReset()
  clientMock.get.mockReset()
  fakeServer(clientMock, data())
  clientMock.get.mockImplementation(async (path: string) => {
    if (path.endsWith('/balances')) {
      if (gets.balancesError) throw { status: gets.balancesError.status, message: 'x', code: 'x' }
      return gets.balances ?? { rows: [], next_cursor: null }
    }
    if (gets.movementsError) throw { status: gets.movementsError.status, message: 'x', code: 'x' }
    return gets.movements ?? { rows: [], next_cursor: null }
  })
}

const BAL = {
  rows: [{ sku: I1, location: LOC, org_unit: OU, lot: LOT, unit_ref: UOM, quantity: '12' }],
  next_cursor: null,
}
const MOV = {
  rows: [{ entry_id: 'e1', posting_seq: 5, cause: 'count_difference', document_type: 'stock_count', event_time: '2026-10-29T10:15:00Z' }],
  next_cursor: null,
}

const noUuid = (el: HTMLElement) => expect(el.textContent ?? '').not.toMatch(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i)

beforeEach(() => setup())
afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
})

const ITEMS = '/admin/catalog/items'
const row = async (code: string) => (await screen.findByText(code, { selector: 'td' })).closest('tr') as HTMLElement

describe('A1 layout and columns', () => {
  it('renders the split registry with the list before the details and the five columns', async () => {
    renderLots(ITEMS)
    await row('BOLT')
    const reg = screen.getByTestId('registry')
    expect(reg).toHaveClass('lf-reg')
    expect(reg).toHaveAttribute('data-layout', 'split')
    const kids = Array.from(reg.children)
    expect(kids[0]).toHaveClass('lf-reg__list')
    expect(kids[1]).toHaveClass('lf-reg__details')
    const heads = screen.getAllByRole('columnheader').map((h) => h.textContent)
    expect(heads).toEqual(['Code', 'Title', 'Unit', 'Tracking', 'Status'])
    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('Items')
  })

  it('a unit shows its code only and an absent policy shows None; retired items are hidden', async () => {
    renderLots(ITEMS)
    const r = await row('NUT')
    await waitFor(() => expect(r).toHaveTextContent('PCS'))
    expect(r).toHaveTextContent('None')
    expect(screen.queryByText('OLD', { selector: 'td' })).not.toBeInTheDocument()
    noUuid(screen.getByTestId('data-table'))
  })
})

describe('A2 selection and back', () => {
  it('opening a row opens the details with a back button; back and Escape close it', async () => {
    renderLots(ITEMS)
    fireEvent.click(await row('BOLT'))
    expect(screen.getByTestId('registry')).toHaveAttribute('data-detail', 'open')
    expect(await screen.findByRole('heading', { level: 2, name: /BOLT/ })).toBeInTheDocument()
    await waitFor(() => expect(screen.getByText('BOLT', { selector: 'td' }).closest('tr')).toHaveClass('is-selected'))
    fireEvent.click(screen.getByTestId('list-detail-back'))
    expect(screen.getByTestId('registry')).toHaveAttribute('data-detail', 'closed')
    fireEvent.click(await row('BOLT'))
    fireEvent.keyDown(await row('BOLT'), { key: 'Escape' })
    expect(screen.getByTestId('registry')).toHaveAttribute('data-detail', 'closed')
  })

  it('the selected item is read from the URL; an unknown id shows not found', async () => {
    renderLots(`${ITEMS}?item=${I2}`)
    expect(await screen.findByRole('heading', { level: 2, name: /NUT/ })).toBeInTheDocument()
    cleanup()
    renderLots(`${ITEMS}?item=99999999-9999-4999-8999-999999999999`)
    expect(await screen.findByText(catalogItemsMessages.en['catalog_items.items.notFound.title'])).toBeInTheDocument()
  })
})

describe('G3 usual place on the card', () => {
  it('shows the usual place as code and name, never the id; an item without one shows a dash', async () => {
    renderLots(`${ITEMS}?item=${I1}`)
    const label = await screen.findByText('Usual storage place')
    const dd = label.closest('div')?.querySelector('dd') as HTMLElement
    await waitFor(() => expect(dd).toHaveTextContent('A-01'))
    expect(dd).toHaveTextContent('Aisle one')
    noUuid(dd)
    cleanup()
    renderLots(`${ITEMS}?item=${I2}`)
    const dd2 = (await screen.findByText('Usual storage place')).closest('div')?.querySelector('dd') as HTMLElement
    expect(dd2).toHaveTextContent('—')
  })

  it('has the label in ru and kk', () => {
    for (const lang of ['ru', 'kk'] as const) {
      expect(catalogItemsMessages[lang]['catalog_items.items.field.defaultLocation']).toBeTruthy()
      expect(catalogItemsMessages[lang]['catalog_items.items.field.defaultLocation']).not.toBe(
        catalogItemsMessages.en['catalog_items.items.field.defaultLocation'],
      )
    }
  })
})

describe('A3 search, filter, retired, sort', () => {
  it('search narrows, no match offers Clear filters', async () => {
    renderLots(ITEMS)
    await row('BOLT')
    fireEvent.change(screen.getByTestId('items-search'), { target: { value: 'hex' } })
    expect(screen.queryByText('BOLT', { selector: 'td' })).not.toBeInTheDocument()
    await row('NUT')
    fireEvent.change(screen.getByTestId('items-search'), { target: { value: 'zzz' } })
    expect(await screen.findByTestId('datatable-empty-state')).toBeInTheDocument()
    fireEvent.click(screen.getByTestId('items-clear-empty'))
    await row('BOLT')
  })

  it('the tracking filter shows a chip; Show retired adds the retired row; sort flips', async () => {
    renderLots(ITEMS)
    await row('BOLT')
    fireEvent.change(screen.getByLabelText('Tracking'), { target: { value: 'lot' } })
    expect(screen.queryByText('NUT', { selector: 'td' })).not.toBeInTheDocument()
    expect(screen.getByText('Tracking: Lot')).toBeInTheDocument()
    // the chip is the shared one of the FilterBar: its remove button names the filter it removes
    const chip = screen.getByTestId('filter-bar-chip')
    const remove = within(chip).getByRole('button')
    expect(remove.getAttribute('aria-label')).toContain('Tracking: Lot')
    fireEvent.click(remove)
    await row('NUT')
    fireEvent.click(screen.getByLabelText('Show retired'))
    const retired = await row('OLD')
    expect(retired).toHaveClass('is-retired')
    expect(retired).toHaveTextContent('Retired')
    fireEvent.click(within(screen.getByTestId('datatable-header-code')).getByRole('button'))
    const codes = () => screen.getAllByTestId('datatable-row').map((r) => r.querySelector('td')?.textContent)
    await waitFor(() => expect(codes()).toEqual(['OLD', 'NUT', 'BOLT']))
  })
})

describe('T-4812 the shared pieces of the list', () => {
  it('the tools of the list are the shared FilterBar and its clear link empties the filters', async () => {
    renderLots(ITEMS)
    await row('BOLT')
    expect(screen.getByTestId('filter-bar')).toBeInTheDocument()
    expect(screen.getByTestId('items-search')).toBeInTheDocument()
    fireEvent.change(screen.getByLabelText('Tracking'), { target: { value: 'lot' } })
    expect(await screen.findByTestId('filter-bar-chip')).toHaveTextContent('Tracking: Lot')
    fireEvent.click(screen.getByTestId('filter-bar-clear'))
    await row('NUT')
    expect(screen.queryByTestId('filter-bar-chip')).not.toBeInTheDocument()
  })
})

describe('A4/A6 details: references, Related, History', () => {
  it('shows code and title references, stock by location and movements without any id', async () => {
    setup({ balances: BAL, movements: MOV })
    renderLots(`${ITEMS}?item=${I1}`)
    const related = await screen.findByTestId('registry-related')
    expect(related).toHaveTextContent('A-01 - Aisle one')
    expect(related).toHaveTextContent('WH - Warehouse')
    expect(related).toHaveTextContent('LOT-7')
    expect(related).toHaveTextContent('12 PCS')
    const hist = await screen.findByTestId('registry-history')
    expect(hist).toHaveTextContent('Count adjustment')
    expect(hist).toHaveTextContent('2026-10-29 15:15')
    const overview = screen.getByTestId('registry-section-overview')
    await waitFor(() => expect(overview).toHaveTextContent('PCS'))
    expect(overview).toHaveTextContent('Lot')
    noUuid(screen.getByTestId('item-details'))
    const calls = clientMock.get.mock.calls.map(([p, q]) => [p, q])
    expect(calls).toContainEqual(['/api/v1/modules/stock/balances', { sku: I1, limit: '200' }])
    expect(calls).toContainEqual(['/api/v1/modules/stock/movements', { sku: I1, limit: '20' }])
  })

  it('shows the date as DD-MM-YYYY in Russian', async () => {
    vi.stubGlobal('navigator', { ...navigator, languages: ['ru'], language: 'ru' })
    setup({ balances: BAL, movements: MOV })
    renderLots(`${ITEMS}?item=${I1}`)
    expect(await screen.findByTestId('registry-history')).toHaveTextContent('29-10-2026 15:15')
  })

  it('History shows the translated document type in Russian, raw for an unknown one', async () => {
    vi.stubGlobal('navigator', { ...navigator, languages: ['ru'], language: 'ru' })
    const rows = [
      { entry_id: 'e1', posting_seq: 5, cause: 'receipt', document_type: 'stock_receipt', event_time: '2026-10-29T10:15:00Z' },
      { entry_id: 'e2', posting_seq: 6, cause: 'receipt', document_type: 'weird_type', event_time: '2026-10-29T10:16:00Z' },
    ]
    setup({ balances: BAL, movements: { rows, next_cursor: null } })
    renderLots(`${ITEMS}?item=${I1}`)
    const hist = await screen.findByTestId('registry-history')
    expect(hist).toHaveTextContent('Приход')
    expect(hist).not.toHaveTextContent('stock_receipt')
    expect(hist).toHaveTextContent('weird_type')
  })

  it('H1-H3 History shows the cause once, the type only when it differs, then the number', async () => {
    const rows = [
      { entry_id: 'e1', posting_seq: 5, cause: 'receipt', document_type: 'stock_receipt', document_number: 'RCP-2026-000003', event_time: '2026-10-29T10:15:00Z' },
      { entry_id: 'e2', posting_seq: 6, cause: 'count_difference', document_type: 'stock_count', document_number: 'CNT-9', event_time: '2026-10-29T10:16:00Z' },
      { entry_id: 'e3', posting_seq: 7, cause: 'receipt', document_type: 'stock_receipt', event_time: '2026-10-29T10:17:00Z' },
    ]
    setup({ balances: BAL, movements: { rows, next_cursor: null } })
    renderLots(`${ITEMS}?item=${I1}`)
    const hist = await screen.findByTestId('registry-history')
    const text = hist.textContent ?? ''
    expect(text).toContain('Receipt · RCP-2026-000003')
    expect(text).not.toMatch(/Receipt · Receipt/)
    expect(text).toMatch(/Receipt(?! ·)/)
    expect(text).toMatch(/· CNT-9/)
  })

  it('empty stock and history show their lines; a 403 shows the no-permission line', async () => {
    renderLots(`${ITEMS}?item=${I1}`)
    expect(await screen.findByTestId('registry-related-empty')).toBeInTheDocument()
    expect(await screen.findByTestId('registry-history-empty')).toBeInTheDocument()
    cleanup()
    setup({ balancesError: { status: 403 } })
    renderLots(`${ITEMS}?item=${I1}`)
    expect(await screen.findByTestId('registry-related-noperm')).toBeInTheDocument()
  })

  it('a 400 on the movements shows the history error line, not the empty line', async () => {
    setup({ movementsError: { status: 400 } })
    renderLots(`${ITEMS}?item=${I1}`)
    expect(await screen.findByTestId('registry-history-error')).toBeInTheDocument()
    expect(screen.queryByTestId('registry-history-empty')).not.toBeInTheDocument()
  })

  it('the Unit cell is mono so a code never wraps', async () => {
    renderLots(ITEMS)
    const tr = await row('BOLT')
    const unit = Array.from(tr.querySelectorAll('td')).find((td) => td.textContent === 'PCS')
    expect(unit).toHaveClass('mono')
  })

  it('a 500 on the balances shows a section error, not a crash', async () => {
    setup({ balancesError: { status: 500 } })
    renderLots(`${ITEMS}?item=${I1}`)
    expect(await screen.findByTestId('registry-related-error')).toBeInTheDocument()
  })

  it('notes that more rows exist when the balances page has a next cursor', async () => {
    setup({ balances: { ...BAL, next_cursor: 'c2' } })
    renderLots(`${ITEMS}?item=${I1}`)
    expect(await screen.findByTestId('registry-related-more')).toBeInTheDocument()
  })
})

describe('A5 view only, no modal', () => {
  it('the head has no Edit or Retire button and says why; nothing is a dialog', async () => {
    renderLots(`${ITEMS}?item=${I1}`)
    const head = await screen.findByTestId('detail-header')
    expect(within(head).queryByRole('button', { name: /edit|retire/i })).not.toBeInTheDocument()
    expect(screen.getByTestId('registry-reason')).toHaveTextContent('cannot be edited here')
    expect(screen.queryByRole('dialog')).not.toBeInTheDocument()
    expect(screen.getByTestId('registry-import-link')).toHaveAttribute('href', '/admin/import')
  })
})

describe('A7 states', () => {
  it('shows the empty state, the load error with Retry, and the loading skeleton', async () => {
    clientMock.post.mockReset()
    fakeServer(clientMock, {})
    renderLots(ITEMS)
    expect(await screen.findByTestId('datatable-empty-state')).toBeInTheDocument()
    cleanup()
    clientMock.post.mockReset()
    clientMock.post.mockRejectedValue({ status: 500, message: 'x', code: 'x' })
    renderLots(ITEMS)
    expect(screen.getAllByTestId('datatable-skeleton-row').length).toBeGreaterThan(0)
    expect(await screen.findByTestId('datatable-error')).toBeInTheDocument()
    clientMock.post.mockReset()
    fakeServer(clientMock, data())
    fireEvent.click(screen.getByTestId('datatable-retry'))
    await row('BOLT')
  })

  it('pages a long list by 25 with the shared pager', async () => {
    clientMock.post.mockReset()
    const many = Array.from({ length: 30 }, (_, i) => rec(`id-${i}`, 'catalog_item', { code: `C${String(i).padStart(2, '0')}`, name: `Item ${i}` }))
    fakeServer(clientMock, { catalog_item: many })
    renderLots(ITEMS)
    await row('C00')
    expect(screen.getAllByTestId('datatable-row')).toHaveLength(25)
    expect(screen.getByTestId('pagination-controls')).toBeInTheDocument()
    expect(screen.getByTestId('pagination-summary')).toHaveTextContent('1-25 of 30')
    fireEvent.click(within(screen.getByTestId('pagination-next')).getByRole('button'))
    await row('C29')
    expect(screen.getAllByTestId('datatable-row')).toHaveLength(5)
  })
})

describe('T-4812 the column resize of the list (the shared hook on the ListDetail path)', () => {
  /** jsdom has no layout: the table and its headers have to report a size, or the shared hook finds no column. */
  function withLayout(table: HTMLTableElement) {
    const rect = (width: number) =>
      ({ width, left: 0, right: width, top: 0, bottom: 40, height: 40, x: 0, y: 0, toJSON: () => ({}) }) as DOMRect
    table.getBoundingClientRect = () => rect(1000)
    table.querySelectorAll('th').forEach((th) => {
      th.getClientRects = () => [{}] as unknown as DOMRectList
      th.getBoundingClientRect = () => rect(100)
    })
    const host = table.closest('.lf-reg') as HTMLElement
    Object.defineProperty(host, 'clientWidth', { value: 1200, configurable: true })
  }

  it('the headers carry their column key and a wide host resizes the columns', async () => {
    renderLots(ITEMS)
    await row('BOLT')
    const table = screen.getByTestId('data-table').querySelector('table') as HTMLTableElement
    expect(screen.getAllByRole('columnheader').map((h) => h.getAttribute('data-col'))).toEqual([
      'code', 'name', 'unit', 'tracking', 'status',
    ])
    withLayout(table)
    // the hook re-attaches after every render of the table
    fireEvent.click(screen.getByLabelText('Show retired'))
    await waitFor(() => expect(table).toHaveClass('lf-colresize'))
    expect(table.querySelectorAll('.lf-colhandle').length).toBe(4)
    // the last column is the flexible one, the others carry their width
    expect((table.querySelector('th[data-col=code]') as HTMLElement).style.width).toBe('24%')
    expect((table.querySelector('th[data-col=status]') as HTMLElement).style.width).toBe('')
  })

  it('the unit column is wide enough for its longest label and its header wraps when it is not', async () => {
    renderLots(ITEMS)
    await row('BOLT')
    const table = screen.getByTestId('data-table').querySelector('table') as HTMLTableElement
    // the header of a column that is narrower than its label wraps instead of being cut
    expect(table).toHaveClass('lf-table--wraphead')
    withLayout(table)
    fireEvent.click(screen.getByLabelText('Show retired'))
    await waitFor(() => expect(table).toHaveClass('lf-colresize'))
    // 'Ед. изм.' and 'Бірлік' fit the unit column (17 % of the list), and it cannot be dragged narrower
    expect((table.querySelector('th[data-col=unit]') as HTMLElement).style.width).toBe('17%')
    expect((table.querySelector('th[data-col=name]') as HTMLElement).style.width).toBe('22%')
  })

  it('the reset layout button is on the page and it forgets the stored widths of the screen', async () => {
    // the stored width of the screen (the local copy of the layout of an anonymous reader)
    localStorage.setItem(
      'lf.prefs.ui.layout.v1.anon',
      JSON.stringify({ v: 1, screens: { 'stock.registry.items': { cols: { list: { code: 25 } } } } }),
    )
    const { resetDefaultLayoutStore } = await import('@/hooks/useLayoutPrefs')
    resetDefaultLayoutStore()
    renderLots(ITEMS)
    await row('BOLT')
    const table = screen.getByTestId('data-table').querySelector('table') as HTMLTableElement
    withLayout(table)
    // the hook re-attaches after every render of the table
    fireEvent.click(screen.getByLabelText('Show retired'))
    await waitFor(() => expect(table).toHaveClass('lf-colresize'))
    const code = () => table.querySelector('th[data-col=code]') as HTMLElement
    // the remembered width is the one that is painted
    await waitFor(() => expect(code().style.width).toBe('25%'))
    fireEvent.click(screen.getByTestId('reset-layout'))
    // the width of the screen is forgotten: the default of the column is back
    await waitFor(() => expect(code().style.width).toBe('24%'))
    localStorage.removeItem('lf.prefs.ui.layout.v1.anon')
    resetDefaultLayoutStore()
  })
})

describe('T-4812 the pieces of the screen that the review round named', () => {
  it('the name cell is cut with an ellipsis and keeps the full name in its tooltip', async () => {
    renderLots(ITEMS)
    const r = await row('BOLT')
    const name = within(r).getByText('Steel bolt')
    expect(name).toHaveClass('lf-reg__title')
    expect(name).toHaveAttribute('title', 'Steel bolt')
  })

  it('the tab list of the RECORD is named after the record, not after the list of rows', async () => {
    renderLots(`${ITEMS}?item=${I1}`)
    await screen.findByRole('heading', { level: 2, name: /BOLT/ })
    const tabs = screen.getByRole('tablist')
    expect(tabs).toHaveAttribute('aria-label', catalogItemsMessages.en['catalog_items.items.tabs'])
    expect(tabs).not.toHaveAttribute('aria-label', catalogItemsMessages.en['catalog_items.items.listTitle'])
  })

  it('the load error reads as one sentence (no double stop)', async () => {
    clientMock.post.mockReset()
    clientMock.post.mockRejectedValue({ status: 500, message: 'x', code: 'x' })
    renderLots(ITEMS)
    const banner = await screen.findByTestId('datatable-error')
    expect(banner).toHaveTextContent('The items could not be loaded. Check the connection and try again.')
    expect(banner.textContent).not.toContain('..')
  })

  it('the record pane shows a skeleton of the record (the head and the field rows) while it loads', async () => {
    clientMock.post.mockReset()
    clientMock.post.mockImplementation(() => new Promise(() => {}))
    renderLots(`${ITEMS}?item=${I1}`)
    const skeleton = await screen.findByTestId('registry-details-loading')
    expect(skeleton).toHaveAttribute('aria-busy', 'true')
    expect(skeleton.querySelector('.lf-reg__sechead')).toBeInTheDocument()
    expect(skeleton.querySelector('.lf-reg__skel--fields')?.querySelectorAll('.lf-skel').length).toBe(12)
  })

  it('the Show retired control sits in a plain row: the toolbar has one end of its own', async () => {
    renderLots(ITEMS)
    await row('BOLT')
    // with an active filter the FilterBar renders its own end (the chip and the clear link)
    fireEvent.change(screen.getByLabelText('Tracking'), { target: { value: 'lot' } })
    await screen.findByTestId('filter-bar-chip')
    const bar = screen.getByTestId('filter-bar')
    expect(bar.querySelectorAll('.lf-toolbar__end')).toHaveLength(1)
    expect(screen.getByTestId('items-show-retired').closest('.lf-toolbar__end')).toBeNull()
    expect(screen.getByTestId('items-show-retired').closest('.lf-btn-row')).toBeInTheDocument()
  })
})

describe('A9 languages', () => {
  for (const locale of ['ru', 'kk'] as const) {
    it(`renders the title in ${locale}`, async () => {
      vi.stubGlobal('navigator', { ...navigator, languages: [locale], language: locale })
      renderLots(ITEMS)
      expect(await screen.findByRole('heading', { level: 1 })).toHaveTextContent(catalogItemsMessages[locale]['catalog_items.items.title'])
      expect((await screen.findAllByRole('columnheader'))[0]).toHaveTextContent(catalogItemsMessages[locale]['catalog_items.items.col.code'])
    })
  }
})

describe('A10 permission through the real route', () => {
  it('StockRead granted shows the screen; missing shows the forbidden page and sends no query', async () => {
    renderLots(ITEMS, withAtom)
    await row('BOLT')
    cleanup()
    clientMock.post.mockClear()
    const noStock: AccessState = { status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['CatalogLotsWrite'] } }
    renderLots(ITEMS, noStock)
    expect(await screen.findByText(/do not have access/i)).toBeInTheDocument()
    renderLots(ITEMS, withoutAtom)
    expect(clientMock.post).not.toHaveBeenCalledWith('/api/v1/entities/query', expect.anything())
  })
})

describe('T-5124 the Items screen links to the import', () => {
  /** A person who may load the catalog from a file (the wide import grant of the server). */
  const withImport: AccessState = {
    status: 'ready',
    info: { roles: [], platform_tenant: false, permissions: ['CatalogLotsWrite', 'StockRead', 'EntitiesRecordsImportAnyType'] },
  }
  /** The same person without the grant: the screen, but no way into the import. */
  const withoutImport: AccessState = {
    status: 'ready',
    info: { roles: [], platform_tenant: false, permissions: ['CatalogLotsWrite', 'StockRead'] },
  }

  it('the header links to /admin/import for a holder of the import permission', async () => {
    renderLots(ITEMS, withImport)
    await row('BOLT')
    const link = screen.getByTestId('items-import-link')
    expect(link).toHaveAttribute('href', '/admin/import')
    expect(link).toHaveTextContent('Import items from a file')
  })

  it('a role without the import permission sees no link', async () => {
    renderLots(ITEMS, withoutImport)
    await row('BOLT')
    expect(screen.queryByTestId('items-import-link')).not.toBeInTheDocument()
  })

  it('the empty list shows the link as its action and the new text', async () => {
    clientMock.post.mockReset()
    fakeServer(clientMock, {})
    renderLots(ITEMS, withImport)
    const empty = await screen.findByTestId('datatable-empty-state')
    expect(empty).toHaveTextContent('Items are loaded from an Excel or CSV file. Open the import, choose Items, upload the file.')
    const link = within(empty).getByTestId('items-empty-import-link')
    expect(link).toHaveAttribute('href', '/admin/import')
    expect(link).toHaveTextContent('Import items from a file')
  })

  it('the filtered empty list is unchanged', async () => {
    renderLots(ITEMS, withImport)
    await row('BOLT')
    fireEvent.change(screen.getByTestId('items-search'), { target: { value: 'zzz' } })
    const empty = await screen.findByTestId('datatable-empty-state')
    expect(empty).toHaveTextContent('Change the search text or the filters.')
    expect(within(empty).queryByTestId('items-empty-import-link')).not.toBeInTheDocument()
  })

  it('the label is in Russian and in Kazakh', () => {
    expect(catalogItemsMessages.ru['catalog_items.items.importAction']).toBe('Загрузить товары из файла')
    expect(catalogItemsMessages.kk['catalog_items.items.importAction']).toBe('Тауарларды файлдан жүктеу')
    expect(catalogItemsMessages.ru['catalog_items.items.empty.text']).toContain('Excel')
    expect(catalogItemsMessages.kk['catalog_items.items.empty.text']).toContain('Excel')
  })

  it('the screen has no Create button', async () => {
    renderLots(ITEMS, withImport)
    await row('BOLT')
    expect(screen.queryByRole('button', { name: /create|new|добав|жаса/i })).not.toBeInTheDocument()
    expect(screen.queryByRole('link', { name: /create|new|добав|жаса/i })).not.toBeInTheDocument()
  })
})

describe('T-5537 the search of the bar on a phone', () => {
  it('stands on the page without opening "Filters"', async () => {
    vi.stubGlobal('matchMedia', phoneMedia())
    try {
      renderLots(ITEMS)
      await screen.findByTestId('items-search')
      expect(screen.getByTestId('filter-bar-search')).toContainElement(screen.getByTestId('items-search'))
      // the button of the filters is there, the sheet is not open: the search is not behind it
      expect(screen.getByTestId('filter-bar-filters')).toBeInTheDocument()
      expect(screen.queryByTestId('filter-bar-sheet')).toBeNull()
      expect(screen.queryByTestId('items-show-retired')).toBeNull()
    } finally {
      vi.unstubAllGlobals()
    }
  })
})
