/** Words of the filter bar (T-5428, platform rule 29c): the button that opens the filters of a phone,
 *  the title of its sheet and the "Show" that closes it. The kk text is a machine draft until a
 *  speaker checks it. */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface FilterBarMessages {
  /** The button of a phone: "Filters", with the number of the active ones. */
  filters: string
  /** The title of the sheet and the name of the button that opens it. */
  title: string
  /** The button that closes the sheet: the filters act at once, as on the desktop. */
  show: string
}

export const filterBarMessages: Record<UiLocale, FilterBarMessages> = {
  en: { filters: 'Filters', title: 'Filters', show: 'Show' },
  ru: { filters: 'Фильтры', title: 'Фильтры', show: 'Показать' },
  kk: { filters: 'Сүзгілер', title: 'Сүзгілер', show: 'Көрсету' },
}
