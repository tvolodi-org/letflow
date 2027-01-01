/** glossary.ts — the shared UI terms of the platform in en/ru/kk (T-5105).
 *
 *  One source for the words that several screens share: the pager, the common buttons, the
 *  status words of the process definitions, the instances and the tasks, and the words of the
 *  Groups, Webhooks, Print templates, user detail and module lifecycle screens. A screen takes a
 *  word from here and never writes a translation of its own — that is the rule of the platform
 *  design system (rule 17 of `letflow-design/platform/NOTES.md`): one glossary, one word per term.
 *
 *  The reference page is `docs/glossary-ui.md`; the test `web/src/__tests__/glossary-ui.test.ts`
 *  holds this code to that page, so the two cannot drift apart. The `kk` texts are machine
 *  drafts until the owner's native check (see `docs/assets/i18n-gaps.md`).
 */
import { useMemo } from 'react'
import { useUiLocale, type UiLocale } from '@/i18n/uiLocaleStore'

export type GlossaryKey =
  | 'pager.showing'
  | 'pager.of'
  | 'pager.previous'
  | 'pager.next'
  | 'pager.page'
  | 'pager.itemsPerPage'
  | 'pager.pages'
  | 'action.save'
  | 'action.cancel'
  | 'action.close'
  | 'action.delete'
  | 'action.create'
  | 'action.add'
  | 'action.retry'
  | 'action.refresh'
  | 'action.advanced'
  | 'common.yes'
  | 'common.no'
  | 'common.field'
  | 'status.draft'
  | 'status.active'
  | 'status.deprecated'
  | 'status.archived'
  | 'status.completed'
  | 'status.cancelled'
  | 'status.error'
  | 'status.pending'
  | 'common.candidate'
  | 'common.exam'
  | 'common.score'
  | 'admin.group'
  | 'admin.groups'
  | 'admin.member'
  | 'admin.members'
  | 'admin.role'
  | 'admin.user'
  | 'admin.subscription'
  | 'admin.eventType'
  | 'admin.eventTypes'
  | 'admin.targetAddress'
  | 'admin.targetUrl'
  | 'admin.template'
  | 'admin.layout'
  | 'admin.version'
  | 'admin.locale'
  | 'admin.typeKey'
  | 'admin.moduleId'
  | 'admin.reasonOptional'
  | 'org.unit'
  | 'common.help'
  | 'help.closeHelp'
  | 'form.selectOption'
  | 'common.company'
  | 'nav.runningProcesses'
  | 'common.storagePlace'
  | 'action.download'
  | 'action.upload'

