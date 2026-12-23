// @vitest-environment jsdom
/** PrintPreviewDialog — the shared print action (REQ-938, T-5097): the menu of the document names and the
 *  preview dialog of the chosen document. Invented documents only, no network: the fake of the API client
 *  (getBlob) answers the read of a document, exactly as the module's own call does. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { IntlProvider } from 'react-intl'
import { PrintAction, type PrintDocument } from '../PrintPreviewDialog'
import { printPreviewMessages } from '../printPreviewMessages'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'

expect.extend(jestDomMatchers)

const clientMock = vi.hoisted(() => ({ getBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const HEADERS: Record<string, string> = {
  pdf: 'attachment; filename="hiring-application.pdf"',
  docx: 'attachment; filename="hiring-application.docx"',
}

let downloads: string[] = []
let urlCount = 0

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  clientMock.getBlob.mockImplementation(async (_path: string, params: { format: string; locale: string }) => ({
    blob: new Blob([`${params.format}-${params.locale}`]),
    contentType: 'application/pdf',
    contentDisposition: HEADERS[params.format],
  }))
  useUiLocaleStore.getState().setLocaleTransient('en')
  downloads = []
  urlCount = 0
  URL.createObjectURL = vi.fn(() => `blob:preview-${++urlCount}`)
  URL.revokeObjectURL = vi.fn()
  vi.spyOn(HTMLAnchorElement.prototype, 'click').mockImplementation(function (this: HTMLAnchorElement) {
    downloads.push(this.download)
  })
  vi.spyOn(window, 'print').mockImplementation(() => undefined)
})
afterEach(() => {
  cleanup()
  vi.restoreAllMocks()
})

/** A document of the screen: the module's own call of the print route behind the fake of the client. */
function doc(over: Partial<PrintDocument> & { id: string }): PrintDocument {
  const { id, ...rest } = over
  return {
    id,
    name: `Document ${id}`,
    formats: ['pdf', 'docx'],
    locales: ['ru', 'kk'],
    fetch: async (format, locale) =>
      clientMock.getBlob(`/api/v1/print/${id}`, { format, locale }) as Promise<{
        blob: Blob
        contentDisposition: string | null
      }>,
    ...rest,
  }
}

function renderAction(props: Partial<React.ComponentProps<typeof PrintAction>> = {}) {
  const { documents = [doc({ id: 'contract', name: 'Labour contract' })], ...rest } = props
  return render(
    <IntlProvider locale="en" messages={{ 'x.reason': 'The document is not ready.', 'x.error': 'The print failed.' }}>
      <PrintAction label="Print" testId="print-action" defaultLocale="ru" {...rest} documents={documents} />
    </IntlProvider>,
  )
}

async function openMenu(user: ReturnType<typeof userEvent.setup>) {
  await user.click(screen.getByTestId('print-action'))
  return screen.getByRole('menu')
}

describe('PrintAction — the menu of the document names', () => {
  it('AC1: the entries carry the name of the document only, no format and no language', async () => {
    const user = userEvent.setup()
    renderAction({
      documents: [
        doc({ id: 'application', name: 'Hiring application' }),
        doc({ id: 'contract', name: 'Labour contract' }),
      ],
    })
    await openMenu(user)
    const items = screen.getAllByRole('menuitem')
    expect(items.map((i) => i.textContent)).toEqual(['Hiring application', 'Labour contract'])
    for (const item of items) {
      expect(item.textContent?.toLowerCase()).not.toContain('pdf')
      expect(item.textContent?.toLowerCase()).not.toContain('docx')
      expect(item.textContent?.toLowerCase()).not.toContain('ru')
      expect(item.textContent?.toLowerCase()).not.toContain('kk')
    }
  })

  it('AC2: above the threshold the menu has a search field that filters the names, at or under it there is none', async () => {
    const user = userEvent.setup()
    const eight = Array.from({ length: 8 }, (_, i) => doc({ id: `d${i}`, name: `Document ${i}` }))
    const { unmount } = renderAction({ documents: eight })
    await openMenu(user)
    expect(screen.queryByTestId('print-action-search')).toBeNull()
    unmount()

    const nine = [...eight, doc({ id: 'd8', name: 'Document 8' })]
    renderAction({ documents: nine })
    await openMenu(user)
    const search = screen.getByTestId('print-action-search')
    await user.type(search, 'Document 4')
    const items = screen.getAllByRole('menuitem')
    expect(items).toHaveLength(1)
    expect(items[0]).toHaveTextContent('Document 4')
  })
})

