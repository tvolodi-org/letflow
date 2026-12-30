/** printLayoutNotice — the notice of the shared print helper (REQ-943 criterion 5). The answer of a print of
 *  an official form names the layout it carries in the header `x-letflow-template-layout` (the two headers of
 *  REQ-943 criterion 2; lib/letflow/documents/print_headers.ex), and the value 'standard-fallback' means that
 *  the STANDARD layout was printed INSTEAD of the company's own copy.
 *
 *  The helper reads that value ALONE: it never shows a name or a text of a template (0089 D5), and it shows
 *  nothing for any other answer -- 'own' (the file is the company's own copy), 'standard' (a company with no
 *  copy of its own, and every PDF), no header at all (an answer that is not a print of a form) or a header of
 *  a print that is not an official form. */
import { printMessage } from '@/i18n/printMessages'
import { type UiLocale } from '@/i18n/uiLocaleStore'

/** The header of the print answer that names the layout the answer carries. */
export const TEMPLATE_LAYOUT_HEADER = 'x-letflow-template-layout'

/** The value of that header that means the standard layout was printed instead of the own copy. */
export const STANDARD_FALLBACK = 'standard-fallback'

/** The text of the notice in the given language, or null when the answer carries no fallback. */
export function layoutNoticeText(headers: Headers | undefined, locale: UiLocale): string | null {
  if (headers === undefined) return null
  if (headers.get(TEMPLATE_LAYOUT_HEADER) !== STANDARD_FALLBACK) return null
  return printMessage('print.template.fallback.standard', locale)
}

/** The code of a refused PDF: the company has its own template for this form and language, so the form
 *  prints as Word only. A route answers it as the problem detail or as its `reason`. */
export const PDF_OWN_TEMPLATE = 'pdf_own_template'

export function isPdfOwnTemplate(err: unknown): boolean {
  const details = (err as { details?: { detail?: unknown; reason?: unknown } } | null | undefined)?.details
  return details?.detail === PDF_OWN_TEMPLATE || details?.reason === PDF_OWN_TEMPLATE
}

/** The codes of a PDF the converter did not make (T-5472), each with its sentence and whether asking
 *  again can help. A route answers the code as the problem detail or as its `reason`. */
const PDF_FAILURES = {
  pdf_busy: { messageId: 'print.pdf.busy', retry: true },
  pdf_unavailable: { messageId: 'print.pdf.unavailable', retry: true },
  pdf_not_possible: { messageId: 'print.pdf.notPossible', retry: false },
} as const

export type PdfFailure = (typeof PDF_FAILURES)[keyof typeof PDF_FAILURES]

/** The failure a refused PDF names, or null for any other refusal. */
export function pdfFailure(err: unknown): PdfFailure | null {
  const details = (err as { details?: { detail?: unknown; reason?: unknown } } | null | undefined)?.details
  for (const code of [details?.detail, details?.reason]) {
    if (typeof code === 'string' && Object.hasOwn(PDF_FAILURES, code)) return PDF_FAILURES[code as keyof typeof PDF_FAILURES]
  }
  return null
}
