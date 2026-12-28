// @vitest-environment jsdom
/**
 * The shared print helper — REQ-943 criterion 5: the answer of a print of an official form names the layout
 * it carries in the header `x-letflow-template-layout` (the two headers of REQ-943 criterion 2). The value
 * 'standard-fallback' means that the STANDARD layout was printed instead of the company's own copy, and the
 * helper then shows ONE warning of the shared toast store. Any other value ('own', 'standard', no header at
 * all) shows nothing, and a refused fetch shows nothing and keeps the error id of the caller.
 *
 * N1 the fallback: the file is saved under its own name AND one warning toast with the catalogue text.
 * N2 'standard', 'own' and a missing header: no toast.
 * N3 the POST print (client.postFile) carries the answer headers to the helper.
 * N4 a refused fetch: no notice, and the error id of the caller is kept.
 * N5 the text in en, ru and kk, and kk differs from ru.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { act, renderHook } from '@testing-library/react'
import { usePdfDownload, type FetchedFile } from '../usePdfDownload'
import { clearAllToasts, getToastSnapshot } from '../useToast'
import { layoutNoticeText } from '../printLayoutNotice'
import { printMessages } from '@/i18n/printMessages'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { parseFilename } from '@/lib/parseFilename'
import { client } from '@/api/client'

const saveBlobMock = vi.hoisted(() => vi.fn())
vi.mock('@/lib/saveBlob', () => ({ saveBlob: saveBlobMock }))

const NOTICE_EN = printMessages.en['print.template.fallback.standard']

/** The headers of a print answer that carries the given layout (no header at all when it is undefined). */
function headersOf(layout?: string): Headers {
  const headers = new Headers()
  if (layout !== undefined) headers.set('x-letflow-template-layout', layout)
  return headers
}

/** The file of a print answer: the bytes, the name the server sent and the headers. */
function printedFile(headers?: Headers): FetchedFile {
  return {
    blob: new Blob(['bytes'], { type: 'application/pdf' }),
    contentDisposition: 'attachment; filename="report.pdf"',
    ...(headers === undefined ? {} : { headers }),
  }
}

beforeEach(() => {
  saveBlobMock.mockReset()
  clearAllToasts()
  useUiLocaleStore.getState().setLocaleTransient('en')
})

afterEach(() => {
  clearAllToasts()
  useUiLocaleStore.getState().setLocaleTransient(null)
})

