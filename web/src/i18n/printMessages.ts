/** printMessages — the fixed strings of the shared print helper (REQ-943 criterion 5), en/ru/kk. The pattern
 *  of a shared piece with a catalogue of its own (`dictionaryPickerMessages.ts`): the notice of the print
 *  helper reads its words here and never from the catalogue of the module that prints. The kk wording is a
 *  machine draft: a native speaker checks it (the same note as navMessages.ts). */
import { type UiLocale } from '@/i18n/uiLocaleStore'

type Triple = readonly [en: string, ru: string, kk: string]

const UI = {
  'print.template.wordOnly': [
    "This form uses your company's own template and prints as Word (.docx) only.",
    'Эта форма печатается по шаблону вашей организации, только в Word (.docx).',
    'Бұл нысан ұйымыңыздың үлгісі бойынша тек Word (.docx) түрінде басылады.',
  ],
  'print.template.saveWord': ['Save Word (.docx)', 'Сохранить Word (.docx)', 'Word (.docx) сақтау'],
  'print.template.fallback.standard': [
    'Your own template is out of date; the standard layout was printed.',
    'Ваш шаблон устарел; напечатан стандартный макет.',
    'Сіздің үлгіңіз ескірген; стандартты макет басылды.',
  ],
} as const satisfies Record<string, Triple>

export type PrintMessageId = keyof typeof UI

const INDEX: Record<UiLocale, 0 | 1 | 2> = { en: 0, ru: 1, kk: 2 }

/** A message of the print catalogue in the given language. The language is an argument, not a hook:
 *  the notice of the print helper is a pure function of the answer and of the language. */
export function printMessage(id: PrintMessageId, locale: UiLocale): string {
  return UI[id][INDEX[locale] ?? 0]
}

/** The catalogue as flat per-locale records, for the catalogue completeness test. */
export const printMessages: Record<UiLocale, Record<string, string>> = {
  en: Object.fromEntries(Object.entries(UI).map(([k, v]) => [k, v[0]])),
  ru: Object.fromEntries(Object.entries(UI).map(([k, v]) => [k, v[1]])),
  kk: Object.fromEntries(Object.entries(UI).map(([k, v]) => [k, v[2]])),
}
