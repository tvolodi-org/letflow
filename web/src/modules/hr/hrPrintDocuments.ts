/** hrPrintDocuments — the printable documents of the employee screens in the shape the shared print action
 *  wants (REQ-938, T-5098): the menu of a screen lists the NAMES of the documents only, and the shared
 *  dialog (`web/src/components/ui/PrintPreviewDialog.tsx::PrintAction`) reads the file itself.
 *
 *  The six card documents (BP-HR-35) are the same six in both screens; only the call differs: the EMPTY
 *  print carries no employee data and no number, so it needs no card (it hangs on the list of the cards);
 *  the FILLED print reads the card of the employee (it hangs on the card itself). The requests are the
 *  print routes that exist today (`lib/letflow/modules/hr/router.ex`), so this file adds no route and no
 *  permission.
 *
 *  The formats and the locales are the ones the HR print routes know (`print_format/1` knows pdf and
 *  docx, `print_lang/1` knows ru and kk): every HR document is a PDF and a Word file, in Russian and in
 *  Kazakh, and English is never offered. The name of a document comes from the catalogue of the module
 *  that owns it (`hrMessages.ts`, the ids of `hrPrint.ts::CARD_PRINT_FORMS`).
 *
 *  The TEN empty forms of the kinds (BP-HR-21) are the forms of the orders: one entry per template, so a
 *  dismissal order has one per type (`hrPrint.ts::EMPTY_PRINT_FORMS`). The name of an entry is the
 *  catalogue label of its kind, and the label of the type after it for a dismissal -- the wording the
 *  menu of today groups them with. The empty form carries no order data, so it needs no order: the
 *  route takes the kind (and the type of a dismissal) and answers the file.
 */
import type { PrintDocument } from '@/components/ui/PrintPreviewDialog'
import type { PrintCapabilities } from '@/hooks/useHrPrintLanguages'
import { hrApi } from './hr.api'
import { CARD_PRINT_FORMS, EMPTY_PRINT_FORMS, type PrintFormat, type PrintLang } from './hrPrint'

/** The formats of the HR print routes: `print_format/1` knows these two. */
const FORMATS: PrintFormat[] = ['pdf', 'docx']

/** The languages of the HR print routes: `print_lang/1` knows Russian and Kazakh only. */
const LOCALES: PrintLang[] = ['ru', 'kk']

/** Which print of the card documents the screen offers: the empty one (no card) or the filled one. */
export type CardPrintMode = 'empty' | 'filled'

/** The language of the shared dialog is a plain string; the HR routes know Russian and Kazakh only. */
function langOf(locale: string): PrintLang {
  return locale === 'kk' ? 'kk' : 'ru'
}

/** The six card documents of a screen, in the shape the shared print action reads them.
 *
 *  The third argument carries two things, and the mode says which: the card of the employee
 *  (mode 'filled') or the languages that come out of ONE file (mode 'empty', which has no card
 *  to read). The implementation takes one argument in two meanings, so its type is the union of
 *  the two; the overloads above keep the callers honest. */
export function cardPrintDocuments(
  t: (id: string) => string,
  mode: 'empty',
  capabilities?: PrintCapabilities,
): PrintDocument[]
export function cardPrintDocuments(
  t: (id: string) => string,
  mode: 'filled',
  cardId: string,
  signerNotice?: (header: string) => string | null,
  capabilities?: PrintCapabilities,
): PrintDocument[]
export function cardPrintDocuments(
  t: (id: string) => string,
  mode: CardPrintMode,
  cardIdOrCapabilities?: string | PrintCapabilities,
  signerNotice?: (header: string) => string | null,
  capabilities: PrintCapabilities = {},
): PrintDocument[] {
  const isCard = typeof cardIdOrCapabilities === 'string'
  const cardId = mode === 'filled' && isCard ? cardIdOrCapabilities : undefined
  const shared: PrintCapabilities = isCard ? capabilities : (cardIdOrCapabilities ?? {})
  const read =
    mode === 'empty'
      ? (form: string, format: PrintFormat, lang: PrintLang) => hrApi.printEmptyCardForm(form, format, lang)
      : (form: string, format: PrintFormat, lang: PrintLang) => {
          if (cardId == null) throw new Error('the filled print of a card document needs the card')
          return hrApi.printCardForm(cardId, form, format, lang).then(answer => {
            // T-5366: the signer of the contract or the notice may have to be warned about.
            const header = answer.headers?.get('x-letflow-hr-signer-warning')
            return header && signerNotice ? { ...answer, notice: signerNotice(header) } : answer
          })
        }
  return CARD_PRINT_FORMS.map(form => ({
    id: form.id,
    name: t(form.messageId),
    formats: [...FORMATS],
    locales: [...LOCALES],
    // T-5464: the languages that come out of ONE file (the labour contract is one Word file
    // with a Kazakh and a Russian column). The server says which; the dialog asks no language
    // when the paper does not change with it.
    sharedLocales: shared[form.id],
    fetch: (format, locale) => read(form.id, format, langOf(locale)),
  }))
}

/** The ten empty forms of the orders, in the shape the shared print action reads them (BP-HR-21).
 *
 *  The name of a form is the catalogue label of its kind; a dismissal order has one template per type,
 *  so its entry names the kind and the type after it -- the wording the menu of today groups them with
 *  (`HrOrdersPage.tsx`, the title of the group). The type travels with EVERY call of the route: the
 *  server refuses the empty form of a dismissal without it. */
export function emptyOrderPrintDocuments(t: (id: string) => string): PrintDocument[] {
  return EMPTY_PRINT_FORMS.map(form => ({
    id: form.id,
    name: form.type
      ? `${t(`hr.orders.kind.${form.kind}`)}: ${t(`hr.dismissal.type.${form.type}`)}`
      : t(`hr.orders.kind.${form.kind}`),
    formats: [...FORMATS],
    locales: [...LOCALES],
    fetch: (format, locale) => hrApi.printEmptyOrder(form.kind, format, langOf(locale), form.type),
  }))
}
