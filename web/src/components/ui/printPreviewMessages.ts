/** printPreviewMessages — the fixed strings of the shared print action (`PrintPreviewDialog.tsx`,
 *  REQ-938, T-5097), en/ru/kk. The pattern of a shared component with a catalogue of its own
 *  (`dictionaryPickerMessages.ts`): the component reads its own words here and never from the
 *  catalogue of the module that uses it (the name of a document comes from the module that owns it).
 *  The kk wording is a machine draft: a native speaker checks it (the same note as navMessages.ts). */
import { useUiLocale, type UiLocale } from '@/i18n/uiLocaleStore'

type Triple = readonly [en: string, ru: string, kk: string]

const UI = {
  savePdf: ['Save PDF', 'Сохранить PDF', 'PDF сақтау'],
  saveWord: ['Save Word (.docx)', 'Сохранить Word (.docx)', 'Word (.docx) сақтау'],
  print: ['Print', 'Печать', 'Басып шығару'],
  language: ['Language', 'Язык', 'Тіл'],
  wordOnly: [
    'This form prints as Word (.docx) only.',
    'Эта форма печатается только в Word (.docx).',
    'Бұл форма тек Word (.docx) түрінде басылып шығады.',
  ],
  search: ['Search a document', 'Поиск документа', 'Құжат іздеу'],
  loading: ['Loading the preview…', 'Загрузка предпросмотра…', 'Алдын ала қарау жүктелуде…'],
  close: ['Close', 'Закрыть', 'Жабу'],
  retry: ['Try again', 'Повторить', 'Қайта көріңіз'],
  loadError: ['The document could not be loaded.', 'Не удалось загрузить документ.', 'Құжатты жүктеу мүмкін болмады.'],
  ownTemplateLine: [
    'This PDF is the standard layout; your own template is in the Word file.',
    'Этот PDF — стандартный макет; ваш собственный шаблон — в файле Word.',
    'Бұл PDF – стандартты макет; өз үлгіңіз Word файлында.',
  ],
  noResults: ['No document matches this search.', 'Ни один документ не найден по этому запросу.', 'Бұл сұранысқа сәйкес құжат табылмады.'],
} as const satisfies Record<string, Triple>

export type PrintPreviewMessageId = keyof typeof UI

const INDEX: Record<UiLocale, 0 | 1 | 2> = { en: 0, ru: 1, kk: 2 }

/** A message of the print action in the UI language. */
export function usePrintPreviewMessage(): (id: PrintPreviewMessageId) => string {
  const locale = useUiLocale()
  return (id) => UI[id][INDEX[locale] ?? 0]
}

/** The catalogue as flat per-locale records, for the catalogue completeness test. */
export const printPreviewMessages: Record<UiLocale, Record<string, string>> = {
  en: Object.fromEntries(Object.entries(UI).map(([k, v]) => [`printPreview.${k}`, v[0]])),
  ru: Object.fromEntries(Object.entries(UI).map(([k, v]) => [`printPreview.${k}`, v[1]])),
  kk: Object.fromEntries(Object.entries(UI).map(([k, v]) => [`printPreview.${k}`, v[2]])),
}
