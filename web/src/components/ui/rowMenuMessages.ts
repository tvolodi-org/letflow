/** Texts of the shared row menu (T-5434), en/ru/kk. {row} names the record of the row. The kk text is a machine draft
 *  until a speaker checks it. */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface RowMenuMessages {
  trigger: string
  /** The reason a busy action is locked: its own request is running. The words are the ones of
   *  the other catalogues of the product ("Working…", `import.busy`). */
  working: string
}

export const rowMenuMessages: Record<UiLocale, RowMenuMessages> = {
  en: { trigger: 'Actions: {row}', working: 'Working…' },
  ru: { trigger: 'Действия: {row}', working: 'Выполняется…' },
  kk: { trigger: 'Әрекеттер: {row}', working: 'Орындалуда…' },
}
