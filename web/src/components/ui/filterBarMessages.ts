/** Words of the filter bar (T-5428, platform rule 29c): the button that opens the filters of a phone,
 *  the title of its sheet, the "Show" that closes it and the names of the two actions of the bar
 *  ("Clear filters" and the name of the button that removes a chip). The kk text is a machine draft
 *  until a speaker checks it. */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface FilterBarMessages {
  /** The button of a phone: "Filters", with the number of the active ones. */
  filters: string
  /** The title of the sheet and the name of the button that opens it. */
  title: string
  /** The button that closes the sheet: the filters act at once, as on the desktop. */
  show: string
  /** The action that clears every active filter. */
  clear: string
  /** The name of the button that removes one active filter (it is the accessible name of the chip). */
  remove: string
}

export const filterBarMessages: Record<UiLocale, FilterBarMessages> = {
  en: { filters: 'Filters', title: 'Filters', show: 'Show', clear: 'Clear filters', remove: 'Remove filter' },
  ru: { filters: 'Фильтры', title: 'Фильтры', show: 'Показать', clear: 'Очистить фильтры', remove: 'Убрать фильтр' },
  kk: { filters: 'Сүзгілер', title: 'Сүзгілер', show: 'Көрсету', clear: 'Сүзгілерді тазарту', remove: 'Сүзгіні алып тастау' },
}
