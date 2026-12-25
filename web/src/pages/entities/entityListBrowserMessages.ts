/** Texts of the entity list browser, per UI language (T-5193, GUI audit F31).
 *
 *  Local on purpose: the screen had no catalogue of its own, and the `entities.*` ids of
 *  `web/src/i18n/entitiesMessages.ts` are mirrored into `priv/labels/entities_defaults.json`
 *  (the tenant label overrides, `web/src/i18n/__tests__/entitiesDefaultsDrift.test.ts`), a file
 *  this task does not touch. The shared words of the platform (Save, Cancel, Close, Delete, the
 *  pager) are NOT here: they come from the glossary (`web/src/i18n/glossary.ts`).
 *  The kk texts are machine drafts until the owner's native check (docs/assets/i18n-gaps.md). */
import { useUiLocale, type UiLocale } from '@/i18n/uiLocaleStore'

export interface EntityListBrowserMessages {
  /** {entityType} is the entity type of the route (`/entities/:entityType`). */
  title: string
  filters: string
  sortBy: string
  sortAsc: string
  sortDesc: string
  /** The empty option of the sort control. */
  sortNone: string
  pageSize: string
  pageSizeTooLarge: string
  empty: string
  search: string
  searching: string
  /** The last line of the error banner when the server sends no readable detail. */
  errorGeneric: string
}

export const entityListBrowserMessages: Record<UiLocale, EntityListBrowserMessages> = {
  en: {
    title: 'Browse: {entityType}',
    filters: 'Filters',
    sortBy: 'Sort by',
    sortAsc: 'Ascending',
    sortDesc: 'Descending',
    sortNone: '(none)',
    pageSize: 'Page size',
    pageSizeTooLarge: 'Page size is too large (maximum: 200). Choose a smaller value.',
    empty: 'No records found.',
    search: 'Search',
    searching: 'Searching…',
    errorGeneric: 'An error occurred',
  },
  ru: {
    title: 'Обзор: {entityType}',
    filters: 'Фильтры',
    sortBy: 'Сортировка',
    sortAsc: 'По возрастанию',
    sortDesc: 'По убыванию',
    sortNone: '(нет)',
    pageSize: 'Размер страницы',
    pageSizeTooLarge: 'Размер страницы слишком большой (максимум: 200). Выберите меньшее значение.',
    empty: 'Записи не найдены.',
    search: 'Поиск',
    searching: 'Поиск…',
    errorGeneric: 'Произошла ошибка',
  },
  kk: {
    title: 'Шолу: {entityType}',
    filters: 'Сүзгілер',
    sortBy: 'Сұрыптау',
    sortAsc: 'Өсу бойынша',
    sortDesc: 'Кему бойынша',
    sortNone: '(жоқ)',
    pageSize: 'Бет өлшемі',
    pageSizeTooLarge: 'Бет өлшемі тым үлкен (максимум: 200). Кіші мәнді таңдаңыз.',
    empty: 'Жазбалар табылмады.',
    search: 'Іздеу',
    searching: 'Іздеу…',
    errorGeneric: 'Қате орын алды',
  },
}

/** Fills the `{name}` placeholders of a text of this catalogue (the pattern of `fillGroups`). */
export function fillEntityListBrowser(
  template: string,
  vars: Record<string, string | number>,
): string {
  return template.replace(/\{(\w+)\}/g, (_, k: string) => String(vars[k] ?? ''))
}

/** The texts of this catalogue in the current UI language (the pattern of `useGlossary`). */
export function useEntityListBrowserTexts(): EntityListBrowserMessages {
  return entityListBrowserMessages[useUiLocale()]
}