/** The words of the glossary, one row per term and one language per cell. */
export const GLOSSARY: Record<GlossaryKey, Record<UiLocale, string>> = {
  'pager.showing': { en: 'Showing', ru: 'Показано', kk: 'Көрсетілген' },
  'pager.of': { en: 'of', ru: 'из', kk: 'ішінен' },
  'pager.previous': { en: 'Previous', ru: 'Назад', kk: 'Артқа' },
  'pager.next': { en: 'Next', ru: 'Вперёд', kk: 'Алға' },
  'pager.page': { en: 'page', ru: 'страница', kk: 'бет' },
  'pager.itemsPerPage': { en: 'Items per page', ru: 'Записей на странице', kk: 'Беттегі жазбалар' },
  'pager.pages': { en: 'Pages', ru: 'Страницы', kk: 'Беттер' },
  'action.save': { en: 'Save', ru: 'Сохранить', kk: 'Сақтау' },
  'action.cancel': { en: 'Cancel', ru: 'Отмена', kk: 'Болдырмау' },
  'action.close': { en: 'Close', ru: 'Закрыть', kk: 'Жабу' },
  'action.delete': { en: 'Delete', ru: 'Удалить', kk: 'Жою' },
  'action.create': { en: 'Create', ru: 'Создать', kk: 'Жасау' },
  'action.add': { en: 'Add', ru: 'Добавить', kk: 'Қосу' },
  'action.retry': { en: 'Retry', ru: 'Повторить', kk: 'Қайталау' },
  // The button that loads the current version of a record again (T-5194): the stale-version surface.
  'action.refresh': { en: 'Refresh', ru: 'Обновить', kk: 'Жаңарту' },
  'action.advanced': { en: 'Advanced', ru: 'Дополнительно', kk: 'Қосымша' },
  // The answer to a boolean cell of a table (T-5193): the list browser shows a boolean field as
  // yes or no, and the catalogues that already carried the pair (`entities.crud.boolean.yes`,
  // `timeCodes.yes`, `hr.card.flag.yes`) use these words. The platform keeps one word per term.
  'common.yes': { en: 'Yes', ru: 'Да', kk: 'Иә' },
  'common.no': { en: 'No', ru: 'Нет', kk: 'Жоқ' },
  // The column header of a table of fields (T-5194): the conflict resolver and the diff view.
  'common.field': { en: 'Field', ru: 'Поле', kk: 'Өріс' },
  // The English cell of a status row is the token the platform shows in English (`ACTIVE`,
  // `DRAFT`, ...): the status pill has always printed the token, and the English screen keeps
  // that word. The Russian and Kazakh cells are the translated words.
  'status.draft': { en: 'DRAFT', ru: 'Черновик', kk: 'Жоба' },
  'status.active': { en: 'ACTIVE', ru: 'Активно', kk: 'Белсенді' },
  'status.deprecated': { en: 'DEPRECATED', ru: 'Устарело', kk: 'Ескірген' },
  'status.archived': { en: 'ARCHIVED', ru: 'В архиве', kk: 'Мұрағатталған' },
  'status.completed': { en: 'COMPLETED', ru: 'Завершено', kk: 'Аяқталды' },
  'status.cancelled': { en: 'CANCELLED', ru: 'Отменено', kk: 'Болдырылмады' },
  'status.error': { en: 'ERROR', ru: 'Ошибка', kk: 'Қате' },
  'status.pending': { en: 'PENDING', ru: 'Ожидает', kk: 'Күтілуде' },
  // The three words of the certificate check page (T-5195): other catalogues already carry them
  // with these translations (the candidate term, the exam field, the exam result column).
  'common.candidate': { en: 'Candidate', ru: 'Кандидат', kk: 'Үміткер' },
  'common.exam': { en: 'Exam', ru: 'Экзамен', kk: 'Емтихан' },
  'common.score': { en: 'Score', ru: 'Результат', kk: 'Нәтиже' },
  'admin.group': { en: 'Group', ru: 'Группа', kk: 'Топ' },
  // The plural of the group term: the title of the Groups screen (T-5107). The singular is the word of
  // one group; the screen that lists them needs the plural, and the platform keeps one word per term.
  'admin.groups': { en: 'Groups', ru: 'Группы', kk: 'Топтар' },
  'admin.member': { en: 'Member', ru: 'Участник', kk: 'Мүше' },
  'admin.members': { en: 'Members', ru: 'Участники', kk: 'Мүшелер' },
  'admin.role': { en: 'Role', ru: 'Роль', kk: 'Рөл' },
  'admin.user': { en: 'User', ru: 'Пользователь', kk: 'Пайдаланушы' },
  'admin.subscription': { en: 'Subscription', ru: 'Подписка', kk: 'Жазылым' },
  'admin.eventType': { en: 'Event type', ru: 'Тип события', kk: 'Оқиға түрі' },
  // The plural of the event-type term: the column header and the group of the create form of the Webhooks
  // screen (T-5108). The singular stays the word of one event type.
  'admin.eventTypes': { en: 'Event types', ru: 'Типы событий', kk: 'Оқиға түрлері' },
  'admin.targetAddress': { en: 'Target address', ru: 'Адрес назначения', kk: 'Тағу адресі' },
  // The term of the target field of a webhook subscription (T-5108): the field holds the URL the events are
  // sent to, so the word is the one of the URL; `admin.targetAddress` stays the word of an address.
  'admin.targetUrl': { en: 'Target URL', ru: 'URL назначения', kk: 'Тағу URL' },
  'admin.template': { en: 'Template', ru: 'Шаблон', kk: 'Үлгі' },
  'admin.layout': { en: 'Layout', ru: 'Макет', kk: 'Беттесу' },
  'admin.version': { en: 'Version', ru: 'Версия', kk: 'Нұсқа' },
  'admin.locale': { en: 'Locale', ru: 'Язык', kk: 'Тіл' },
  'admin.typeKey': { en: 'Type key', ru: 'Ключ типа', kk: 'Тип түіні' },
  // The identifier of a module (T-5192): the module rollout screen, the module lifecycle screen and
  // the reactivate form all name it, so the platform keeps one word for it.
  'admin.moduleId': { en: 'Module id', ru: 'Идентификатор модуля', kk: 'Модуль идентификаторы' },
  // The optional reason of a write (T-5192): the install form of a module, the deactivate dialog of
  // a user and the maintenance plan all ask for it with the same words.
  'admin.reasonOptional': { en: 'Reason (optional)', ru: 'Причина (необязательно)', kk: 'Себебі (міндетті емес)' },
  // The unit of the company structure (T-5127, `org_unit`): one word per language on every screen. The unit
  // of measure is another term and keeps its own words ("Ед. изм.", "Өлшем бірлігі").
  'org.unit': { en: 'department', ru: 'подразделение', kk: 'бөлімше' },
  // The help affordance (T-5196): the help button of a screen. The core, assets and stock help catalogues carry
  // the same word for their "Help" link.
  'common.help': { en: 'Help', ru: 'Справка', kk: 'Анықтама' },
  // The close control of the help panel (T-5196). A row of its own: the Kazakh verb goes last, so the phrase
  // is not composed from `action.close` and `common.help`.
  'help.closeHelp': { en: 'Close help', ru: 'Закрыть справку', kk: 'Анықтаманы жабу' },
  // The blank option of a select field of the form field factory (T-5196).
  'form.selectOption': { en: 'Select option', ru: 'Выберите значение', kk: 'Мәнді таңдаңыз' },
  // The words the GUI audit of 29 Dec 2026 decided (T-5435). The owner and a native Kazakh speaker
  // settled them; the screens take them from here, so one place holds one word.
  /** The company (the tenant of the platform, seen by the people of the company). */
  'common.company': { en: 'company', ru: 'компания', kk: 'компания' },
  /** The processes that are running: the entry of the menu and the title of the list of the processes. */
  'nav.runningProcesses': { en: 'Running processes', ru: 'Запущенные процессы', kk: 'Іске қосылған процестер' },
  /** The place where things are kept: storage place / место хранения / сақтау орыны (the owner, 1 Jan 2027).
   *  The stock, the codes, the catalogue and the tasks say it; the asset screens say "place" (an asset stands
   *  in an office or a hall too), and the module of the places is called "Storage places" after its entry in
   *  the menu. */
  'common.storagePlace': { en: 'storage place', ru: 'место хранения', kk: 'сақтау орны' },
  /** The two words the Kazakh of the official forms confused: to take a file and to give a file. */
  'action.download': { en: 'Download', ru: 'Скачать', kk: 'Жүктеп алу' },
  'action.upload': { en: 'Upload', ru: 'Загрузить', kk: 'Жүктеп салу' },
}

/** The words of the glossary in the current UI language (the pattern of `useUiMessages`). */
export function useGlossary(locale?: UiLocale): Record<GlossaryKey, string> {
  const current = useUiLocale()
  const active = locale ?? current
  return useMemo(() => {
    const words = {} as Record<GlossaryKey, string>
    for (const key of Object.keys(GLOSSARY) as GlossaryKey[]) {
      words[key] = GLOSSARY[key][active]
    }
    return words
  }, [active])
}
