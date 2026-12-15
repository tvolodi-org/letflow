/** hrPrint — what the print actions of the HR orders know (BP-HR-21): the kinds that have a print form,
 *  why one order cannot be printed and the words of a refused print.
 *
 *  The server's registry (`lib/letflow/modules/hr/order_kinds.ex`) is the authority: its
 *  `printable_kinds/0` is every kind that names a `form` there. `PRINTABLE_KINDS` mirrors that list —
 *  `bonus`, `cancellation` and `hiring`, and the three kinds of the working time (`weekend_work`,
 *  `overtime`, `business_trip`, T-4591) — and the kind `leave`, which the server knows but gives no
 *  form, is deliberately absent: the empty form of it would be refused, and an order of it shows the
 *  print disabled with the reason. A kind that gets a template is added here. */

/** The kinds the server has a print form for. */
export const PRINTABLE_KINDS = [
  'bonus',
  'cancellation',
  'hiring',
  'weekend_work',
  'overtime',
  'business_trip',
] as const

export function hasPrintForm(kind: string): boolean {
  return (PRINTABLE_KINDS as readonly string[]).includes(kind)
}

export type PrintFormat = 'pdf' | 'docx'
/** The language of the printed form: the server prints in Russian or Kazakh only. */
export type PrintLang = 'ru' | 'kk'

/** Why the filled form of an order cannot be printed (a message id), or null when it can. The server
 *  prints an approved order and prints a printed one again (design h2-order-engine 4.4). */
export function printBlockedReason(kind: string, state: string): string | null {
  if (!hasPrintForm(kind)) return 'hr.print.reason.noForm'
  if (state === 'approved' || state === 'printed') return null
  if (state === 'draft' || state === 'executed') return 'hr.print.reason.notApproved'
  return 'hr.print.reason.over'
}

const PRINT_REFUSALS: Readonly<Record<string, string>> = {
  order_not_approved: 'hr.print.reason.notApproved',
  unknown_order_kind: 'hr.print.reason.noForm',
  print_not_available: 'hr.print.error.notAvailable',
  print_unsupported_character: 'hr.print.error.character',
  form_template_outdated: 'hr.print.error.template',
}

/** The message of a refused print; the code of the refusal is the problem detail of the server. */
export function printErrorId(err: unknown): string {
  const detail = (err as { details?: { detail?: string } } | null | undefined)?.details?.detail
  return (detail && PRINT_REFUSALS[detail]) || 'hr.print.error.failed'
}
