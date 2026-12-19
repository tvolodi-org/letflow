/** dictionaryPickerMessages — the fixed strings of `DictionaryPicker` (T-4774), en/ru/kk. The kk wording is a
 *  machine draft: a native speaker checks it (the same note as navMessages.ts). */
import { useUiLocale, type UiLocale } from '@/i18n/uiLocaleStore'

type Triple = readonly [en: string, ru: string, kk: string]

const UI = {
  placeholder: ['Search by name or code', 'Поиск по названию или коду', 'Атау немесе код бойынша іздеу'],
  clear: ['Clear the value', 'Очистить значение', 'Мәнді тазалау'],
  empty: ['Nothing found for this search.', 'По этому запросу ничего не найдено.', 'Бұл сұраныс бойынша ештеңе табылмады.'],
  loading: ['Loading values…', 'Загрузка значений…', 'Мәндер жүктелуде…'],
  loadError: ['The values could not be loaded.', 'Не удалось загрузить значения.', 'Мәндерді жүктеу мүмкін болмады.'],
  hidden: ['hidden', 'скрыто', 'жасырылған'],
  unmatched: ['unmatched: {text}', 'не сопоставлено: {text}', 'сәйкес келмейді: {text}'],
} as const satisfies Record<string, Triple>

export type DictionaryPickerMessageId = keyof typeof UI

const INDEX: Record<UiLocale, 0 | 1 | 2> = { en: 0, ru: 1, kk: 2 }

/** A message of the picker in the UI language; `{text}` is replaced by `values.text`. */
export function useDictionaryPickerMessage(): (id: DictionaryPickerMessageId, values?: { text: string }) => string {
  const locale = useUiLocale()
  return (id, values) => {
    const raw = UI[id][INDEX[locale] ?? 0]
    return values ? raw.replace('{text}', values.text) : raw
  }
}

/** The catalogue as flat per-locale records, for the catalogue completeness test. */
export const dictionaryPickerMessages: Record<UiLocale, Record<string, string>> = {
  en: Object.fromEntries(Object.entries(UI).map(([k, v]) => [`dictionaryPicker.${k}`, v[0]])),
  ru: Object.fromEntries(Object.entries(UI).map(([k, v]) => [`dictionaryPicker.${k}`, v[1]])),
  kk: Object.fromEntries(Object.entries(UI).map(([k, v]) => [`dictionaryPicker.${k}`, v[2]])),
}
