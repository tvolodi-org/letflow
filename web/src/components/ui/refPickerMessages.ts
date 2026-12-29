/** refPickerMessages — the fixed strings of `RefPicker` (REQ-964), en/ru/kk. The kk wording is a
 *  machine draft: a native speaker checks it (the same note as dictionaryPickerMessages.ts).
 *
 *  The words of the loading state, of the load error and of the busy server are the SHARED words of the
 *  platform (uiMessages.ts): this file CARRIES them (their values are the platform's own) so that the
 *  picker reads every word of its popup in one place, and the picker writes no word of its own for a
 *  state the platform owns (the rule of the empty states, REQ-959). The words of the placeholder, of the
 *  clear actions, of the unmatched value, of the partial list and of the accessible name are the
 *  picker's own: the glossary (docs/glossary-ui.md) carries no word for 'search' and none for 'clear'
 *  today. */
import { useUiLocale, type UiLocale } from '@/i18n/uiLocaleStore'
import { uiMessages } from './uiMessages'

type Triple = readonly [en: string, ru: string, kk: string]

const UI = {
  placeholder: ['Search by name or code', 'Поиск по названию или коду', 'Атау немесе код бойынша іздеу'],
  clear: ['Clear the value', 'Очистить значение', 'Мәнді тазалау'],
  clearSearch: ['Clear the search', 'Очистить поиск', 'Іздеуді тазарту'],
  loading: [uiMessages.en.loadingContent, uiMessages.ru.loadingContent, uiMessages.kk.loadingContent],
  loadError: [uiMessages.en.loadError, uiMessages.ru.loadError, uiMessages.kk.loadError],
  serverBusy: [uiMessages.en.serverBusy, uiMessages.ru.serverBusy, uiMessages.kk.serverBusy],
  partial: ['Only the first rows are shown. Narrow the search.', 'Показаны только первые строки. Уточните поиск.', 'Тек бірінші жолдар көрсетілген. Іздеуді нақтылаңыз.'],
  unmatched: ['unmatched: {text}', 'не сопоставлено: {text}', 'сәйкес келмейді: {text}'],
  nothingToChoose: ['There is nothing to choose yet.', 'Пока нечего выбирать.', 'Әзірге таңдайтын ештеңе жоқ.'],
  accessibleName: ['Reference picker', 'Выбор значения', 'Мәнді таңдау'],
} as const satisfies Record<string, Triple>

export type RefPickerMessageId = keyof typeof UI

const INDEX: Record<UiLocale, 0 | 1 | 2> = { en: 0, ru: 1, kk: 2 }

/** A message of the picker in the UI language; `{text}` is replaced by `values.text`. */
export function useRefPickerMessage(): (id: RefPickerMessageId, values?: { text: string }) => string {
  const locale = useUiLocale()
  return (id, values) => {
    const raw = UI[id][INDEX[locale] ?? 0]
    return values ? raw.replace('{text}', values.text) : raw
  }
}

/** The catalogue as flat per-locale records, for the catalogue completeness test. */
export const refPickerMessages: Record<UiLocale, Record<string, string>> = {
  en: Object.fromEntries(Object.entries(UI).map(([k, v]) => [`refPicker.${k}`, v[0]])),
  ru: Object.fromEntries(Object.entries(UI).map(([k, v]) => [`refPicker.${k}`, v[1]])),
  kk: Object.fromEntries(Object.entries(UI).map(([k, v]) => [`refPicker.${k}`, v[2]])),
}
