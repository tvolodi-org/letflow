/** instancePanelsMessages — the words of the panels of the page of a running process (T-5459).
 *
 *  The panels of the page (the event history, the timeline, the history scrubber, the attachments,
 *  the dependencies and the two dialogs) took their words from the code, so a Russian or a Kazakh
 *  screen showed English sentences. They take them from here now, as the rest of the page does
 *  (`pages/instances/instanceDetailMessages.ts`).
 *
 *  The words are ICU messages: a count follows the plural rules of its language. The kk texts are
 *  machine drafts until the owner's native check (docs/assets/i18n-gaps.md).
 *
 *  The words the platform shares with other screens are NOT written here: the label of the event
 *  type, "Cancel", "Close", "Upload" and "Reason (optional)" come from the glossary
 *  (`i18n/glossary.ts`), so one term keeps one word.
 */
import { useCallback, useMemo } from 'react'
import { useUiLocale, type UiLocale } from '@/i18n/uiLocaleStore'
import { catalogMessage, type CatalogText } from '@/i18n/catalogMessage'

export const INSTANCE_PANELS_LOCALES = ['en', 'ru', 'kk'] as const
export type InstancePanelsLocale = (typeof INSTANCE_PANELS_LOCALES)[number]

type Triple = readonly [en: string, ru: string, kk: string]

