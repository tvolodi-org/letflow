// @vitest-environment jsdom
/** PrintPreviewDialog — the shared print action (REQ-938, T-5097): the menu of the document names and the
 *  preview dialog of the chosen document. Invented documents only, no network: the fake of the API client
 *  (getBlob) answers the read of a document, exactly as the module's own call does. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { IntlProvider } from 'react-intl'
import { PrintAction, type PrintDocument } from '../PrintPreviewDialog'
import { printPreviewMessages } from '../printPreviewMessages'
import { printMessages } from '@/i18n/printMessages'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { clearAllToasts, getToastSnapshot } from '@/hooks/useToast'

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

/** The browser loads the blob into the frame of the preview and fires its load event; jsdom does not
 *  load a blob: URL into a frame, so the event is fired here (the frame can print only after it). */
async function loadPreview(): Promise<HTMLIFrameElement> {
  const frame = (await screen.findByTestId('print-action-preview')) as HTMLIFrameElement
  fireEvent.load(frame)
  await waitFor(() => expect(screen.getByTestId('print-action-print')).not.toBeDisabled())
  return frame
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

  it('the search field is the shared field of the system: the control box wraps the input', async () => {
    const user = userEvent.setup()
    const nine = Array.from({ length: 9 }, (_, i) => doc({ id: `d${i}`, name: `Document ${i}` }))
    renderAction({ documents: nine })
    await openMenu(user)
    const search = screen.getByTestId('print-action-search')
    // The rules of the system reach the input through the box: `.lf-control input` sets the typeface,
    // the padding and the border reset (components.css). A bare input shows the browser's own box.
    const box = search.closest('.lf-control')
    expect(box).not.toBeNull()
    expect(box?.querySelector('input')).toBe(search)
    expect(search).not.toHaveClass('lf-control')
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

  it('the object URL of the preview is revoked when the preview changes and when the dialog closes', async () => {
    const user = userEvent.setup()
    const revoke = vi.mocked(URL.revokeObjectURL)
    renderAction({ documents: [doc({ id: 'contract', locales: ['ru', 'kk'] })], defaultLocale: 'ru' })
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await screen.findByTestId('print-action-preview')
    expect(revoke).not.toHaveBeenCalled()

    await user.selectOptions(screen.getByLabelText('Language'), 'kk')
    await waitFor(() => expect(revoke).toHaveBeenCalledWith('blob:preview-1'))

    await user.click(screen.getByTestId('print-action-dialog-close'))
    await waitFor(() => expect(revoke).toHaveBeenCalledWith('blob:preview-2'))
  })

  it('AC7: Print prints the frame of the preview: no second request and no download', async () => {
    const user = userEvent.setup()
    renderAction()
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    const frame = await loadPreview()
    const view = frame.contentWindow as Window
    const printed = vi.spyOn(view, 'print').mockImplementation(() => undefined)
    // jsdom does not implement the focus of a window: the component focuses the frame before it prints it.
    vi.spyOn(view, 'focus').mockImplementation(() => undefined)
    const callsBefore = clientMock.getBlob.mock.calls.length

    await user.click(screen.getByTestId('print-action-print'))
    expect(printed).toHaveBeenCalledTimes(1)
    // The page of the application behind the scrim is not printed.
    expect(window.print).not.toHaveBeenCalled()
    expect(clientMock.getBlob).toHaveBeenCalledTimes(callsBefore)
    expect(downloads).toEqual([])
  })

  it('the print action waits for the frame of the preview to have loaded', async () => {
    const user = userEvent.setup()
    renderAction()
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await screen.findByTestId('print-action-preview')
    expect(screen.getByTestId('print-action-print')).toBeDisabled()
    expect(screen.getByTestId('print-action-loading')).toBeInTheDocument()

    await loadPreview()
    expect(screen.getByTestId('print-action-print')).not.toBeDisabled()
    expect(screen.queryByTestId('print-action-loading')).toBeNull()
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

// T-5464 (the follow-up of T-5358): the language is asked only when it changes the paper. The
// labour contract is ONE Word file with a Kazakh and a Russian column, so its print asks no
// language. The server says which languages share one file (`sharedLocales`); the dialog knows no
// form name.
describe('PrintAction — a paper that holds both languages asks no language', () => {
  it('a document whose languages come out of ONE file has no language select and says so in one line', async () => {
    const user = userEvent.setup()
    renderAction({
      documents: [doc({ id: 'contract', locales: ['ru', 'kk'], sharedLocales: ['ru', 'kk'] })],
    })
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await screen.findByTestId('print-action-preview')

    expect(screen.queryByLabelText('Language')).toBeNull()
    expect(screen.queryByRole('combobox')).toBeNull()
    expect(screen.getByTestId('print-action-one-paper')).toHaveTextContent('In Kazakh and Russian')
    // The print itself does not change: the paper is read in the language of the interface.
    expect(clientMock.getBlob).toHaveBeenCalledWith('/api/v1/print/contract', { format: 'pdf', locale: 'ru' })
  })

  it("a company's own file for one language only keeps the language asked", async () => {
    const user = userEvent.setup()
    renderAction({
      documents: [doc({ id: 'contract', locales: ['ru', 'kk'], sharedLocales: ['ru'] })],
    })
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await screen.findByTestId('print-action-preview')

    expect(screen.queryByTestId('print-action-one-paper')).toBeNull()
    const select = screen.getByLabelText('Language') as HTMLSelectElement
    expect(Array.from(select.options).map((o) => o.value)).toEqual(['ru', 'kk'])
  })

  it('a form with a separate print per language keeps the language asked', async () => {
    const user = userEvent.setup()
    renderAction({ documents: [doc({ id: 'contract', locales: ['ru', 'kk'] })] })
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await screen.findByTestId('print-action-preview')

    expect(screen.queryByTestId('print-action-one-paper')).toBeNull()
    const select = screen.getByLabelText('Language') as HTMLSelectElement
    expect(Array.from(select.options).map((o) => o.value)).toEqual(['ru', 'kk'])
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

  it('a refused preview keeps its error after a Word save, and no loading line comes back', async () => {
    const user = userEvent.setup()
    clientMock.getBlob.mockImplementation(async (_path: string, params: { format: string }) => {
      if (params.format === 'pdf') throw new Error('boom')
      return { blob: new Blob(['docx']), contentDisposition: HEADERS.docx }
    })
    renderAction({ errorId: 'x.error' })
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    expect(await screen.findByTestId('print-action-dialog-error')).toHaveTextContent('The print failed.')

    await user.click(screen.getByTestId('print-action-save-word'))
    await waitFor(() => expect(downloads).toEqual(['hiring-application.docx']))
    // The refusal of the preview is not the refusal of the save: it stays on the screen, and the line
    // that says that the preview is loading does not come back (nothing is loading).
    expect(screen.getByTestId('print-action-dialog-error')).toHaveTextContent('The print failed.')
    expect(screen.queryByTestId('print-action-loading')).toBeNull()
  })

  it('a refused preview offers a retry that reads the document again', async () => {
    const user = userEvent.setup()
    let pdfCalls = 0
    clientMock.getBlob.mockImplementation(async (_path: string, params: { format: string }) => {
      if (params.format === 'pdf') {
        pdfCalls += 1
        if (pdfCalls === 1) throw new Error('boom')
        return { blob: new Blob(['pdf']), contentDisposition: HEADERS.pdf }
      }
      return { blob: new Blob(['docx']), contentDisposition: HEADERS.docx }
    })
    renderAction({ errorId: 'x.error' })
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    expect(await screen.findByTestId('print-action-dialog-error')).toHaveTextContent('The print failed.')

    await user.click(screen.getByTestId('print-action-retry'))
    await screen.findByTestId('print-action-preview')
    expect(clientMock.getBlob).toHaveBeenCalledTimes(2)
    expect(screen.queryByTestId('print-action-dialog-error')).toBeNull()
  })

  it('a refused Word save shows the error and a successful retry clears it', async () => {
    const user = userEvent.setup()
    let wordCalls = 0
    clientMock.getBlob.mockImplementation(async (_path: string, params: { format: string }) => {
      if (params.format === 'docx') {
        wordCalls += 1
        if (wordCalls === 1) throw new Error('boom')
        return { blob: new Blob(['docx']), contentDisposition: HEADERS.docx }
      }
      return { blob: new Blob(['pdf']), contentDisposition: HEADERS.pdf }
    })
    renderAction({ errorId: 'x.error' })
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await screen.findByTestId('print-action-preview')

    await user.click(screen.getByTestId('print-action-save-word'))
    expect(await screen.findByTestId('print-action-dialog-error')).toHaveTextContent('The print failed.')

    await user.click(screen.getByTestId('print-action-save-word'))
    await waitFor(() => expect(screen.queryByTestId('print-action-dialog-error')).toBeNull())
    expect(downloads).toEqual(['hiring-application.docx'])
  })

  it('the refusal of a Word-only document is cleared when the language changes', async () => {
    const user = userEvent.setup()
    clientMock.getBlob.mockRejectedValue(new Error('boom'))
    renderAction({ documents: [doc({ id: 'contract', formats: ['docx'], locales: ['ru', 'kk'] })], errorId: 'x.error' })
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await user.click(screen.getByTestId('print-action-save-word'))
    expect(await screen.findByTestId('print-action-dialog-error')).toBeInTheDocument()

    await user.selectOptions(screen.getByLabelText('Language'), 'kk')
    await waitFor(() => expect(screen.queryByTestId('print-action-dialog-error')).toBeNull())
  })

  it('the dialog cannot be closed while a Word save runs', async () => {
    const user = userEvent.setup()
    let release: (file: { blob: Blob; contentDisposition: string }) => void = () => undefined
    clientMock.getBlob.mockImplementation(async (_path: string, params: { format: string }) => {
      if (params.format === 'docx') {
        return await new Promise<{ blob: Blob; contentDisposition: string }>((resolve) => {
          release = resolve
        })
      }
      return { blob: new Blob(['pdf']), contentDisposition: HEADERS.pdf }
    })
    renderAction()
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await screen.findByTestId('print-action-preview')

    await user.click(screen.getByTestId('print-action-save-word'))
    await waitFor(() => expect(screen.getByTestId('print-action-dialog-close')).toBeDisabled())
    expect(screen.getByRole('dialog')).toBeInTheDocument()

    release({ blob: new Blob(['docx']), contentDisposition: HEADERS.docx })
    await waitFor(() => expect(screen.getByTestId('print-action-dialog-close')).not.toBeDisabled())
  })
})

describe('PrintAction — the trigger and the keyboard', () => {
  it('a blocked action says why on the screen, and the reason belongs to the trigger', () => {
    renderAction({ blockedReasonId: 'x.reason' })
    const trigger = screen.getByTestId('print-action')
    const reason = screen.getByTestId('print-action-reason')
    expect(trigger).toBeDisabled()
    expect(reason).toHaveTextContent('The document is not ready.')
    expect(trigger.getAttribute('aria-describedby')).toBe(reason.getAttribute('id'))
    expect(trigger).toHaveAccessibleDescription('The document is not ready.')
  })

  it('a busy action is disabled and says that it is busy', () => {
    renderAction({ busy: true })
    const trigger = screen.getByTestId('print-action')
    expect(trigger).toBeDisabled()
    expect(trigger).toHaveAttribute('aria-busy', 'true')
  })

  it('the arrows move from the search field to the first and to the last entry', async () => {
    const user = userEvent.setup()
    const nine = Array.from({ length: 9 }, (_, i) => doc({ id: `d${i}`, name: `Document ${i}` }))
    renderAction({ documents: nine })
    await openMenu(user)
    const search = screen.getByTestId('print-action-search')
    expect(search).toHaveFocus()

    await user.keyboard('{ArrowDown}')
    expect(screen.getAllByRole('menuitem')[0]).toHaveFocus()

    await user.keyboard('{ArrowUp}')
    expect(screen.getAllByRole('menuitem')[8]).toHaveFocus()

    search.focus()
    await user.keyboard('{ArrowUp}')
    expect(screen.getAllByRole('menuitem')[8]).toHaveFocus()
  })

  it('the arrows of the open dialog belong to the dialog: no menu opens and the default is not prevented', async () => {
    const user = userEvent.setup()
    renderAction()
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await loadPreview()
    const select = screen.getByLabelText('Language')
    select.focus()

    // The arrows of the language select and of the actions are the keys of the dialog.
    expect(fireEvent.keyDown(select, { key: 'ArrowDown' })).toBe(true)
    expect(fireEvent.keyDown(select, { key: 'ArrowUp' })).toBe(true)
    expect(fireEvent.keyDown(screen.getByTestId('print-action-save-pdf'), { key: 'ArrowDown' })).toBe(true)
    // The menu of the trigger stays closed and the focus stays inside the dialog.
    expect(screen.queryByRole('menu')).toBeNull()
    expect(select).toHaveFocus()
  })

  it('the focus comes back to the action that printed, so that the dialog stays operable', async () => {
    const user = userEvent.setup()
    renderAction()
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    const frame = await loadPreview()
    const view = frame.contentWindow as Window
    const order: string[] = []
    vi.spyOn(view, 'print').mockImplementation(() => {
      order.push('print')
    })
    // jsdom does not implement the focus of a window: the component focuses the frame before it prints it.
    vi.spyOn(view, 'focus').mockImplementation(() => undefined)
    const printButton = screen.getByTestId('print-action-print')
    vi.spyOn(printButton, 'focus').mockImplementation(function (this: HTMLButtonElement) {
      order.push('focus')
      HTMLButtonElement.prototype.focus.call(this)
    })

    await user.click(printButton)
    expect(order).toContain('print')
    // The focus went into the frame of the preview and comes back to the action that printed it.
    expect(order[order.length - 1]).toBe('focus')
    expect(printButton).toHaveFocus()
    await user.keyboard('{Escape}')
    expect(screen.queryByRole('dialog')).toBeNull()
  })

  it('AC10: Tab and Shift+Tab stay inside, Escape closes and the focus comes back to the opener', async () => {
    const user = userEvent.setup()
    renderAction()
    const trigger = screen.getByTestId('print-action')
    await user.click(trigger)
    await user.click(screen.getByTestId('print-action-contract'))
    await loadPreview()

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

/** A document whose PDF answer carries the own-template header and whose Word answer carries the layout. */
function headed(own: string | null, layout: string | null, calls?: string[]): PrintDocument {
  return doc({
    id: 'contract',
    name: 'Labour contract',
    fetch: async (format, locale) => {
      calls?.push(`${format}-${locale}`)
      const h = new Headers()
      if (format === 'pdf' && own != null) h.set('x-letflow-own-template', own)
      if (format === 'docx' && layout != null) h.set('x-letflow-template-layout', layout)
      return { blob: new Blob([format]), contentDisposition: HEADERS[format], headers: h }
    },
  })
}

const refusal = () => Object.assign(new Error('422'), { status: 422, details: { detail: 'pdf_own_template' } })

/** A document with its own template in Russian only: the ru PDF is refused, everything else is answered. */
function ownRu(calls?: string[]): PrintDocument {
  return doc({
    id: 'contract',
    name: 'Labour contract',
    fetch: async (format, locale) => {
      calls?.push(`${format}-${locale}`)
      if (format === 'pdf' && locale === 'ru') throw refusal()
      return { blob: new Blob([format]), contentDisposition: HEADERS[format], headers: new Headers() }
    },
  })
}

describe('PrintAction — a form with an own template prints as Word only', () => {
  beforeEach(() => clearAllToasts())

  it('L1 the refused PDF shows the Word only state: the line, no frame, no Save PDF, no Print, no error; Save Word downloads', async () => {
    const user = userEvent.setup()
    const calls: string[] = []
    const onError = vi.fn()
    renderAction({ documents: [ownRu(calls)], onError })
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    expect((await screen.findByTestId('print-action-word-only')).textContent).toBe(
      'This form is printed from a Word template, so it prints as Word (.docx) only.',
    )
    expect(document.querySelector('iframe')).toBeNull()
    expect(screen.queryByTestId('print-action-save-pdf')).toBeNull()
    expect(screen.queryByRole('alert')).toBeNull()
    expect(screen.queryByRole('button', { name: /retry|try again/i })).toBeNull()
    expect(screen.queryByTestId('print-action-print')).toBeNull()
    expect(onError).not.toHaveBeenCalled()
    await user.click(screen.getByTestId('print-action-save-word'))
    await waitFor(() => expect(downloads).toEqual(['hiring-application.docx']))
    expect(calls).toContain('docx-ru')
  })

  it('L3 a language change asks again: the other language still gives a PDF', async () => {
    const user = userEvent.setup()
    const calls: string[] = []
    renderAction({ documents: [ownRu(calls)] })
    await openMenu(user)
    await user.click(screen.getByTestId('print-action-contract'))
    await screen.findByTestId('print-action-word-only')
    await user.selectOptions(screen.getByRole('combobox'), 'kk')
    await waitFor(() => expect(screen.queryByTestId('print-action-word-only')).toBeNull())
    await screen.findByTestId('print-action-save-pdf')
    expect(calls).toContain('pdf-kk')
  })

  it('L4 Save Word with layout header standard-fallback: file saved under its own name and one warning toast; with own or standard: no toast', async () => {
    for (const [layout, toasts] of [['standard-fallback', 1], ['own', 0], ['standard', 0], [null, 0]] as const) {
      clearAllToasts()
      downloads = []
      const user = userEvent.setup()
      const { unmount } = renderAction({ documents: [headed('none', layout)] })
      await openMenu(user)
      await user.click(screen.getByTestId('print-action-contract'))
      await screen.findByTestId('print-action-preview')
      await user.click(screen.getByTestId('print-action-save-word'))
      await waitFor(() => expect(downloads).toEqual(['hiring-application.docx']))
      expect(getToastSnapshot()).toHaveLength(toasts)
      unmount()
    }
  })

  it('L5 the line in en, ru and kk', () => {
    expect(printMessages.en['print.template.wordOnly']).toBe(
      'This form is printed from a Word template, so it prints as Word (.docx) only.',
    )
    expect(printMessages.ru['print.template.wordOnly']).toBe(
      'Эта форма печатается по шаблону Word, только в Word (.docx).',
    )
    expect(printMessages.kk['print.template.wordOnly']).toBe(
      'Бұл нысан Word үлгісі бойынша тек Word (.docx) түрінде басылады.',
    )
  })
})
