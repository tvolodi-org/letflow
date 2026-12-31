// @vitest-environment jsdom
/** REQ-775 AC4: a save refused at a far line of a long stock document brings that line into view and gives it the focus.
 *  The rows of the lines editor are virtual (only the window is mounted), so a refusal at line 735 of a 1000-line
 *  document would otherwise be marked far below the first screen of the list, out of sight. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { DocumentForm } from '../documents/DocumentForm'
import type { StockDocument } from '../documents/documents.api'
import { StockIntlProvider } from '../StockIntlProvider'
import { stockMessages } from '../stockMessages'
import { fakeMasters, refusal, stockDoc, withPost } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const LINE_COUNT = 1000
const REFUSED_LINE = 735

/** A draft of 1000 lines; the refusal names line 735, far below the first window of the virtual rows. */
function longDraft(): Record<string, unknown> {
  return stockDoc({
    kind: 'receipt',
    lines: Array.from({ length: LINE_COUNT }, (_, i) => ({
      line_id: `x${i + 1}`,
      line_no: i + 1,
      catalog_item_id: 'i1',
      catalog_uom_id: 'm1',
      catalog_lot_id: null,
      quantity: '1',
      unit_price: '1',
      line_value: '1',
    })),
  })
}

/** The row of the line the grid numbers `no` (the number of a line is 1-based). */
function rowOfNo(no: number): HTMLElement | undefined {
  return screen.queryAllByTestId('line-editor-row').find((r) => r.querySelector('td.is-idx')?.textContent === String(no))
}

beforeEach(() => {
  for (const mock of Object.values(clientMock)) mock.mockReset()
  fakeMasters(clientMock)
  clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
  vi.restoreAllMocks()
  useUiLocaleStore.getState().reloadFromEnvironment()
})

