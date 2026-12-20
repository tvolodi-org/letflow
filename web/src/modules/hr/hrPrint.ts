/** hrPrint — what the print actions of the HR orders and of the employee card know (BP-HR-21,
 *  BP-HR-35): the kinds that have a print form, the card documents that have one, why one order
 *  cannot be printed and the words of a refused print.
 *
 *  The server's registry (`lib/letflow/modules/hr/order_kinds.ex`) is the authority: its
 *  `printable_kinds/0` is every kind that names a `form` or the `forms` of its types. `PRINTABLE_KINDS`
 *  mirrors that list — `bonus`, `cancellation`, `dismissal` (one template per type, H4-3), `hiring`,
 *  `leave` (its template is H5-4's), the three kinds of the working time (`weekend_work`, `overtime`,
 *  `business_trip`, T-4591) and `transfer` (its template is T-4775's). A kind that gets a template is
 *  added here. */

import { DISMISSAL_TYPES } from './hrDismissal.api'

/** The kinds the server has a print form for. */
export const PRINTABLE_KINDS = [
  'bonus',
  'cancellation',
  'dismissal',
  'hiring',
  'leave',
  'weekend_work',
  'overtime',
  'business_trip',
  'transfer',
] as const

/** The empty forms of the orders, one entry per template: a dismissal order has one template per type,
 *  and the server refuses its empty print without the `type`. */
export const EMPTY_PRINT_FORMS: ReadonlyArray<{ id: string; kind: string; type?: string }> = PRINTABLE_KINDS.flatMap<{ id: string; kind: string; type?: string }>(
  (kind) =>
    kind === 'dismissal'
      ? DISMISSAL_TYPES.map((type) => ({ id: `${kind}-${type}`, kind, type }))
      : [{ id: kind, kind }],
)

/** The card documents that have a print form in the two card menus (BP-HR-35, BP-HR-41): the hiring
 *  application, the labour contract, the tax-deduction statement, the personal sheet, and the
 *  application and the employer's notice of a dismissal. The FILLED print is of the card of the employee, the EMPTY print carries no
 *  employee data and no number (design 5.1). */
export const CARD_PRINT_FORMS = [
  { id: 'hr_app_hire', messageId: 'hr.print.form.application' },
  { id: 'hr_contract', messageId: 'hr.print.form.contract' },
  { id: 'hr_tax_ded', messageId: 'hr.print.form.statement' },
  { id: 'hr_pers_sheet', messageId: 'hr.print.form.persSheet' },
  { id: 'hr_app_dismissal', messageId: 'hr.print.form.dismissalApplication' },
  { id: 'hr_notice_dismissal', messageId: 'hr.print.form.dismissalNotice' },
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
  invalid_form: 'hr.print.error.notAvailable',
  invalid_format: 'hr.print.error.failed',
  invalid_lang: 'hr.print.error.failed',
}

/** The message of a refused print; the code of the refusal is the problem detail of the server. */
export function printErrorId(err: unknown): string {
  const detail = (err as { details?: { detail?: string } } | null | undefined)?.details?.detail
  return (detail && PRINT_REFUSALS[detail]) || 'hr.print.error.failed'
}
