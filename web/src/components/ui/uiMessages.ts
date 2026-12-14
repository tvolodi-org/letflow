/** Fixed strings of the layout and feedback components (NOTES.md rule 4: en, ru, kk).
 *  Consumers may override each string through a prop; these are the defaults. */
import type { EntitiesUiLocale } from '@/i18n/entitiesMessages'
import { useUiLocale } from '@/i18n/uiLocaleStore'

export type UiMessageId =
  | 'close'
  | 'dismiss'
  | 'confirm'
  | 'cancel'
  | 'openMenu'
  | 'closeMenu'
  | 'breadcrumb'
  | 'language'
  | 'dropChoose'
  | 'dropOr'
  | 'dropOver'
  | 'replace'
  | 'invalidFile'
  | 'skipLink'
  | 'loadError'
  | 'serverBusy'
  | 'retry'
  | 'loadingContent'
  | 'back'
  | 'moduleNotInstalled'
  | 'moduleNotInstalledLink'

export const uiMessages: Record<EntitiesUiLocale, Record<UiMessageId, string>> = {
  en: {
    close: 'Close',
    dismiss: 'Dismiss notification',
    confirm: 'Confirm',
    cancel: 'Cancel',
    openMenu: 'Open menu',
    closeMenu: 'Close menu',
    breadcrumb: 'Breadcrumb',
    language: 'Language',
    dropChoose: 'choose a file',
    dropOr: 'or',
    dropOver: 'Release to upload',
    replace: 'Replace',
    invalidFile: 'This file cannot be used.',
    skipLink: 'Skip to main content',
    loadError: 'Something went wrong loading this content.',
    serverBusy: 'The server is busy, try again',
    retry: 'Retry',
    loadingContent: 'Loading content',
    back: 'Back to the list',
    moduleNotInstalled: 'Module {module} is not installed for this company. Install it on the Modules screen.',
    moduleNotInstalledLink: 'Open the Modules screen',
  },
  ru: {
    close: 'Закрыть',
    dismiss: 'Скрыть уведомление',
    confirm: 'Подтвердить',
    cancel: 'Отмена',
    openMenu: 'Открыть меню',
    closeMenu: 'Закрыть меню',
    breadcrumb: 'Навигационная цепочка',
    language: 'Язык',
    dropChoose: 'выберите файл',
    dropOr: 'или',
    dropOver: 'Отпустите, чтобы загрузить',
    replace: 'Заменить',
    invalidFile: 'Этот файл нельзя использовать.',
    skipLink: 'Перейти к основному содержимому',
    loadError: 'Не удалось загрузить содержимое.',
    serverBusy: 'Сервер занят, повторите попытку',
    retry: 'Повторить',
    loadingContent: 'Загрузка содержимого',
    back: 'Назад к списку',
    moduleNotInstalled: 'Модуль {module} не установлен для этой компании. Установите его на экране «Модули».',
    moduleNotInstalledLink: 'Открыть экран «Модули»',
  },
  kk: {
    close: 'Жабу',
    dismiss: 'Хабарландыруды жабу',
    confirm: 'Растау',
    cancel: 'Болдырмау',
    openMenu: 'Мәзірді ашу',
    closeMenu: 'Мәзірді жабу',
    breadcrumb: 'Навигация жолы',
    language: 'Тіл',
    dropChoose: 'файлды таңдаңыз',
    dropOr: 'немесе',
    dropOver: 'Жүктеу үшін жіберіңіз',
    replace: 'Ауыстыру',
    invalidFile: 'Бұл файлды қолдануға болмайды.',
    skipLink: 'Негізгі мазмұнға өту',
    loadError: 'Мазмұнды жүктеу кезінде қате шықты.',
    serverBusy: 'Сервер бос емес, қайталап көріңіз',
    retry: 'Қайталау',
    loadingContent: 'Мазмұн жүктелуде',
    back: 'Тізімге оралу',
    moduleNotInstalled: '{module} модулі бұл компания үшін орнатылмаған. Оны «Модульдер» экранында орнатыңыз.',
    moduleNotInstalledLink: '«Модульдер» экранын ашу',
  },
}

export function useUiMessages(locale?: EntitiesUiLocale): Record<UiMessageId, string> {
  const current = useUiLocale()
  return uiMessages[locale ?? current]
}