const UI: Record<string, Triple> = {
  // --- the filter of the event history ---
  'instances.history.filter.all': ['All types', 'Все типы', 'Барлық түрлер'],
  'instances.history.filter.from': ['From', 'Начало', 'Басталуы'],
  'instances.history.filter.to': ['To', 'Конец', 'Аяқталуы'],
  'instances.history.filter.apply': ['Apply', 'Применить', 'Қолдану'],

  // --- the event history ---
  'instances.history.loading': ['Loading event history…', 'Загрузка истории событий…', 'Оқиға тарихы жүктелуде…'],
  'instances.history.failed': ['Failed to load events.', 'Не удалось загрузить события.', 'Оқиғаларды жүктеу мүмкін болмады.'],
  'instances.history.showing': [
    'Showing {count, plural, one {# event} other {# events}}',
    'Показано {count, plural, one {# событие} few {# события} many {# событий} other {# события}}',
    'Көрсетілген {count, plural, one {# оқиға} other {# оқиға}}',
  ],
  'instances.history.col.type': ['Type', 'Тип', 'Түр'],
  'instances.history.col.actor': ['Actor', 'Автор', 'Орындаушы'],
  'instances.history.col.time': ['Time', 'Время', 'Уақыт'],
  'instances.history.col.payload': ['Payload', 'Данные', 'Деректер'],
  'instances.history.empty': [
    'No events match the current filters.',
    'По текущим фильтрам событий нет.',
    'Ағымдағы сүзгілерге сәйкес оқиға жоқ.',
  ],
  'instances.history.range': ['Range: {from} – {to}', 'Период: {from} – {to}', 'Ауалуы: {from} – {to}'],
  'instances.history.actor.system': ['system', 'система', 'жүйе'],
  'instances.history.payload': ['Payload', 'Данные', 'Деректер'],
  'instances.history.rebind.by': ['By', 'Исполнитель', 'Орындаушы'],
  'instances.history.rebind.reason': ['Reason', 'Причина', 'Себебі'],

  // --- the event words (the code of the event stands beside the word, in small mono) ---
  'instances.event.INSTANCE_STARTED': ['Process started', 'Процесс запущен', 'Процесс іске қосылды'],
  'instances.event.INSTANCE_CANCELLED': ['Process cancelled', 'Процесс отменён', 'Процесс тоқтатылды'],
  'instances.event.INSTANCE_SYS_VARIABLES_SET': [
    'System variables set',
    'Системные переменные заданы',
    'Жүйе айнымалылары белгіленді',
  ],
  'instances.event.INSTANCE_PINS_REBOUND': [
    'Dependencies rebound',
    'Зависимости перепривязаны',
    'Тәуелділіктер қайта байландырылды',
  ],
  'instances.event.NODE_ENTERED': ['Step started', 'Шаг начат', 'Қадам басталды'],
  'instances.event.TASK_COMPLETED': ['Task completed', 'Задача выполнена', 'Тапсырма орындалды'],
  'instances.event.TASK_ENTITY_WRITES_APPLIED': [
    'Record changes applied',
    'Изменения записей применены',
    'Жазба өзгерістері қолданылды',
  ],
  'instances.event.SERVICE_TASK_COMPLETED': [
    'Service task completed',
    'Сервисная задача выполнена',
    'Қызмет тапсырмасы орындалды',
  ],
  'instances.event.SCRIPT_TASK_COMPLETED': [
    'Script task completed',
    'Задача скрипта выполнена',
    'Скрипт тапсырмасы орындалды',
  ],
  'instances.event.SCRIPT_RUN_RECORDED': [
    'Script run recorded',
    'Запуск скрипта записан',
    'Скрипт орындалуы жазылды',
  ],
  'instances.event.SUB_PROCESS_COMPLETED': [
    'Sub-process completed',
    'Подпроцесс завершён',
    'Ішкі процесс аяқталды',
  ],
  'instances.event.TIMER_FIRED': ['Timer fired', 'Сработал таймер', 'Таймер іске қосылды'],
  'instances.event.EXECUTION_ERROR': ['Execution error', 'Ошибка выполнения', 'Орындау қатесі'],
  'instances.event.ATTACHMENT_ATTACHED': ['Attachment added', 'Вложение добавлено', 'Тіркеме қосылды'],
  'instances.event.ATTACHMENT_REMOVED': ['Attachment removed', 'Вложение удалено', 'Тіркеме жойылды'],
  'instances.event.DEFINITION_PROMOTED': [
    'Definition published',
    'Определение опубликовано',
    'Анықтама жарияланды',
  ],
  'instances.event.DEFINITION_VERSION_ROLLED_BACK': [
    'Version rolled back',
    'Версия откачена',
    'Нұсқа қайтарылды',
  ],
  'instances.event.ENTITY_RECORD_CREATED': ['Record created', 'Запись создана', 'Жазба жасалды'],
  'instances.event.PROMOTION_ASSERTION_TEARDOWN_FAILED': [
    'Publication cleanup failed',
    'Очистка после публикации не удалась',
    'Жариялаудан кейінгі тазарту сәтсіз болды',
  ],

  // --- the timeline ---
  'instances.timeline.loading': ['Loading timeline…', 'Загрузка хронологии…', 'Уақыт шкаласы жүктелуде…'],
  'instances.timeline.empty': ['No timeline entries', 'Записей хронологии нет.', 'Уақыт шкаласында жазба жоқ.'],
  'instances.timeline.loaded': [
    'Loaded {count, plural, one {# entry} other {# entries}}',
    'Загружено {count, plural, one {# запись} few {# записи} many {# записей} other {# записи}}',
    'Жүктелді {count, plural, one {# жазба} other {# жазба}}',
  ],
  'instances.timeline.loadMore': ['Load more', 'Загрузить ещё', 'Толығырақ жүктеу'],
  'instances.timeline.loadingMore': ['Loading…', 'Загрузка…', 'Жүктелуде…'],
  'instances.timeline.metadata': ['Metadata', 'Метаданные', 'Метадеректер'],
  'instances.timeline.sequence': ['Sequence {n}', 'Номер {n}', '№ {n}'],
  'instances.timeline.actor.system': ['system', 'система', 'жүйе'],
  // The avatar of a row names the actor for the screen reader: the same word as the column of the
  // history table ("Автор" / "Орындаушы"), so one term keeps one word.
  'instances.timeline.actor.person': ['Actor {name}', 'Автор {name}', 'Орындаушы {name}'],
  'instances.timeline.node': ['Step {id}', 'Шаг {id}', 'Қадам {id}'],
  'instances.timeline.task': ['Task {id}', 'Задача {id}', 'Тапсырма {id}'],
  'instances.timeline.relative.unknown': ['unknown time', 'время неизвестно', 'уақыт белгісіз'],
  'instances.timeline.relative.now': ['just now', 'только что', 'жаңа'],
  'instances.timeline.relative.minutes': [
    '{count, plural, one {# minute ago} other {# minutes ago}}',
    '{count, plural, one {# минуту назад} few {# минуты назад} many {# минут назад} other {# минуты назад}}',
    '{count, plural, one {# минут бұрын} other {# минут бұрын}}',
  ],
  'instances.timeline.relative.hours': [
    '{count, plural, one {# hour ago} other {# hours ago}}',
    '{count, plural, one {# час назад} few {# часа назад} many {# часов назад} other {# часа назад}}',
    '{count, plural, one {# сағат бұрын} other {# сағат бұрын}}',
  ],
  'instances.timeline.relative.days': [
    '{count, plural, one {# day ago} other {# days ago}}',
    '{count, plural, one {# день назад} few {# дня назад} many {# дней назад} other {# дня назад}}',
    '{count, plural, one {# күн бұрын} other {# күн бұрын}}',
  ],

  // The fact the server's English sentence carries, named in the language of the screen (T-5459).
  'instances.timeline.detail.file': ['File: {value}', 'Файл: {value}', 'Файл: {value}'],
  'instances.timeline.detail.error': ['Error: {value}', 'Ошибка: {value}', 'Қате: {value}'],
  'instances.timeline.detail.timer': ['Timer {value}', 'Таймер {value}', 'Таймер {value}'],
  'instances.timeline.detail.process': ['Process {value}', 'Процесс {value}', 'Процесс {value}'],
  'instances.timeline.detail.unknown': ['unknown', 'неизвестно', 'белгісіз'],

  // --- the history scrubber ---
  'instances.scrubber.position': ['Event {n} of {m}', 'Событие {n} из {m}', '{m} оқиғаның {n}-сі'],
  'instances.scrubber.event': ['Event {n}', 'Событие {n}', '{n}-событие'],
  'instances.scrubber.live': ['Live', 'В реальном времени', 'Нақты уақытта'],
  'instances.scrubber.resume': [
    'Resume live',
    'Вернуться к текущим событиям',
    'Ағымдағы оқиғаларға оралу',
  ],
  'instances.scrubber.loading': ['Loading…', 'Загрузка…', 'Жүктелуде…'],

  // --- the attachments ---
  'instances.attachments.storage.loading': [
    'Loading storage usage…',
    'Загрузка сведений о хранилище…',
    'Сақтау орны туралы мәлімет жүктелуде…',
  ],
  'instances.attachments.storage.failed': [
    'The storage usage is unavailable.',
    'Сведения о хранилище недоступны.',
    'Сақтау орны туралы мәлімет қолжетімсіз.',
  ],
  'instances.attachments.storage.used': [
    '{used} of {allowance} used',
    'Использовано {used} из {allowance}',
    '{allowance} ішінен {used} пайдаланылды',
  ],
  'instances.attachments.file': ['File', 'Файл', 'Файл'],
  // The native file field of the browser speaks the language of the browser ("Browse… No file selected."),
  // so the panel has its own button and its own word for the file that is chosen.
  'instances.attachments.chooseFile': ['Choose a file', 'Выбрать файл', 'Файл таңдау'],
  'instances.attachments.noFileChosen': ['No file chosen', 'Файл не выбран', 'Файл таңдалмаған'],
  'instances.attachments.description': ['Description (optional)', 'Описание (необязательно)', 'Сипаттама (міндетті емес)'],
  'instances.attachments.uploaded': ['Attachment uploaded.', 'Вложение загружено.', 'Тіркеме жүктелді.'],
  'instances.attachments.uploadFailed': [
    'Failed to upload the attachment.',
    'Не удалось загрузить вложение.',
    'Тіркемені жүктеу мүмкін болмады.',
  ],
  'instances.attachments.removed': ['Attachment removed.', 'Вложение удалено.', 'Тіркеме жойылды.'],
  'instances.attachments.removeFailed': [
    'Failed to remove the attachment.',
    'Не удалось удалить вложение.',
    'Тіркемені жою мүмкін болмады.',
  ],
  'instances.attachments.col.fileName': ['File name', 'Имя файла', 'Файл атауы'],
  'instances.attachments.col.size': ['Size', 'Размер', 'Көлемі'],
  'instances.attachments.col.uploadedBy': ['Uploaded by', 'Загрузил', 'Жүктеген'],
  'instances.attachments.col.uploadedAt': ['Uploaded at', 'Загружено', 'Жүктелген уақыты'],
  'instances.attachments.view': ['View', 'Открыть', 'Көру'],
  'instances.attachments.remove': ['Remove', 'Удалить', 'Жою'],
  'instances.attachments.confirmRemove': [
    'Confirm the removal?',
    'Подтвердить удаление?',
    'Жоюды растау?',
  ],
  'instances.attachments.empty': ['No attachments yet.', 'Вложений пока нет.', 'Тіркемелер жоқ.'],

  // --- the dependencies (the pins) ---
  'instances.pins.source.resolved': [
    'Chosen automatically',
    'Выбрано автоматически',
    'Автоматты таңдалды',
  ],
  'instances.pins.source.override': [
    'Requested explicitly',
    'Задано явно',
    'Нақты тапсырылды',
  ],
  'instances.pins.source.inherited': [
    'Inherited from the parent process',
    'Унаследовано от родительского процесса',
    'Ата-баба процесінен мұраланды',
  ],
  'instances.pins.source.rebound': ['Changed by a rebind', 'Изменено перепривязкой', 'Қайта байланыстырумен өзгертілді'],
  'instances.pins.kind.catalog_entry': ['Service', 'Сервис', 'Қызмет'],
  'instances.pins.kind.module': ['Module', 'Модуль', 'Модуль'],
  'instances.pins.kind.variable_schema': ['Variable schema', 'Схема переменных', 'Айнымалылар схемасы'],
  'instances.pins.col.dependency': ['Dependency', 'Зависимость', 'Тәуелділік'],
  'instances.pins.col.kind': ['Kind', 'Вид', 'Түр'],
  'instances.pins.col.version': ['Version', 'Версия', 'Нұсқа'],
  'instances.pins.col.source': ['How it was set', 'Как задано', 'Қалай таңдалды'],
  'instances.pins.rebind': ['Rebind', 'Перепривязать', 'Қайта байланыстыру'],
  'instances.pins.empty': [
    'No dependencies are recorded for this process.',
    'Зависимости для этого процесса не записаны.',
    'Бұл процесс үшін тәуелділіктер жазылмаған.',
  ],

  // --- the dialog "Cancel" ---
  // The title says what the red button of the dialog and of the page says (T-5459): "болдырмау"
  // was a different verb from "тоқтату" in the same dialog.
  'instances.cancel.title': ['Cancel the process?', 'Отменить процесс?', 'Процесті тоқтату?'],
  // The name of the process stands in quotes: it is the name of a business document, not a code.
  // The sentence is in the future: the process is not stopped yet, the user is asked to confirm it.
  'instances.cancel.body': [
    'The process "{name}" will be cancelled. The running tasks and timers will be stopped. This action cannot be undone.',
    'Процесс «{name}» будет отменён. Выполняющиеся задачи и таймеры будут остановлены. Отменить это действие нельзя.',
    '«{name}» процесі тоқтатылады. Орындалудағы тапсырмалар мен таймерлер тоқтайды. Бұл әрекетті қайтарып болмайды.',
  ],
  'instances.cancel.processId': ['Process ID:', 'ID процесса:', 'Процесс ID:'],
  'instances.cancel.reason': ['Reason (optional)', 'Причина (необязательно)', 'Себебі (міндетті емес)'],
  // The red button says what it does (the design of 1 Jan 2027): "Отмена" means "close without doing".
  'instances.cancel.confirm': ['Cancel the process', 'Отменить процесс', 'Процесті тоқтату'],
  'instances.cancel.cancelling': ['Cancelling…', 'Отмена…', 'Тоқтатылуда…'],

  // --- the dialog "Rebind" ---
  // The dialog changes the version of the dependency; its title names it (the design of 1 Jan 2027).
  'instances.rebind.title': ['Change the version: {ref}', 'Сменить версию: {ref}', 'Нұсқаны өзгерту: {ref}'],
  'instances.rebind.currentVersion': [
    'Current version: {version}',
    'Текущая версия: {version}',
    'Ағымдағы нұсқа: {version}',
  ],
  'instances.rebind.targetVersion': ['Target version', 'Целевая версия', 'Мақсатты нұсқа'],
  'instances.rebind.reason': ['Reason (required)', 'Причина (обязательно)', 'Себебі (міндетті)'],
  'instances.rebind.confirm': ['Change the version', 'Сменить версию', 'Нұсқаны өзгерту'],
  'instances.rebind.rebinding': ['Rebinding…', 'Перепривязка…', 'Қайта байланыстырылуда…'],
  'instances.rebind.failed': [
    'Failed to rebind the dependency.',
    'Не удалось перепривязать зависимость.',
    'Тәуелділікті қайта байланыстыру мүмкін болмады.',
  ],
}

function build(index: 0 | 1 | 2): Record<string, string> {
  return Object.fromEntries(Object.entries(UI).map(([id, triple]) => [id, triple[index]]))
}

export const instancePanelsMessages: Record<InstancePanelsLocale, Record<string, string>> = {
  en: build(0),
  ru: build(1),
  kk: build(2),
}

/** The words of the panels in the language of the screen. */
export function useInstancePanelsText(): CatalogText {
  const locale: UiLocale = useUiLocale()
  return useMemo(() => catalogMessage(locale, instancePanelsMessages[locale]), [locale])
}

/** The word of an event type, or null when the catalogue has none: the code of the event stands
 *  alone then (the platform writes event types a tenant script may invent). */
export function useInstanceEventWord(): (eventType: string) => string | null {
  const locale: UiLocale = useUiLocale()
  return useCallback(
    (eventType: string) => {
      const id = `instances.event.${eventType}`
      const messages = instancePanelsMessages[locale]
      return id in messages ? messages[id] : null
    },
    [locale],
  )
}
