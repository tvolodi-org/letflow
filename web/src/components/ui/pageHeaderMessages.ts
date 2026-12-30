/** Words of the page header (T-5428, platform rule 29): the name of the "⋯" menu of the further actions.
 *  The kk text is a machine draft until a speaker checks it. */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface PageHeaderMessages {
  /** The name of the "⋯" button and of its popup: what else the header can do. */
  more: string
}

export const pageHeaderMessages: Record<UiLocale, PageHeaderMessages> = {
  en: { more: 'More actions' },
  ru: { more: 'Ещё действия' },
  kk: { more: 'Толығы әрекеттер' },
}
