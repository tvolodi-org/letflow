/** Fixed strings of the layout and feedback components (NOTES.md rule 4: en, ru, kk).
 *  Consumers may override each string through a prop; these are the defaults.
 *
 *  The kk words of the empty states are a machine draft, like the other kk words of the
 *  tree: a native speaker checks them (the same note as navMessages.ts). */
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
  | 'emptyNoneTitle'
  | 'emptyNoneText'
  | 'emptyNoMatchTitle'
  | 'emptyNoMatchText'
  | 'emptyNothingSelectedTitle'
  | 'emptyNothingSelectedText'
  | 'emptyPrerequisiteTitle'
  | 'diffOld'
  | 'diffNew'
  | 'diffNoChanges'
  | 'invalidJson'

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
    emptyNoneTitle: 'No records yet',
    emptyNoneText: 'Create the first record and it will show here.',
    emptyNoMatchTitle: 'Nothing found',
    emptyNoMatchText: 'No record matches the search.',
    emptyNothingSelectedTitle: 'Nothing selected',
    emptyNothingSelectedText: 'Choose a record in the list, or create a new one.',
    emptyPrerequisiteTitle: 'A required record is missing',
    diffOld: 'Before',
    diffNew: 'After',
    diffNoChanges: 'No structured field changes for this entry.',
    invalidJson: 'Invalid JSON',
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
    emptyNoneTitle: 'Записей пока нет',
    emptyNoneText: 'Создайте первую запись, и она появится здесь.',
    emptyNoMatchTitle: 'Ничего не найдено',
    emptyNoMatchText: 'Поиску не отвечает ни одна запись.',
    emptyNothingSelectedTitle: 'Ничего не выбрано',
    emptyNothingSelectedText: 'Выберите запись в списке или создайте новую.',
    emptyPrerequisiteTitle: 'Нужна запись, которой нет',
    diffOld: 'До',
    diffNew: 'После',
    diffNoChanges: 'Для этой записи нет структурных изменений полей.',
    invalidJson: 'Недопустимый JSON',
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
    emptyNoneTitle: 'Жазбалар әзірге жоқ',
    emptyNoneText: 'Алғашқы жазбаны жасаңыз, ол осында көрінеді.',
    emptyNoMatchTitle: 'Ештеңе табылмады',
    emptyNoMatchText: 'Іздеуге жауап берет жазба жоқ.',
    emptyNothingSelectedTitle: 'Ештеңе таңдалмаған',
    emptyNothingSelectedText: 'Тізімнен жазбаны таңдаңыз немесе жаңасын жасаңыз.',
    emptyPrerequisiteTitle: 'Қажет жазба жоқ',
    diffOld: 'Бұрынғы',
    diffNew: 'Кейінгі',
    diffNoChanges: 'Бұл жазбада өрістердің құрылымдық өзгерісі жоқ.',
    invalidJson: 'Жарамсыз JSON',
  },
}

export function useUiMessages(locale?: EntitiesUiLocale): Record<UiMessageId, string> {
  const current = useUiLocale()
  return uiMessages[locale ?? current]
}
