/** usePdfDownload — REQ-738. One file download at a time for a screen: fetch the blob (client.getBlob, bearer header),
 *  save it under the Content-Disposition name (else the fallback), keep a refusal as a message id so it follows the
 *  language switch. A ref guards the single flight: two clicks in one tick send one request.
 *  REQ-943 criterion 5: the answer of a print of an official form names the layout it carries in the header
 *  `x-letflow-template-layout`; when it says that the standard layout was printed instead of the company's own
 *  copy, ONE warning of the shared toast store says so. The file itself is saved under its own name either way
 *  (nothing is lost by the fallback).
 *  A PDF refused with `pdf_own_template` is not an error: when the caller named the Word file of the same
 *  form and language, `wordOnly` offers its download (the screen draws `OwnTemplateWordOnly` at the button).
 *  A PDF the converter did not make (T-5472) offers the same, with the sentence of that failure. */
import { useCallback, useRef, useState } from 'react'
import { saveBlob } from '@/lib/saveBlob'
import { getUiLocale } from '@/i18n/uiLocaleStore'
import { isPdfOwnTemplate, layoutNoticeText, pdfFailure, type PdfFailure } from '@/hooks/printLayoutNotice'
import { useToast } from '@/hooks/useToast'

export interface FetchedFile {
  blob: Blob
  contentDisposition: string | null
  /** The headers of the answer (REQ-943): the print answer names the layout it carries in them. */
  headers?: Headers
}

/** The Word download of the form whose PDF was asked: the same form, the same language. */
export interface WordFallback {
  fetch: () => Promise<FetchedFile>
  fallbackName: string
}

export function usePdfDownload(parseName: (header: string | null, fallback: string) => string) {
  const flying = useRef(false)
  const [busyKey, setBusyKey] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)
  // The refused PDF whose Word file can be saved instead; null when there is none.
  const [refused, setRefused] = useState<{
    key: string
    word: WordFallback
    errorId: (err: unknown) => string
    failure: PdfFailure | null
  } | null>(null)
  // The toast store is module-level, so its functions never change: a ref keeps `run` stable across renders.
  const toast = useRef(useToast())

  const download = useCallback(
    async (key: string, fetchFile: () => Promise<FetchedFile>, fallbackName: string, errorId: (err: unknown) => string, word?: WordFallback) => {
      if (flying.current) return
      flying.current = true
      setBusyKey(key)
      setError(null)
      try {
        const { blob, contentDisposition, headers } = await fetchFile()
        saveBlob(blob, parseName(contentDisposition, fallbackName))
        setRefused(null)
        const notice = layoutNoticeText(headers, getUiLocale())
        if (notice !== null) toast.current.warning(notice)
      } catch (err) {
        const failure = pdfFailure(err)
        if (word !== undefined && (failure !== null || isPdfOwnTemplate(err))) setRefused({ key, word, errorId, failure })
        else setError(errorId(err))
      } finally {
        flying.current = false
        setBusyKey(null)
      }
    },
    [parseName],
  )

  /** A new print: it forgets the refusal of the one before. */
  const run = useCallback(
    (key: string, fetchFile: () => Promise<FetchedFile>, fallbackName: string, errorId: (err: unknown) => string, word?: WordFallback) => {
      if (!flying.current) setRefused(null)
      return download(key, fetchFile, fallbackName, errorId, word)
    },
    [download],
  )
  const reset = useCallback(() => setRefused(null), [])
  const wordOnly =
    refused === null
      ? null
      : {
          save: () => void download(refused.key, refused.word.fetch, refused.word.fallbackName, refused.errorId),
          messageId: refused.failure?.messageId,
        }
  return { busyKey, error, run, wordOnly, reset }
}
