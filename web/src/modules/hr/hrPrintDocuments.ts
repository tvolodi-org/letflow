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
 */
import type { PrintDocument } from '@/components/ui/PrintPreviewDialog'
import { hrApi } from './hr.api'
import { CARD_PRINT_FORMS, type PrintFormat, type PrintLang } from './hrPrint'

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

/** The six card documents of a screen, in the shape the shared print action reads them. */
export function cardPrintDocuments(t: (id: string) => string, mode: 'empty'): PrintDocument[]
export function cardPrintDocuments(t: (id: string) => string, mode: 'filled', cardId: string): PrintDocument[]
export function cardPrintDocuments(
  t: (id: string) => string,
  mode: CardPrintMode,
  cardId?: string,
): PrintDocument[] {
  const read =
    mode === 'empty'
      ? (form: string, format: PrintFormat, lang: PrintLang) => hrApi.printEmptyCardForm(form, format, lang)
      : (form: string, format: PrintFormat, lang: PrintLang) => {
          if (cardId == null) throw new Error('the filled print of a card document needs the card')
          return hrApi.printCardForm(cardId, form, format, lang)
        }
  return CARD_PRINT_FORMS.map(form => ({
    id: form.id,
    name: t(form.messageId),
    formats: [...FORMATS],
    locales: [...LOCALES],
    fetch: (format, locale) => read(form.id, format, langOf(locale)),
  }))
}