describe('PrintAction — the preview of the chosen document', () => {
  it('AC3: the locale of the preview is the default one when the document has it, else its first locale', async () => {
    const user = userEvent.setup()
    renderAction({ documents: [doc({ id: 'contract', locales: ['kk', 'ru'] })], defaultLocale: 'ru' })
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await screen.findByTestId('print-action-preview')
    expect(clientMock.getBlob).toHaveBeenCalledWith('/api/v1/print/contract', { format: 'pdf', locale: 'ru' })
  })

  it('AC3: a document without the default locale opens in its first locale', async () => {
    const user = userEvent.setup()
    renderAction({ documents: [doc({ id: 'contract', locales: ['kk'] })], defaultLocale: 'ru' })
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await screen.findByTestId('print-action-preview')
    expect(clientMock.getBlob).toHaveBeenCalledWith('/api/v1/print/contract', { format: 'pdf', locale: 'kk' })
  })

  it('AC4: the select offers the locales of the document only, and a change re-reads the preview', async () => {
    const user = userEvent.setup()
    renderAction({ documents: [doc({ id: 'contract', locales: ['ru', 'kk'] })], defaultLocale: 'ru' })
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await screen.findByTestId('print-action-preview')
    const select = screen.getByLabelText('Language') as HTMLSelectElement
    expect(Array.from(select.options).map((o) => o.value)).toEqual(['ru', 'kk'])
    expect(screen.queryByRole('option', { name: 'English' })).toBeNull()

    await user.selectOptions(select, 'kk')
    await waitFor(() =>
      expect(clientMock.getBlob).toHaveBeenCalledWith('/api/v1/print/contract', { format: 'pdf', locale: 'kk' }),
    )
    expect(screen.getByRole('dialog')).toBeInTheDocument()
    expect(clientMock.getBlob).toHaveBeenCalledTimes(2)
  })

  it('AC7: Print prints the preview: no second request and no download', async () => {
    const user = userEvent.setup()
    renderAction()
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await screen.findByTestId('print-action-preview')
    const callsBefore = clientMock.getBlob.mock.calls.length
    await user.click(screen.getByTestId('print-action-print'))
    expect(window.print).toHaveBeenCalledTimes(1)
    expect(clientMock.getBlob).toHaveBeenCalledTimes(callsBefore)
    expect(downloads).toEqual([])
  })

  it('AC8: a document that prints as Word only has no preview, no print action and says so in one line', async () => {
    const user = userEvent.setup()
    renderAction({ documents: [doc({ id: 'contract', formats: ['docx'] })] })
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    expect(screen.getByTestId('print-action-word-only')).toHaveTextContent('Word (.docx) only')
    expect(screen.queryByTestId('print-action-preview')).toBeNull()
    expect(screen.queryByTestId('print-action-print')).toBeNull()
    expect(screen.queryByTestId('print-action-save-pdf')).toBeNull()

    await user.click(screen.getByTestId('print-action-save-word'))
    await waitFor(() => expect(downloads).toEqual(['hiring-application.docx']))
    expect(clientMock.getBlob).toHaveBeenCalledWith('/api/v1/print/contract', { format: 'docx', locale: 'ru' })
  })
})

