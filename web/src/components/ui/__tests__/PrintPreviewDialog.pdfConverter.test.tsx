// @vitest-environment jsdom
/** T-5472 -- a form printed from a Word template, with the Word-to-PDF converter of the server (the screens
 *  know no switch: they ask for the PDF and read the answer). Converter off is the `pdf_own_template`
 *  refusal (covered by PrintPreviewDialog.test.tsx); here: converter on, each failure, the warning of an
 *  outdated own template on the PDF, a late answer, and the direct button (`PrintPreviewDialog.tsx`,
 *  `usePdfDownload.ts`, `OwnTemplateWordOnly.tsx`, `printLayoutNotice.ts`, `printMessages.ts`). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, render, renderHook, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { IntlProvider } from 'react-intl'
import { PrintAction, type PrintDocument } from '../PrintPreviewDialog'
import { OwnTemplateWordOnly } from '../OwnTemplateWordOnly'
import { usePdfDownload } from '@/hooks/usePdfDownload'
import { pdfFailure } from '@/hooks/printLayoutNotice'
import { printMessages } from '@/i18n/printMessages'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { parseFilename } from '@/lib/parseFilename'

expect.extend(jestDomMatchers)

const saveBlobMock = vi.hoisted(() => vi.fn())
vi.mock('@/lib/saveBlob', () => ({ saveBlob: saveBlobMock }))

beforeEach(() => {
  saveBlobMock.mockReset()
  useUiLocaleStore.getState().setLocaleTransient('en')
  URL.createObjectURL = vi.fn(() => 'blob:preview')
  URL.revokeObjectURL = vi.fn()
})
afterEach(() => {
  cleanup()
  useUiLocaleStore.getState().setLocaleTransient(null)
})

const refusal = (code: string, key: 'detail' | 'reason' = 'detail') =>
  Object.assign(new Error('422'), { status: 422, details: { [key]: code } })

const FILE = { blob: new Blob(['x']), contentDisposition: null }

function contract(fetch: PrintDocument['fetch']): PrintDocument {
  return { id: 'contract', name: 'Labour contract', formats: ['pdf', 'docx'], locales: ['ru', 'kk'], fetch }
}

async function open(document_: PrintDocument) {
  const user = userEvent.setup()
  const onError = vi.fn()
  render(
    <IntlProvider locale="en" messages={{}} onError={() => undefined}>
      <PrintAction label="Print" testId="print-action" defaultLocale="ru" documents={[document_]} onError={onError} />
    </IntlProvider>,
  )
  await user.click(screen.getByTestId('print-action'))
  await user.click(screen.getByTestId('print-action-contract'))
  return { user, onError }
}

const BUSY = 'Other documents of your company are being prepared. Try again in a minute or save the Word file.'
const UNAVAILABLE = 'The PDF could not be made now. Try again or save the Word file.'
const NOT_POSSIBLE = 'This document cannot be saved as PDF. Save the Word file.'

describe('PrintAction -- the converter', () => {
  it('converter on: the dialog shows the PDF with Save PDF, Save Word and Print', async () => {
    await open(contract(async () => FILE))
    await screen.findByTestId('print-action-preview')
    for (const id of ['save-pdf', 'save-word', 'print']) expect(screen.getByTestId(`print-action-${id}`)).toBeInTheDocument()
    expect(screen.queryByTestId('print-action-word-only')).toBeNull()
    expect(screen.queryByTestId('print-action-pdf-failed')).toBeNull()
  })

  it.each([
    ['pdf_busy', BUSY, true],
    ['pdf_unavailable', UNAVAILABLE, true],
    ['pdf_not_possible', NOT_POSSIBLE, false],
  ])('%s: a warning line in place of the preview, Word as the main action', async (code, text, retry) => {
    const calls: string[] = []
    const { user, onError } = await open(
      contract(async (format) => {
        calls.push(format)
        if (format === 'pdf') throw refusal(code)
        return FILE
      }),
    )
    const line = await screen.findByTestId('print-action-pdf-failed')
    expect(line).toHaveTextContent(text)
    expect(line.querySelector('[data-tone="warning"]')).not.toBeNull()
    expect(screen.queryByRole('alert')).toBeNull()
    expect(screen.queryByTestId('print-action-preview')).toBeNull()
    expect(screen.queryByTestId('print-action-loading')).toBeNull()
    expect(screen.queryByTestId('print-action-save-pdf')).toBeNull()
    expect(screen.queryByTestId('print-action-print')).toBeNull()
    expect(screen.queryByTestId('print-action-word-only')).toBeNull()
    expect(screen.getByTestId('print-action-save-word').className).toContain('lf-btn--primary')
    expect(screen.queryByTestId('print-action-retry') !== null).toBe(retry)
    expect(onError).not.toHaveBeenCalled()
    // Nothing is tried again by itself.
    expect(calls).toEqual(['pdf'])
    await user.click(screen.getByTestId('print-action-save-word'))
    await waitFor(() => expect(saveBlobMock).toHaveBeenCalledTimes(1))
    if (retry) {
      await user.click(screen.getByTestId('print-action-retry'))
      await waitFor(() => expect(calls).toEqual(['pdf', 'docx', 'pdf']))
    }
  })

  it('the warning of the outdated own template is shown over the PDF', async () => {
    const headers = new Headers({ 'x-letflow-template-layout': 'standard-fallback' })
    await open(contract(async () => ({ ...FILE, headers })))
    expect(await screen.findByTestId('print-action-notice')).toHaveTextContent(
      printMessages.en['print.template.fallback.standard']!,
    )
    expect(screen.getByTestId('print-action-preview')).toBeInTheDocument()
  })

  it('an answer that comes after the language was changed is dropped', async () => {
    let fail: (error: unknown) => void = () => undefined
    const { user } = await open(
      contract((_format, locale) =>
        locale === 'ru' ? new Promise((_resolve, reject) => { fail = reject }) : Promise.resolve(FILE),
      ),
    )
    // While it is made: the loading line, and Word stays usable.
    expect(screen.getByTestId('print-action-loading')).toBeInTheDocument()
    expect(screen.getByTestId('print-action-save-word')).toBeEnabled()
    await user.selectOptions(screen.getByRole('combobox'), 'kk')
    await screen.findByTestId('print-action-preview')
    await act(async () => fail(refusal('pdf_busy')))
    expect(screen.queryByTestId('print-action-pdf-failed')).toBeNull()
    expect(screen.getByTestId('print-action-preview')).toBeInTheDocument()
  })
})

describe('the direct button -- the converter', () => {
  it.each([
    ['pdf_busy', BUSY],
    ['pdf_unavailable', UNAVAILABLE],
    ['pdf_not_possible', NOT_POSSIBLE],
  ])('%s: the sentence and Save Word stand at the button', async (code, text) => {
    const { result } = renderHook(() => usePdfDownload(parseFilename))
    const word = vi.fn(async () => FILE)
    await act(() =>
      result.current.run(
        'k',
        async () => {
          throw refusal(code, 'reason')
        },
        'f.pdf',
        () => 'error.id',
        { fetch: word, fallbackName: 'f.docx' },
      ),
    )
    expect(result.current.error).toBeNull()
    expect(word).not.toHaveBeenCalled()
    render(<OwnTemplateWordOnly offer={result.current.wordOnly!} busy={false} />)
    expect(screen.getByTestId('own-template-word-only')).toHaveTextContent(text)
    await userEvent.click(screen.getByTestId('own-template-save-word'))
    await waitFor(() => expect(word).toHaveBeenCalledTimes(1))
  })

  it('any other refusal is no converter failure', () => {
    expect(pdfFailure(refusal('pdf_own_template'))).toBeNull()
    expect(pdfFailure(refusal('toString'))).toBeNull()
    expect(pdfFailure(new Error('x'))).toBeNull()
  })

  it('the three sentences exist in ru, kk and en', () => {
    for (const id of ['print.pdf.busy', 'print.pdf.unavailable', 'print.pdf.notPossible']) {
      for (const locale of ['en', 'ru', 'kk'] as const) expect(printMessages[locale][id]).toBeTruthy()
      expect(printMessages.kk[id]).not.toBe(printMessages.ru[id])
    }
  })
})