describe('REQ-943 criterion 5 — the shared print helper and the fallback notice', () => {
  it('N1: the fallback saves the file under its own name and shows ONE warning with the catalogue text', async () => {
    const { result } = renderHook(() => usePdfDownload(parseFilename))

    await act(async () => {
      await result.current.run(
        'print',
        async () => printedFile(headersOf('standard-fallback')),
        'fallback.pdf',
        () => 'print.failed',
      )
    })

    // the file is saved under the name of its own Content-Disposition header: nothing is lost by the fallback
    expect(saveBlobMock).toHaveBeenCalledTimes(1)
    expect(saveBlobMock.mock.calls[0]![1]).toBe('report.pdf')

    const entries = getToastSnapshot()
    expect(entries).toHaveLength(1)
    expect(entries[0]).toMatchObject({ variant: 'warning', message: NOTICE_EN })
  })

  it.each([['standard'], ['own'], [undefined]])('N2: the layout %s shows no toast', async (layout) => {
    const { result } = renderHook(() => usePdfDownload(parseFilename))

    await act(async () => {
      await result.current.run(
        'print',
        async () => printedFile(layout === undefined ? undefined : headersOf(layout)),
        'fallback.pdf',
        () => 'print.failed',
      )
    })

    expect(saveBlobMock).toHaveBeenCalledTimes(1)
    expect(getToastSnapshot()).toHaveLength(0)
  })

  it('N3: the POST print (client.postFile) carries the answer headers to the helper', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(
        async () =>
          new Response('bytes', {
            status: 200,
            headers: {
              'Content-Type': 'application/pdf',
              'Content-Disposition': 'attachment; filename="order.pdf"',
              'x-letflow-template-layout': 'standard-fallback',
            },
          }),
      ),
    )

    const { result } = renderHook(() => usePdfDownload(parseFilename))
    try {
      await act(async () => {
        await result.current.run(
          'print',
          () => client.postFile('/api/v1/modules/hr/orders/o1/print', {}),
          'order.pdf',
          () => 'print.failed',
        )
      })
    } finally {
      vi.unstubAllGlobals()
    }

    expect(saveBlobMock.mock.calls[0]![1]).toBe('order.pdf')
    const entries = getToastSnapshot()
    expect(entries).toHaveLength(1)
    expect(entries[0]).toMatchObject({ variant: 'warning', message: NOTICE_EN })
  })

  it('N4: a refused fetch shows no notice and keeps the error id of the caller', async () => {
    const { result } = renderHook(() => usePdfDownload(parseFilename))

    await act(async () => {
      await result.current.run(
        'print',
        async () => {
          throw { status: 500 }
        },
        'fallback.pdf',
        () => 'hr.timesheet.print.failed',
      )
    })

    expect(saveBlobMock).not.toHaveBeenCalled()
    expect(getToastSnapshot()).toHaveLength(0)
    expect(result.current.error).toBe('hr.timesheet.print.failed')
  })

  it('N5: the text is in en, ru and kk, and kk differs from ru', () => {
    const en = printMessages.en['print.template.fallback.standard']
    const ru = printMessages.ru['print.template.fallback.standard']
    const kk = printMessages.kk['print.template.fallback.standard']

    expect(en).toBe('Your own template is out of date; the standard layout was printed.')
    expect(ru).toBe('Ваш шаблон устарел; напечатан стандартный макет.')
    expect(kk).toBe('Сіздің үлгіңіз ескірген; стандартты макет басылды.')
    expect(kk).not.toBe(ru)

    // the helper reads the language it is given, and nothing else
    expect(layoutNoticeText(headersOf('standard-fallback'), 'en')).toBe(en)
    expect(layoutNoticeText(headersOf('standard-fallback'), 'ru')).toBe(ru)
    expect(layoutNoticeText(headersOf('standard-fallback'), 'kk')).toBe(kk)
    expect(layoutNoticeText(headersOf('standard'), 'en')).toBeNull()
    expect(layoutNoticeText(undefined, 'en')).toBeNull()
  })
})

describe('a PDF refused for the company own template', () => {
  const refusal = () => Object.assign(new Error('422'), { status: 422, details: { detail: 'pdf_own_template' } })
  const word = () => ({ fetch: vi.fn(async () => printedFile()), fallbackName: 'form.docx' })

  it('W1: no error, the Word save is offered and saves the Word file; the offer then goes', async () => {
    const { result } = renderHook(() => usePdfDownload(parseFilename))
    const fallback = word()
    await act(async () => {
      await result.current.run('k', async () => Promise.reject(refusal()), 'form.pdf', () => 'print.failed', fallback)
    })
    expect(result.current.error).toBeNull()
    expect(result.current.wordOnly).not.toBeNull()
    await act(async () => {
      result.current.wordOnly?.save()
    })
    expect(fallback.fetch).toHaveBeenCalledTimes(1)
    expect(saveBlobMock).toHaveBeenCalledTimes(1)
    expect(result.current.wordOnly).toBeNull()
  })

  it('W2: reset forgets the offer, and any other refusal stays an error', async () => {
    const { result } = renderHook(() => usePdfDownload(parseFilename))
    await act(async () => {
      await result.current.run('k', async () => Promise.reject(refusal()), 'form.pdf', () => 'print.failed', word())
    })
    act(() => result.current.reset())
    expect(result.current.wordOnly).toBeNull()
    await act(async () => {
      await result.current.run('k', async () => Promise.reject(new Error('x')), 'form.pdf', () => 'print.failed', word())
    })
    expect(result.current.error).toBe('print.failed')
    expect(result.current.wordOnly).toBeNull()
  })
})
