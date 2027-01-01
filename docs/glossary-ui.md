# UI glossary

The shared words of the Letflow interface in English, Russian and Kazakh. A screen that shows one
of these terms takes the word from the glossary — `web/src/i18n/glossary.ts` — and never writes a
translation of its own. That is the rule of the platform design system (rule 17 of
`letflow-design/platform/NOTES.md`): one glossary, one word per term.

The terms below are the ones several screens share: the pager, the common buttons, the answer to a
boolean cell, the status words of the process definitions, the instances and the tasks, and the words
of the Groups, Webhooks, Print templates, user detail, module lifecycle and conflict resolver screens.
The contested terms of the UI audit (place, item, instance, import, export, company) are decided one at a
time by the owner and a native Kazakh speaker. T-5435 (the GUI audit of 29 Dec 2026) decided the words of the
company, of the running processes and of the storage place; they are in the table below. The words of the item,
of the import and of the export are not decided yet, so they are not here.

## Who may change a term

The owner of the platform decides the wording of a term; nobody else changes a word in this table
on their own. A change of a term is one change: the row of this page and the row of
`web/src/i18n/glossary.ts` move together, because the test
`web/src/__tests__/glossary-ui.test.ts` fails when the page and the code disagree. A screen that
needs a word that is not in the table asks for a row here first — it does not invent its own
translation of a word that other screens already carry.

## The English cell of a status row

The English cell of a status row is the **token** the platform shows in English: `ACTIVE`,
`DRAFT`, `DEPRECATED`, `ARCHIVED`, `COMPLETED`, `CANCELLED`, `ERROR`, `PENDING`. The status pill
of the process definitions, the instances and the tasks has always printed that token, and the
English screen keeps that word. The Russian and Kazakh cells are the translated words: the status
pill prints them on a ru or kk screen (`web/src/components/ui/StatusBadge.tsx` takes the word from
this table through `web/src/i18n/glossary.ts`).

## The Kazakh column

Every `kk` text of this table is a **machine draft** until the owner's native speaker signs it off.
The drafts are tracked in `docs/assets/i18n-gaps.md` (the section "Kazakh texts for the native
check"). A `kk` cell that is a copy of the `ru` cell is refused by the test unless the row is on
the short allowlist of that test with a reason — a loanword that is written the same in Kazakh.

## The terms

| key | en | ru | kk |
| --- | --- | --- | --- |
| pager.showing | Showing | Показано | Көрсетілген |
| pager.of | of | из | ішінен |
| pager.previous | Previous | Назад | Артқа |
| pager.next | Next | Вперёд | Алға |
| pager.page | page | страница | бет |
| pager.itemsPerPage | Items per page | Записей на странице | Беттегі жазбалар |
| pager.pages | Pages | Страницы | Беттер |
| action.save | Save | Сохранить | Сақтау |
| action.cancel | Cancel | Отмена | Болдырмау |
| action.close | Close | Закрыть | Жабу |
| action.delete | Delete | Удалить | Жою |
| action.create | Create | Создать | Жасау |
| action.add | Add | Добавить | Қосу |
| action.retry | Retry | Повторить | Қайталау |
| action.refresh | Refresh | Обновить | Жаңарту |
| action.advanced | Advanced | Дополнительно | Қосымша |
| common.yes | Yes | Да | Иә |
| common.no | No | Нет | Жоқ |
| common.field | Field | Поле | Өріс |
| status.draft | DRAFT | Черновик | Жоба |
| status.active | ACTIVE | Активно | Белсенді |
| status.deprecated | DEPRECATED | Устарело | Ескірген |
| status.archived | ARCHIVED | В архиве | Мұрағатталған |
| status.completed | COMPLETED | Завершено | Аяқталды |
| status.cancelled | CANCELLED | Отменено | Болдырылмады |
| status.error | ERROR | Ошибка | Қате |
| status.pending | PENDING | Ожидает | Күтілуде |
| common.candidate | Candidate | Кандидат | Үміткер |
| common.exam | Exam | Экзамен | Емтихан |
| common.score | Score | Результат | Нәтиже |
| admin.group | Group | Группа | Топ |
| admin.groups | Groups | Группы | Топтар |
| admin.member | Member | Участник | Мүше |
| admin.members | Members | Участники | Мүшелер |
| admin.role | Role | Роль | Рөл |
| admin.user | User | Пользователь | Пайдаланушы |
| admin.subscription | Subscription | Подписка | Жазылым |
| admin.eventType | Event type | Тип события | Оқиға түрі |
| admin.eventTypes | Event types | Типы событий | Оқиға түрлері |
| admin.targetAddress | Target address | Адрес назначения | Тағу адресі |
| admin.targetUrl | Target URL | URL назначения | Тағу URL |
| admin.template | Template | Шаблон | Үлгі |
| admin.layout | Layout | Макет | Беттесу |
| admin.version | Version | Версия | Нұсқа |
| admin.locale | Locale | Язык | Тіл |
| admin.typeKey | Type key | Ключ типа | Тип түіні |
| admin.moduleId | Module id | Идентификатор модуля | Модуль идентификаторы |
| admin.reasonOptional | Reason (optional) | Причина (необязательно) | Себебі (міндетті емес) |
| org.unit | department | подразделение | бөлімше |
| common.help | Help | Справка | Анықтама |
| help.closeHelp | Close help | Закрыть справку | Анықтаманы жабу |
| form.selectOption | Select option | Выберите значение | Мәнді таңдаңыз |
| common.company | company | компания | компания |
| nav.runningProcesses | Running processes | Запущенные процессы | Іске қосылған процестер |
| common.storagePlace | storage place | место хранения | сақтау орны |
| action.download | Download | Скачать | Жүктеп алу |
| action.upload | Upload | Загрузить | Жүктеп салу |

## How a screen uses a word

The screen asks the glossary for the word of the current UI language and reads it from there:

    const words = useGlossary()
    ...
    <PaginationControls page={page} pageSize={pageSize} totalItems={total} onPageChange={setPage} />

The pager of `web/src/components/ui/PaginationControls.tsx` takes its words from the glossary when
the caller passes no `labels` of its own; a caller that passes `labels` keeps its own words, and
the two callers that already translate the pager (the stock conclusions screen and the catalog
items screen) are unchanged.
