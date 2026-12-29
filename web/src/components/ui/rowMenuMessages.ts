/** Texts of the shared row menu (T-5434), en/ru/kk. {row} names the record of the row. The kk text is a machine draft
 *  until a speaker checks it. */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface RowMenuMessages {
  trigger: string
}

export const rowMenuMessages: Record<UiLocale, RowMenuMessages> = {
  en: { trigger: 'Actions: {row}' },
  ru: { trigger: 'Действия: {row}' },
  kk: { trigger: 'Әрекеттер: {row}' },
}
