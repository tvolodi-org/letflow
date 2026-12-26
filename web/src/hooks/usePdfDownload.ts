/** usePdfDownload — REQ-738. One file download at a time for a screen: fetch the blob (client.getBlob, bearer header),
 *  save it under the Content-Disposition name (else the fallback), keep a refusal as a message id so it follows the
 *  language switch. A ref guards the single flight: two clicks in one tick send one request.
 *  REQ-943 criterion 5: the answer of a print of an official form names the layout it carries in the header
 *  `x-letflow-template-layout`; when it says that the standard layout was printed instead of the company's own
 *  copy, ONE warning of the shared toast store says so. The file itself is saved under its own name either way
 *  (nothing is lost by the fallback). */
import { useCallback, useRef, useState } from 'react'
import { saveBlob } from '@/lib/saveBlob'
import { getUiLocale } from '@/i18n/uiLocaleStore'
import { layoutNoticeText } from '@/hooks/printLayoutNotice'
import { useToast } from '@/hooks/useToast'

export interface FetchedFile {
  blob: Blob
  contentDisposition: string | null
  /** The headers of the answer (REQ-943): the print answer names the layout it carries in them. */
  headers?: Headers
}

export function usePdfDownload(parseName: (header: string | null, fallback: string) => string) {
  const flying = useRef(false)
  const [busyKey, setBusyKey] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)
  // The toast store is module-level, so its functions never change: a ref keeps `run` stable across renders.
  const toast = useRef(useToast())

  const run = useCallback(
    async (key: string, fetchFile: () => Promise<FetchedFile>, fallbackName: string, errorId: (err: unknown) => string) => {
      if (flying.current) return
      flying.current = true
      setBusyKey(key)
      setError(null)
      try {
        const { blob, contentDisposition, headers } = await fetchFile()
        saveBlob(blob, parseName(contentDisposition, fallbackName))
        const notice = layoutNoticeText(headers, getUiLocale())
        if (notice !== null) toast.current.warning(notice)
      } catch (err) {
        setError(errorId(err))
      } finally {
        flying.current = false
        setBusyKey(null)
      }
    },
    [parseName],
  )
  return { busyKey, error, run }
}