describe('PrintAction — the actions of the dialog', () => {
  it('AC5: Save PDF saves the previewed file under the name of its own header and writes nothing else', async () => {
    const user = userEvent.setup()
    renderAction()
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await screen.findByTestId('print-action-preview')
    await user.click(screen.getByTestId('print-action-save-pdf'))
    expect(downloads).toEqual(['hiring-application.pdf'])
    expect(clientMock.getBlob).toHaveBeenCalledTimes(1)
  })

  it('AC6: Save Word calls the same read with the Word format and saves it under ITS OWN header name', async () => {
    const user = userEvent.setup()
    renderAction()
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await screen.findByTestId('print-action-preview')
    await user.selectOptions(screen.getByLabelText('Language'), 'kk')
    await waitFor(() => expect(clientMock.getBlob).toHaveBeenCalledTimes(2))

    await user.click(screen.getByTestId('print-action-save-word'))
    await waitFor(() => expect(downloads).toEqual(['hiring-application.docx']))
    expect(clientMock.getBlob).toHaveBeenCalledWith('/api/v1/print/contract', { format: 'docx', locale: 'kk' })
  })

  it('AC6: a document without the Word format has no Save Word action', async () => {
    const user = userEvent.setup()
    renderAction({ documents: [doc({ id: 'contract', formats: ['pdf'] })] })
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await screen.findByTestId('print-action-preview')
    expect(screen.queryByTestId('print-action-save-word')).toBeNull()
    expect(screen.getByTestId('print-action-save-pdf')).toBeInTheDocument()
  })

  it('a refused read shows the module’s own text and keeps the dialog open', async () => {
    const user = userEvent.setup()
    clientMock.getBlob.mockRejectedValue(new Error('boom'))
    const onError = vi.fn()
    renderAction({ errorId: 'x.error', onError })
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    expect(await screen.findByTestId('print-action-dialog-error')).toHaveTextContent('The print failed.')
    expect(screen.getByRole('dialog')).toBeInTheDocument()
    expect(onError).toHaveBeenCalledTimes(1)
  })
})

describe('PrintAction — the keyboard', () => {
  it('AC10: Tab and Shift+Tab stay inside, Escape closes and the focus comes back to the opener', async () => {
    const user = userEvent.setup()
    renderAction()
    const trigger = screen.getByTestId('print-action')
    await user.click(trigger)
    await user.click(screen.getByTestId('print-action-contract'))
    await screen.findByTestId('print-action-preview')

    const close = screen.getByTestId('print-action-dialog-close')
    const select = screen.getByLabelText('Language')
    expect(close).toHaveFocus()
    await user.tab()
    expect(select).toHaveFocus()
    await user.tab({ shift: true })
    expect(close).toHaveFocus()

    // The three actions are reachable by the keyboard alone.
    await user.tab()
    expect(select).toHaveFocus()
    await user.tab()
    expect(screen.getByTestId('print-action-save-pdf')).toHaveFocus()
    await user.tab()
    expect(screen.getByTestId('print-action-save-word')).toHaveFocus()
    await user.tab()
    expect(screen.getByTestId('print-action-print')).toHaveFocus()
    await user.tab()
    expect(close).toHaveFocus()

    await user.keyboard('{Escape}')
    expect(screen.queryByRole('dialog')).toBeNull()
    expect(trigger).toHaveFocus()
  })
})

describe('PrintPreviewDialog — the catalogue of the component', () => {
  it('AC11: every key of the catalogue exists in en, ru and kk', () => {
    for (const locale of ['en', 'ru', 'kk'] as const) {
      const catalog = printPreviewMessages[locale]
      expect(Object.keys(catalog).length).toBeGreaterThan(0)
      for (const [key, value] of Object.entries(catalog)) {
        expect(value, `${locale}.${key}`).not.toBe('')
      }
    }
    expect(Object.keys(printPreviewMessages.en).sort()).toEqual(Object.keys(printPreviewMessages.ru).sort())
    expect(Object.keys(printPreviewMessages.en).sort()).toEqual(Object.keys(printPreviewMessages.kk).sort())
  })
})