describe('REQ-775 AC4: a refusal at a far line brings the line into view', () => {
  const renderForm = () =>
    render(
      <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
        <AccessStateProvider state={withPost}>
          <MemoryRouter>
            <StockIntlProvider>
              <DocumentForm doc={longDraft() as unknown as StockDocument} title="Edit draft" onDone={vi.fn()} onCancel={vi.fn()} />
            </StockIntlProvider>
          </MemoryRouter>
        </AccessStateProvider>
      </QueryClientProvider>,
    )

  it('a save refused at line 735 of a 1000-line document scrolls to that line, marks it and gives it the focus', async () => {
    clientMock.put.mockRejectedValue(refusal(422, 'quantity_invalid', { field: 'quantity', line_no: REFUSED_LINE }))
    renderForm()
    await screen.findByTestId('document-form')
    // the window of the virtual rows holds the first lines only: the refused line is not mounted
    expect(rowOfNo(REFUSED_LINE)).toBeUndefined()

    fireEvent.click(screen.getByRole('button', { name: stockMessages.en['stock.doc.save'] }))

    await waitFor(() => expect(rowOfNo(REFUSED_LINE)).toBeTruthy())
    const row = rowOfNo(REFUSED_LINE)!
    // the line is marked as refused and the focus is on the cell the refusal names
    expect(row.className).toContain('is-error')
    expect(within(row).getByLabelText('Quantity')).toHaveFocus()
    expect(within(row).getByLabelText('Quantity')).toHaveAttribute('aria-invalid', 'true')
    // the list scrolled to the refused line: it is no longer at the top
    expect((screen.getByTestId('lines-scroll') as HTMLElement).scrollTop).toBeGreaterThan(0)
  })

  it('in the lines card of the real screen (narrower than the grid needs) the refused line opens in its form and its field takes the focus', async () => {
    // The lines card of a document beside the list of documents is narrower than the 560 px the grid
    // needs, so the editor draws the lines one by one: the refused line opens in its own form.
    const spy = vi.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockReturnValue({ width: 390, height: 600, top: 0, left: 0, right: 390, bottom: 600, x: 0, y: 0, toJSON: () => ({}) })
    clientMock.put.mockRejectedValue(refusal(422, 'quantity_invalid', { field: 'quantity', line_no: REFUSED_LINE }))
    renderForm()
    await screen.findByTestId('document-form')

    fireEvent.click(screen.getByRole('button', { name: stockMessages.en['stock.doc.save'] }))

    expect(await screen.findByText('Editing line 735')).toBeInTheDocument()
    const field = screen.getByLabelText(stockMessages.en['stock.col.quantity'])
    expect(field).toHaveFocus()
    expect(field).toHaveAttribute('aria-invalid', 'true')
    // the text of the refusal stands under the field
    expect(screen.getByText(stockMessages.en['stock.doc.error.quantity_invalid'])).toBeInTheDocument()
    spy.mockRestore()
  })

  it('the refused field lies inside the visible window of the screen: the page scrolls to it, not only the box of the lines', async () => {
    // jsdom has no layout, so the geometry is faked: the refused field stands 5 000 px below the top of a
    // page whose window is 844 px high. The scroll the editor makes is read back from the window, so the
    // test says where the user really sees the field (the designer, 31 Dec 16:36).
    const innerHeight = 844
    const fieldTop = 5000
    const fieldHeight = 88
    let scrollY = 0
    const scrollTo = vi.spyOn(window, 'scrollTo').mockImplementation((options?: ScrollToOptions | number) => {
      scrollY = typeof options === 'object' && options !== null ? (options.top ?? scrollY) : scrollY
    })
    vi.stubGlobal('innerHeight', innerHeight)
    vi.spyOn(window, 'scrollY', 'get').mockImplementation(() => scrollY)
    const rectSpy = vi.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockImplementation(function (this: HTMLElement) {
      // the lines card of the real screen is narrow, so the editor draws the lines one by one; the refused
      // field of the line 735 stands far below the top of the page
      const refused = this.matches('.lf-le__form [data-le-col="quantity"]')
      const top = refused ? fieldTop - scrollY : 0
      const height = refused ? fieldHeight : 600
      return { x: 0, y: top, top, bottom: top + height, left: 0, right: 390, width: 390, height, toJSON: () => ({}) } as DOMRect
    })
    clientMock.put.mockRejectedValue(refusal(422, 'quantity_invalid', { field: 'quantity', line_no: REFUSED_LINE }))
    renderForm()
    await screen.findByTestId('document-form')

    fireEvent.click(screen.getByRole('button', { name: stockMessages.en['stock.doc.save'] }))

    expect(await screen.findByText('Editing line 735')).toBeInTheDocument()
    // the page was scrolled to the refused field: the box of the lines is not the screen
    expect(scrollTo).toHaveBeenCalled()
    const target = (scrollTo.mock.calls.at(-1)![0] as ScrollToOptions).top!
    expect(target).toBeGreaterThan(0)
    scrollY = target
    // the refused field with its text lies inside the visible window of the screen
    const refused = document.querySelector<HTMLElement>('.lf-le__form [data-le-col="quantity"]')!
    const r = refused.getBoundingClientRect()
    expect(r.top).toBeGreaterThanOrEqual(0)
    expect(r.bottom).toBeLessThanOrEqual(innerHeight)
    // and it has the focus
    expect(screen.getByLabelText(stockMessages.en['stock.col.quantity'])).toHaveFocus()
    rectSpy.mockRestore()
  })

  it('a refusal that names a header field keeps the focus in the header (the header goes first)', async () => {
    clientMock.put.mockRejectedValue(refusal(422, 'field_required', { field: 'responsible_id' }))
    renderForm()
    await screen.findByTestId('document-form')

    fireEvent.click(screen.getByRole('button', { name: stockMessages.en['stock.doc.save'] }))

    const field = await screen.findByTestId('stock-picker-responsible-input')
    await waitFor(() => expect(field).toHaveFocus())
    expect(field).toHaveAttribute('aria-invalid', 'true')
    // the lines editor did not jump to a line: the refusal named no line
    expect(rowOfNo(REFUSED_LINE)).toBeUndefined()
  })
})
