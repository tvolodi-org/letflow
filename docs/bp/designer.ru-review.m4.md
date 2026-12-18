<!-- Russian text review of the screens of the area `designer` (docs/bp/designer.json). Task T-4092: product work — the
     review of the Russian strings of this area's screens; the file name keeps the `m4` suffix only because it was named
     so. Docs only: no string was edited, nothing was run on QA.
     Written blind: the earlier page docs/bp/designer.ru-review.md was NOT opened before this page was written.
     Read at revision origin/main 893cfaba0 and re-checked line by line against origin/main d9a3ff8bc after the trunk was
     merged (129 commits later; four cited files changed there and were re-read): web/src (pages/definitions, pages/instances,
     pages/tasks, pages/entities, pages/dlq, pages/promotions, pages/solution-packs, pages/mappings,
     pages/scheduledJobs, components/canvas, components/diagram, components/ui, components/layout, i18n, api/client.ts),
     apps/mobile/lib/i18n/l10n/app_ru.arb and the screens that use those keys, lib/letflow/api/error.ex.
     Sources of terms: (1) the Russian strings of the product itself, cited file:line; (2) docs/bp/designer.ru.md and
     docs/bp/designer.json (the area's own process map); (3) three external sources, listed and marked in «Источники» (BPMN 2.0,
     ГОСТ Р 7.0.64-2018, the Russian vocabulary of BPMN). A clause number is quoted only where it was read; else UNVERIFIED.
     Checks of this file: 1. Scope: documentation, no scenario, no tenant. 2. Actors: none invented; roles are only
     quoted from the strings. 3. Host and screens: routes read in web/src/router.tsx::dashboard -> TenantDashboardPage. 4. Data: none.
     5. Executable: not a scenario. 6. Dry run: not applicable. -->

# Дизайнер процессов: вычитка русских текстов экранов

Как читать. Одна строка таблицы — одно место в коде. «Текст сейчас» приведён дословно. «Проблема» — одна из: **термин**
(неверное слово), **несогласованно** (на разных экранах одно и то же названо по-разному), **нет русского** (экран или
сообщение остаётся английским), **машинный** (звучит как перевод машины), **технический** (понятно только разработчику),
**грамматика** (числительные, знаки, кавычки). «Предлагаемый текст» — рекомендация; решение принимает владелец, строки не менялись.

## Источники

- **S1 — OMG, BPMN 2.0** (Business Process Model and Notation, Version 2.0), formal/2011-01-03 (январь 2011), стандартизован
  как ISO/IEC 19510:2013. Проверено 10.12.2026: дата и formal-URL — страница спецификации OMG (через поиск: прямая загрузка
  дала 403), названия элементов — статья «BPMN» (S3). Текст стандарта не открывался: русский перевод терминов UNVERIFIED.
- **S2 — ГОСТ Р 7.0.64—2018 (ISO 8601:2004) «Система стандартов по информации, библиотечному и издательскому делу.
  Представление дат и времени. Общие требования»** — национальный аналог ISO 8601. Открыт 10.12.2026: п. 4.4.3
  «Продолжительность» — термин стандарта для длительности; п. 4.4.3.2 — формат «[PnnYnnMnnDTnnHnnMnnS]». VERIFIED.
- **S3 — русский словарь BPMN** (статья «BPMN» русской Википедии, прочитана 10.12.2026): «Поток управления» (sequence flow),
  «подпроцесс», «Оператор исключающего „или“» (exclusive gateway), «Задание (task)». Это не стандарт, а его русский словарь:
  соответствие элементов стандарту — рекомендация.
- **S4 — русская терминология интерфейса Microsoft**: «Отменить» (undo), «Вернуть» (redo), «Отмена» (cancel) — так же в русской
  документации Microsoft («повторить ввод (вернуть)»). Страница руководства не найдена: UNVERIFIED.
- **S5 — согласие внутри самого продукта**: термин, уже написанный в другом экране этой области; проверяется приведёнными строками.

Словарь стандарта (S1, S3) против продукта: «Задача пользователя», «Сервисная задача», «Подпроцесс» и «шлюз» (уже написан в
продукте, `web/src/i18n/processDiagramMessages.ts`) совпадают с BPMN; «Решение»/«Параллельно» и «связь»/«маршрут» — выбор владельца.

## Словарь

| Термин | Как пишется в продукте | Источники |
|---|---|---|
| процесс (process definition) | «Бизнес-процессы» в меню и списке; «Процесс» в заданиях по расписанию и во входящих задачах; «Определение» на схеме, на доске экземпляров и в мобильном приложении | `web/src/pages/definitions/definitionsMessages.ts`; `web/src/pages/scheduledJobs/scheduledJobsMessages.ts`; `web/src/pages/tasks/taskMessages.ts`; `web/src/i18n/processDiagramMessages.ts`; `web/src/pages/instances/instancesMessages.ts`; `apps/mobile/lib/i18n/l10n/app_ru.arb`; `docs/bp/designer.ru.md` (заголовки «определение процесса») |
| активный / действующий | статус «Активно» в списке; «действующие процессы» в подборе подпроцесса | `web/src/pages/definitions/definitionsMessages.ts`; `web/src/i18n/processDiagramMessages.ts` |
| право (permission) | «прав» / «права» / «разрешение» / «право» — четыре разных слова в пяти местах | `web/src/components/ui/feedbackMessages.ts`; `web/src/pages/tasks/taskMessages.ts`; `web/src/pages/definitions/definitionsMessages.ts`; `web/src/i18n/designerErrorMessages.ts`; `apps/mobile/lib/i18n/l10n/app_ru.arb` |
| администратор организации | «администратор организации», «администратор компании», «администратор тенанта», «администратор платформы» | `web/src/pages/tasks/taskMessages.ts`; `web/src/pages/scheduledJobs/scheduledJobsMessages.ts`; `web/src/i18n/designerErrorMessages.ts`; `web/src/i18n/entitiesMessages.ts`; `docs/bp/designer.ru.md` («администратор организации») |
| запись (record) | «Записи» в списке записей; «тип сущности» в отчётах | `web/src/i18n/entitiesMessages.ts`; `web/src/i18n/entitiesMessages.ts`; `docs/bp/designer.ru.md` («тип записи») |
| вид (view) | «Вид определения», «Вид схемы»; «Представление» в сохранённых видах списка | `web/src/i18n/processDiagramMessages.ts`; `web/src/i18n/processDiagramMessages.ts`; `web/src/i18n/entitiesMessages.ts` |
| схема (diagram/graph) | «Схема процесса»; «Граф» на странице экземпляра | `web/src/i18n/processDiagramMessages.ts`; `web/src/pages/instances/instanceDetailMessages.ts` |
| экземпляр (instance) | «Экземпляры» в меню и на доске; казахский вариант того же пункта — «Орындалып жатқан процестер» (идущие процессы) | `web/src/components/layout/navMessages.ts`; `web/src/components/layout/navMessages.ts` (kk) |
| продолжительность (duration) | в продукте — «Длительность» | S2 (ГОСТ Р 7.0.64-2018, п. 4.4.3 «Продолжительность»); `web/src/i18n/processDiagramMessages.ts` |

## A. «Определение» против «процесс» — несогласованно

Один и тот же объект на экранах назван двумя словами. В списке и в меню это «Бизнес-процессы», в редакторе схемы,
на доске экземпляров и в мобильном приложении — «определение» (калька с *definition*). Предлагается оставить
«определение» только там, где речь о техническом артефакте (выгрузка, номер, снимок), а в текстах для пользователя
писать «процесс».

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `web/src/i18n/processDiagramMessages.ts` `view.group` | Вид определения | несогласованно | Вид процесса |
| `web/src/i18n/processDiagramMessages.ts` `empty.title` | В этом определении пока нет шагов | несогласованно | В этом процессе пока нет шагов |
| `web/src/i18n/processDiagramMessages.ts` `edit.copyNote` + `web/src/components/diagram/DiagramEditPane.tsx` | Определение в статусе {status}. | несогласованно + нет русского: `{status}` — сырой код (`DRAFT`, `ACTIVE`), вставляется без перевода | Процесс в статусе «{status}». (подставлять русский статус из `web/src/pages/definitions/definitionsMessages.ts`) |
| `web/src/i18n/processDiagramMessages.ts` `edit.pageEyebrow` | Определения | несогласованно | Бизнес-процессы |
| `web/src/i18n/processDiagramMessages.ts` `details.subDefinition` | Вызываемое определение | несогласованно | Вызываемый процесс |
| `web/src/i18n/processDiagramMessages.ts` `versions.lede` | Сравните две версии этого определения на одной схеме. | несогласованно | Сравните две версии этого процесса на одной схеме. |
| `web/src/i18n/processDiagramMessages.ts` `edit.tooBig` | Слишком велика для правки на рисунке (больше {max} шагов) | несогласованно, машинный («на рисунке») | Слишком большой для редактирования в виде схемы (больше {max} шагов) |
| `web/src/pages/instances/instancesMessages.ts` | Определение / Введите название определения / Название определения | несогласованно | Процесс / Введите название процесса / Название процесса |
| `web/src/pages/instances/instancesMessages.ts` `emptyHint` | Запустите его из определения процесса. | несогласованно | Запустите его из списка процессов. |
| `web/src/pages/instances/instancesMessages.ts` `invalidDefinition` | Выберите действующее название активного определения. | машинный, несогласованно (в одной фразе и «действующее», и «активное») | Выберите процесс с активной версией. |
| `web/src/pages/instances/instanceDetailMessages.ts` | Снимок определения / ID определения / Текущая версия определения | несогласованно | Снимок процесса / ID процесса / Текущая версия процесса |
| `web/src/pages/definitions/definitionsMessages.ts` `importExists` | Определение с таким названием и версией уже существует. | несогласованно | Процесс с таким названием и версией уже существует. |
| `web/src/i18n/designerErrorMessages.ts` `http_409` | Определение было изменено или уже не черновик. Перезагрузите его и повторите. | несогласованно; «перезагрузите» неоднозначно | Процесс был изменён или уже не черновик. Обновите страницу и повторите. |
| `apps/mobile/lib/i18n/l10n/app_ru.arb` (экран `apps/mobile/lib/definitions/tenant_home_screen.dart`; список — `DefinitionCacheEntry`, строка ) | Определения / Пока нет определений | несогласованно, машинный | Процессы / Процессов пока нет |
| `apps/mobile/lib/i18n/l10n/app_ru.arb` | Неподдерживаемый тип определения | несогласованно, машинный | Этот тип процесса не поддерживается |

## B. «Действующий» против «активный»; «опубликовать» против «активировать» — несогласованно

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `web/src/i18n/processDiagramMessages.ts` `sub.loading`, `sub.chosenMissing` | Загружаем действующие процессы… / У процесса «{name}» нет действующей версии. Выберите действующий процесс. | несогласованно: статус в списке назван «Активно» (`web/src/pages/definitions/definitionsMessages.ts`), в `docs/bp/designer.ru.md` — «действующая версия» | Загружаем активные процессы… / У процесса «{name}» нет активной версии. Выберите активный процесс. |
| `web/src/pages/definitions/definitionsMessages.ts` `publish` и  `activate` | Опубликовать сохранённую версию / Активировать | несогласованно: обе кнопки вызывают одно и то же действие (`web/src/pages/definitions/DefinitionEditorPage.tsx` и `web/src/pages/definitions/DefinitionListPage.tsx` — `useActivateDefinition`), в `docs/bp/designer.ru.md` оно названо «включить» | Одно слово на обоих экранах: «Сделать версию активной» (кнопка) и «Версия активна» (результат, уже есть в ) |
| `web/src/pages/definitions/definitionsMessages.ts` `archiveRefused` | Не удалось архивировать версию. Архивировать можно только устаревшую версию, и для этого нужно право на архивирование. | машинный: два разных отказа слиты в одну фразу | Не удалось архивировать версию. Архивировать можно только устаревшую версию. Если версия устаревшая — обратитесь к администратору: нужны права на архивирование. |

## C. «Экземпляр» — машинный

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `web/src/pages/instances/instancesMessages.ts`; `web/src/components/layout/navMessages.ts` | Экземпляров процессов пока нет. / Экземпляры / Запустить экземпляр | машинный (калька с *instance*). Казахский вариант того же пункта меню — «Орындалып жатқан процестер», то есть «идущие процессы» (`web/src/components/layout/navMessages.ts`); русский от него отстаёт | Запущенных процессов пока нет. / Запущенные процессы / Запустить процесс |
| `web/src/pages/instances/instanceDetailMessages.ts` `title` | Экземпляр | машинный | Запущенный процесс |
| `web/src/pages/definitions/definitionsMessages.ts` `published` | Версия активна. Новые экземпляры будут использовать её. | машинный | Версия активна. Новые запуски будут использовать её. |
| `web/src/pages/instances/instanceDetailMessages.ts` `graphHeading` | Граф процесса с токенами | технический: «токены» не объяснены; слово «граф» расходится со «схемой» (см. H) | Схема процесса с отметками выполнения (если термин «токен» сохраняется — добавить подсказку «точка, показывающая, где сейчас процесс»). UNVERIFIED: общепринятый русский термин BPMN в этой сессии не проверялся |

## D. Русского текста нет

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `web/src/components/ui/StatusBadge.tsx` (`{status}`) — `web/src/pages/definitions/DefinitionListPage.tsx`; `web/src/pages/definitions/DefinitionEditorPage.tsx`; `web/src/components/diagram/DefinitionVersionsPane.tsx`; `web/src/pages/instances/InstanceBoardPage.tsx`; `web/src/pages/instances/InstanceDetailPage.tsx` | DRAFT / ACTIVE / DEPRECATED / ARCHIVED; ACTIVE / COMPLETED / CANCELLED / ERROR | нет русского: на том же экране фильтр статусов на русском (`web/src/pages/definitions/DefinitionListPage.tsx` — «Черновик», «Активно», «Устарело», «В архиве»), а столбец показывает сырой код | Черновик / Активно / Устарело / В архиве; Активен / Завершён / Отменён / Ошибка |
| `web/src/pages/definitions/DefinitionEditorPage.tsx` | Graph must contain a START node. / …END node. / {TYPE} node "{id}" has no name. / EXCLUSIVE_GATEWAY "{id}" should have at least 2 outgoing edges. / SUB_PROCESS "{id}" interface: {message} | нет русского: вкладка «Редактор» показывает английские замечания проверки | В схеме должно быть начало. / В схеме должен быть конец. / У шага «{id}» не указано название. / У шлюза «{id}» должно быть не меньше двух исходящих связей. / Интерфейс подпроцесса «{id}»: {message} |
| `web/src/pages/definitions/DefinitionEditorPage.tsx` | Merge save failed / Definition not found / Export failed / Canvas not ready. / Fix validation errors before saving: SUB_PROCESS … / Invalid condition / Invalid graph data, Save failed | нет русского | Не удалось сохранить. / Процесс не найден. / Не удалось выгрузить. / Схема ещё не готова. / Перед сохранением исправьте замечания: подпроцесс «{id}» — {message} / Неверное условие / Неверные данные схемы, Не удалось сохранить. |
| `web/src/components/canvas/PropertyPanel.tsx` | Assignee Type / Not set, Role, User, Group / Assignee Ref / Form Schema / Bound Service / Script Key / Script Version / Timer Duration / Interface (inputs/outputs contract) / Name / Connection | нет русского: те же поля в панели «Править схему» уже переведены (`web/src/i18n/processDiagramMessages.ts`) | Тип исполнителя / Не задано, Роль, Пользователь, Группа / Исполнитель / Схема формы / Привязанный сервис / Ключ скрипта / Версия скрипта / Длительность таймера / Интерфейс (входы и выходы) / Название / Связь |
| `web/src/components/canvas/NodePalette.tsx` (показан на `web/src/pages/definitions/DefinitionEditorTabs.tsx`) | Start, End, Human Task, Service Task, Exclusive Gateway, Parallel Gateway, Timer, Sub-process; Events, Tasks, Gateways | нет русского + несогласованно: те же типы шагов на схеме названы «Начало», «Конец», «Задача пользователя», «Сервисная задача», «Решение», «Параллельно» (`web/src/i18n/processDiagramMessages.ts`) | Начало, Конец, Задача пользователя, Сервисная задача, Решение, Параллельно, Таймер, Подпроцесс; События, Задачи, Шлюзы |
| `web/src/components/canvas/ValidationSummaryBar.tsx`; `web/src/components/canvas/ReleaseCheckPanel.tsx` | {n} error(s) / {n} warning(s) / All rules passed a fresh check at {time}. / Release blocked — {n} problem(s) found on submission / Release check failed: {message} | нет русского | Ошибок: {n} / Предупреждений: {n} / Все правила проверены повторно в {time}. / Публикация отклонена: найдено проблем — {n} / Проверка перед публикацией не выполнена: {message} |
| `web/src/pages/dlq/DlqPage.tsx` (весь файл, 532 строки, кириллицы нет; ) | All statuses / Pending / Retrying / Resolved / Discarded | нет русского: пункт меню на русском — «Очередь ошибок» (`web/src/components/layout/navMessages.ts`) | Все статусы / Ожидает / Повторяется / Исправлено / Отброшено |
| `web/src/pages/dlq/WebhooksPage.tsx` | Webhook Subscriptions / Create subscription / Event types / Save / Cancel | нет русского: пункт меню — «Вебхуки» (`web/src/components/layout/navMessages.ts`) | Подписки на события / Новая подписка / Типы событий / Сохранить / Отмена |
| `web/src/pages/promotions/PromotionReviewListPage.tsx`; `web/src/pages/definitions/PromotionReviewPage.tsx` | All statuses / Status / Definition / Promotion Review | нет русского: пункт меню — «Проверка переноса» (`web/src/components/layout/navMessages.ts`) | Все статусы / Статус / Процесс / Проверка переноса |
| `web/src/pages/definitions/DefinitionRollbackPage.tsx` | Roll back process definition / Version {n} is already the active version… / The rollback could not be completed ({message}). No change was made — try again. | нет русского | Вернуть прежнюю версию процесса / Версия {n} уже активна — возвращать не к чему. / Не удалось вернуть прежнюю версию ({message}). Ничего не изменено — повторите попытку. |
| `web/src/pages/definitions/DefinitionEditorTabs.tsx` | Raw Graph JSON (debug) | нет русского, технический | Исходный JSON схемы (для отладки) |

## E. Сообщения сервера доходят до пользователя на английском

`web/src/api/client.ts` строят текст ошибки из `title`/`message` тела ответа; сервер отдаёт английские
заголовки (`lib/letflow/api/error.ex` «Bad Request» «Forbidden» «Not Found» «Conflict»,
 «Record Version Conflict» «Entity Type Is Managed by a Module»). Везде, где экран показывает
`err.message`, русский пользователь видит английский текст, иногда вместо уже готового русского.

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `web/src/pages/definitions/DefinitionListPage.tsx` | `apiErr.message` (английский заголовок сервера) | нет русского: готовые строки `web/src/pages/definitions/definitionsMessages.ts` `importInvalid` и  `importUnreadable` используются только как запасной вариант | Показывать `importInvalid` / `importUnreadable`; для 422 без известного кода — «Файл не подходит: проверьте, что он выгружен из раздела «Бизнес-процессы».» |
| `web/src/pages/definitions/DefinitionEditorPage.tsx` | `err.message` / `apiErr.message` | нет русского | Как в `designerErrorMessages.ts`: подобрать текст по коду отказа, для неизвестного — `fallback` () |
| `web/src/pages/entities/EntityListBrowserPage.tsx` | `detail` сервера (английский) или `title`; запасной текст «An error occurred» | нет русского: русская строка `entities.crud.list.loadError` есть (`web/src/i18n/entitiesMessages.ts`), но её использует только `web/src/pages/entities/EntityCrudPage.tsx` | Не удалось загрузить записи. (плюс текст по коду отказа, если он известен) |
| `web/src/pages/definitions/DefinitionRollbackPage.tsx` | The rollback could not be completed ({rollbackError.message}). | нет русского | см. D |

## F. «Право» / «разрешение» / «права» — несогласованно

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `web/src/pages/definitions/definitionsMessages.ts` `noEditPermission` | Нет разрешения на изменение | несогласованно | Нет прав на изменение |
| `web/src/i18n/designerErrorMessages.ts` `platform_call_permission_required` | У вас нет права использовать эту функцию. Обратитесь к администратору. | несогласованно (единственное число, «администратор» без уточнения) | У вас нет прав на использование этой функции. Обратитесь к администратору организации. |
| `web/src/pages/tasks/taskMessages.ts` `errForbidden`; `web/src/components/ui/feedbackMessages.ts` `saveForbidden` | У вас нет прав на это действие. Обратитесь к администратору организации. / У вас нет прав на это действие. Обратитесь к администратору. | несогласованно: одно и то же сообщение в двух каталогах; в одном «администратору организации», в другом «администратору» | У вас нет прав на это действие. Обратитесь к администратору организации. |
| `apps/mobile/lib/i18n/l10n/app_ru.arb` | У вас нет разрешения на выполнение этой задачи. | несогласованно с веб-версией | У вас нет прав на выполнение этой задачи. |
| `web/src/i18n/entitiesMessages.ts` `reports.run.missingAccess` | Для запуска отчёта нужно право на агрегирующие запросы. | технический | Для запуска отчёта нужно право на построение отчётов. |

## G. Администратор и организация — четыре варианта

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `web/src/i18n/entitiesMessages.ts` `crud.form.restrictedFieldError` | У вас нет прав на запись защищённого поля. Обратитесь к администратору тенанта. | термин: «тенант» — юридический термин (арендатор), в продукте организация называется «организация» (`web/src/pages/scheduledJobs/scheduledJobsMessages.ts`, `web/src/pages/tasks/taskMessages.ts`, `docs/bp/designer.ru.md`) | У вас нет прав на запись защищённого поля. Обратитесь к администратору организации. |
| `web/src/i18n/processDiagramMessages.ts` `platform.forbidden`, `notify.forbidden` | Каталог платформенных функций недоступен в этом арендаторе. / Каталог шаблонов недоступен в этом арендаторе. | термин, несогласованно | … недоступен в вашей организации. |
| `web/src/i18n/designerErrorMessages.ts` `platform_call_not_allowed` | Эта функция не разрешена в вашей компании. | несогласованно («компания» против «организации») | Эта функция не разрешена в вашей организации. |
| `web/src/pages/tasks/taskMessages.ts` `errModuleUpgrade` | Этой компании нужно обновить модуль… Администратор организации должен запустить обновление модуля… | несогласованно: в одной фразе «компания» и «организация» | Этой организации нужно обновить модуль… Администратор организации должен запустить обновление модуля… |
| `web/src/i18n/designerErrorMessages.ts` `platform_call_activator_required` | Активировать этот процесс может только администратор платформы. Попросите его об этом. | машинный («попросите его об этом») | Сделать этот процесс активным может только администратор платформы. Обратитесь к нему. |

## H. «Запись» / «сущность», «вид» / «представление», «схема» / «граф»

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `web/src/i18n/entitiesMessages.ts` `crud.notFound`;  | Неизвестный тип сущности. / Тип сущности | несогласованно: в том же каталоге объект назван «записью» (), в `docs/bp/designer.ru.md` — «тип записи» | Неизвестный тип записи. / Тип записи |
| `web/src/i18n/entitiesMessages.ts` | Представление / (без представления) / Название представления | несогласованно: «вид» в `web/src/i18n/processDiagramMessages.ts` | Вид / (без вида) / Название вида |
| `web/src/pages/instances/instanceDetailMessages.ts` | Для этого экземпляра нет снимка графа. / Граф / Граф процесса с токенами | несогласованно: на схеме процесса — «Схема процесса» (`web/src/i18n/processDiagramMessages.ts`), в казахском варианте той же вкладки — «Сызба», то есть «Схема» (`web/src/pages/instances/instanceDetailMessages.ts`) | Для этого процесса нет снимка схемы. / Схема / Схема процесса с отметками выполнения |
| `web/src/pages/instances/instanceDetailMessages.ts` `scrubberFailed` | Не удалось загрузить ползунок хронологии. | технический («ползунок») | Не удалось загрузить шкалу времени. |

## I. Одно слово в разных значениях

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `web/src/i18n/processDiagramMessages.ts` `replay.modeReplay`, `replay.controls` | Повтор / Шаги повтора | несогласованно: «Повторить» — это и «повторить действие» ( Redo), и «повторить попытку» ( Try again) | Воспроизведение / Шаги воспроизведения; для Redo — «Повторить действие», для Try again — «Повторить попытку» |
| `web/src/i18n/processDiagramMessages.ts` `edit.undo` `edit.discard` `edit.discardConfirm` | Отменить / Отменить изменения / Отменить все несохранённые изменения схемы? | несогласованно: «отменить» означает и отмену действия, и сброс правок, и отмену экземпляра (`web/src/pages/tasks/taskMessages.ts`) | Отменить действие / Сбросить изменения / Сбросить все несохранённые изменения схемы? |
| `web/src/i18n/processDiagramMessages.ts` | у шага нет маршрута, пока не указан скрипт | несогласованно: «маршрут» здесь — привязка шага, а в  и  — исходящая связь шлюза | у шага не задано действие, пока не указан скрипт |
| `web/src/i18n/processDiagramMessages.ts` `platform.arguments` против `web/src/i18n/designerErrorMessages.ts` | Аргументы / Не заполнен обязательный параметр функции | несогласованно | Параметры / Не заполнен обязательный параметр функции |
| `web/src/i18n/processDiagramMessages.ts` против  | Править схему / Правка схемы / …правятся в редакторе — против «Редактируйте процесс на схеме» | несогласованно, «править» — разговорное | Редактировать схему / Редактирование схемы / …редактируются в редакторе |
| `web/src/i18n/processDiagramMessages.ts` `platform.source.unset` против  `notify.source.unset` | Не задано / Не заполнено | несогласованно (один и тот же элемент выбора источника) | Не задано (в обоих) |
| `web/src/i18n/processDiagramMessages.ts` `announce.platformSelected` | Шаг теперь вызывает платформенную функцию {name} | грамматика: имя без кавычек, в остальных строках — «{name}» | Шаг теперь вызывает платформенную функцию «{name}» |
| `web/src/pages/tasks/taskMessages.ts` `lede` | Документы, которые ждут проведения, утверждения или сторнирования. | термин: входящие задачи — общий список (`docs/bp/designer.json`, BP-DESIGNER-16), а подпись говорит только о складских документах | Задачи, которые ждут вашего действия. |
| `web/src/pages/tasks/taskMessages.ts` `errNotHeld` | У вас нет роли, на которую назначена эта задача. | машинный | Эта задача назначена на роль, которой у вас нет. |

## J. Машинный перевод и технический жаргон

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `web/src/i18n/processDiagramMessages.ts` `hint.badKey` | Строчные буквы, цифры и _, начинать с буквы (до 64). | машинный, неполный: правило — `^[a-z][a-z0-9_]{0,63}$` (`web/src/utils/canvas/graphEdit.ts`), то есть только латинские буквы; «до 64» не сказано чего | Только строчные латинские буквы, цифры и подчёркивание; начинается с буквы; не длиннее 64 символов. |
| `web/src/i18n/processDiagramMessages.ts` `platform.variableError`, `notify.variableError` | Имя переменной: не пустое, без точки и не имя системы. | машинный («не имя системы»); правило — имя `_sys` или начинается с `_sys.` (`web/src/utils/canvas/platformCall.ts`); в  то же правило сформулировано понятно | Имя переменной: не пустое, без точки и не начинается с _sys. |
| `web/src/i18n/processDiagramMessages.ts` `field.duration` + `web/src/components/diagram/NodeEditPanel.tsx` | Длительность (ISO 8601), подсказка «PT15M» | термин: стандарт называет это «продолжительность» — ГОСТ Р 7.0.64—2018 (ISO 8601:2004), п. 4.4.3: «Продолжительность может быть выражена комбинацией элементов с точной продолжительностью (час, минута и секунда) и элементов с номинальной продолжительностью (год, месяц, неделя и день)»; технический: подсказка состоит из кода формата без объяснения | Продолжительность (ISO 8601), подсказка «например, PT15M — 15 минут» |
| `web/src/i18n/processDiagramMessages.ts` `details.startInputs` | Входные переменные запуска | машинный | Переменные, передаваемые при запуске |
| `web/src/i18n/processDiagramMessages.ts` `structuredInEditor` | Формы, записи модуля, интерфейс и адрес правятся в редакторе | машинный, неоднозначный («записи модуля» — записи или запись в модуль) | Формы, операции записи в модуль, интерфейс и адрес редактируются в редакторе |
| `web/src/i18n/processDiagramMessages.ts` `replay.none` | Вид «Сейчас» показывает путь, выведенный из событий задач. | машинный | Вид «Сейчас» показывает путь, построенный по событиям задач. |
| `web/src/i18n/processDiagramMessages.ts` `notify.fileNameError` | Только простое имя: без разделителя, без «..», без буквы диска. | машинный («буква диска») | Только простое имя: без разделителя пути, без «..», без имени диска (например, C:). |
| `web/src/i18n/processDiagramMessages.ts` `state.pending` | Не достигнуто | машинный | Ещё не начато |
| `web/src/pages/instances/instancesMessages.ts` `correlationKey`; `web/src/pages/tasks/taskMessages.ts` `correlation` | Ключ корреляции (необязательно) / Ключ корреляции | технический: термин не объяснён ни на одном экране | Ключ связи (необязательно) + подсказка «общий признак, по которому находят связанные запуски одного процесса» |
| `web/src/pages/instances/instancesMessages.ts` `initialVariables` | Начальные переменные (объект JSON) | технический, нет примера (в `web/src/pages/scheduledJobs/scheduledJobsMessages.ts` пример есть) | Начальные переменные (JSON-объект), например `{"site": "A"}` |
| `web/src/pages/scheduledJobs/scheduledJobsMessages.ts` `error.invalid_scope_node` | Узел области недоступен. | технический, нет указания, что делать | Выбранный узел структуры недоступен. Выберите другой. |
| `web/src/pages/scheduledJobs/scheduledJobsMessages.ts` `error.api_token_not_allowed` | Войдите как человек, чтобы создать или включить задание; токен API не подходит. | машинный («как человек») | Это действие недоступно для API-токена. Войдите в систему как пользователь. |
| `web/src/pages/definitions/definitionsMessages.ts` `showTestRuns` | Показать версии тестовых прогонов | машинный | Показать версии пробных запусков |
| `web/src/pages/definitions/definitionsMessages.ts` `rollback` | Откатить… | разговорное, технический | Вернуть прежнюю версию… |
| `web/src/pages/definitions/definitionsMessages.ts` `importInvalid` | Неверный файл: ожидается JSON-файл экспорта BPM | технический («экспорт BPM») | Неверный файл: нужен JSON-файл, выгруженный из раздела «Бизнес-процессы». |
| `web/src/i18n/entitiesMessages.ts` | Агрегаты / Добавить агрегат / Добавьте хотя бы один агрегат (функцию и поле, кроме count). | технический | Итоги / Добавить итог / Добавьте хотя бы один итог (показатель и поле; для количества поле не нужно). |
| `web/src/i18n/entitiesMessages.ts` | Список группировки недопустим. / Столбцы недопустимы. / Сортировка недопустима: нужны столбцы и известное поле. | машинный | Не удалось разобрать список группировки. / Не удалось разобрать список столбцов. / Не удалось разобрать сортировку: нужны столбцы и существующее поле. |
| `web/src/i18n/entitiesMessages.ts` `admin.landing.examAssignmentGap` | Чтобы назначить экзамен кандидатам, откройте конструктор экзамена и используйте раздел «Назначить экзамен». | снято на стволе: до d9a3ff8bc здесь была служебная заметка с внутренними словами («seed/release», номер требования); теперь текст верный, и раздел с таким названием в конструкторе экзамена есть (`web/src/modules/exam/examMessages.ts`) | без изменений |
| `apps/mobile/lib/i18n/l10n/app_ru.arb` `maintenance.orders.cut` | Показаны первые 1000 задач из вашего входящего; список обрезан. | машинный («входящее» — калька с *inbox*; в веб-версии список назван «Мои задачи», `web/src/pages/tasks/taskMessages.ts`) | Показаны первые 1000 задач из списка «Мои задачи»; остальные не показаны. |

## K. Грамматика и формат

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `web/src/i18n/processDiagramMessages.ts` | Определение большое ({count} шагов). / Форма: полей {count} / Других атрибутов: {count} / больше {max} шагов | грамматика: в русском три формы числительного, а в каталоге форма с числом используется только в  | `{count, plural, one {# шаг} few {# шага} many {# шагов} other {# шага}}` (аналогично для «поле» и «атрибут») |
| `web/src/pages/tasks/taskMessages.ts` `linesMany` | Строк: {n} | грамматика: для 2, 3, 4 — «Строки: 2» | `{n, plural, one {# строка} few {# строки} many {# строк} other {# строки}}` |
| `web/src/pages/definitions/definitionsMessages.ts` | Поиск процессов... / Загрузка версий... / Создание... | грамматика: три точки из ASCII, рядом строки с «…» () | «…» во всех строках |
| `web/src/pages/definitions/definitionsMessages.ts` `publishFailed` | Не удалось опубликовать. Исправьте ошибки ниже и повторите попытку. | несогласованно: в  и `web/src/i18n/processDiagramMessages.ts` то же самое названо «проблемами» | Не удалось опубликовать. Исправьте проблемы ниже и повторите попытку. |
| `web/src/i18n/designerErrorMessages.ts` `conflict_duplicate` | Процесс с таким именем и версией уже есть. | несогласованно: поле называется «Название» (`web/src/pages/definitions/definitionsMessages.ts`), в  — «с таким названием» | Процесс с таким названием и версией уже есть. Измените версию и повторите. |
| `web/src/i18n/processDiagramMessages.ts` `edit.stale.reload` | Перезагрузить | неоднозначно (перезагрузить процесс или страницу) | Обновить страницу |
| `web/src/pages/tasks/taskMessages.ts` `errModuleUpgrade` | … запустить обновление модуля (Администрирование > Модули) … | термин: пункта «Модули» в меню нет; есть «Жизненный цикл модулей» (`web/src/components/layout/navMessages.ts`), экран — `web/src/pages/admin/moduleLifecycle/` | … запустить обновление модуля (Администрирование > Жизненный цикл модулей) … |
| `web/src/i18n/designerErrorMessages.ts` `fallback` | Что-то пошло не так. Проверьте процесс и повторите; если не помогает, обратитесь к администратору. | разговорное («если не помогает») | Что-то пошло не так. Проверьте процесс и повторите попытку; если ошибка повторяется, обратитесь к администратору организации. |

## L. Форма создания организации в задаче — строки, добавленные на стволе

Экран задачи (`web/src/pages/tasks/TaskDetail.tsx`) показывает подсказки и отказы формы создания организации
(процесс `platform.register_tenant`, шаг `tenant_data`; тексты — `web/src/pages/tasks/taskMessages.ts`, добавлены на стволе после
первого чтения этой страницы). Форма рисуется из схемы шага, поэтому подписи её полей здесь не разбирались; ниже —
только подсказки и отказы.

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `web/src/pages/tasks/taskMessages.ts` `tenantDataHints.slug` | Короткий идентификатор из строчных букв; он становится именем realm для входа. Остаётся занятым навсегда, даже после деактивации компании; часть имён (admin, api, www, demo…) зарезервирована. | технический: «realm» не переведено; «компания» вместо «организации» (см. G) | Короткий идентификатор из строчных букв; он становится именем области входа (realm). Остаётся занятым навсегда, даже после деактивации организации; часть имён (admin, api, www, demo…) зарезервирована. UNVERIFIED: русский термин для *realm* в этой сессии не проверялся |
| `web/src/pages/tasks/taskMessages.ts` | Отображаемое название компании. / Первый администратор компании… / Язык компании по умолчанию… / … уже занят другой компанией… / … принадлежал удалённой компании… / … ни один адрес компании. / … уже принадлежит другой компании. | несогласованно: «компания» в семи строках формы, тогда как остальные экраны пишут «организация» (см. G) | «организация» во всех семи строках |
| `web/src/pages/tasks/taskMessages.ts` `tenantDataHints.hostname` | … а DNS и TLS должны быть настроены, иначе адрес не откроется. | технический: DNS и TLS не объяснены | … должны быть настроены записи DNS и сертификат TLS, иначе адрес не откроется. |
| `web/src/pages/tasks/taskMessages.ts` `tenantDataHints.realm_id`, `tenantDataRefusals.provisioner_not_configured` | … (процесс создаст realm и отправит приглашение) … / Автоматически создать realm здесь пока нельзя. Укажите идентификатор существующего realm или оставьте e-mail пустым. | технический: «realm» без объяснения, трижды | … область входа (realm) … UNVERIFIED (см. первую строку этого раздела) |
| `web/src/pages/tasks/taskMessages.ts` `tenantDataHints.tenant_type` | production — настоящая компания; test — репетиция. | нет русского: значения поля не названы по-русски | production — рабочая организация; test — тестовая (репетиция). |
| `web/src/pages/tasks/taskMessages.ts` `hostname_invalid`, `hostname_suffix` | Этот адрес не разрешён. Это должна быть одна метка перед разрешённым суффиксом, и метка не должна быть зарезервирована. / Адрес должен заканчиваться на {suffixes}, перед ним одна метка, не зарезервированная. | технический: «метка» и «суффикс» — термины DNS, пользователю не объяснены. UNVERIFIED: словарь DNS не открывался | … перед разрешённым окончанием должен стоять один участок адреса без точки (в терминах DNS — метка), и он не должен быть зарезервирован. / Адрес должен заканчиваться на {suffixes}; перед ним — один участок адреса без точки, не зарезервированный. |

## M. Что не проверялось

- Казахские тексты (`kk`) не вычитывались; они использовались только как свидетельство расхождения (строки H).
- Тексты BPMN 2.0 и ISO 8601 не открывались: взяты только название стандарта, его дата, стандартизация и названия элементов
  (страница спецификации OMG, статья «BPMN»); номера пунктов приведены только из ГОСТ Р 7.0.64-2018, который прочитан.
  «Шлюз» и «подпроцесс» уже написаны в продукте и совпадают с элементами BPMN; «токен» и «агрегат» — рекомендация, UNVERIFIED.
- Строки `web/src/i18n/importMessages.ts`, `solutionOverridesMessages.ts`, `integrationMappingsMessages.ts`,
  `web/src/pages/admin/printTemplatesMessages.ts` в этот проход не читались построчно: они относятся к
  BP-DESIGNER-08, -05, -19, -21, но их вычитка — отдельная работа.
- Мобильные экраны: прочитаны ключи `app_ru.arb`, которые использует главный экран (`tenant_home_screen.dart`) и задачи
  (строки 1-80 файла); в файле 434 ключа, остальные не вычитывались. Утверждение `docs/bp/designer.ru.md` «apps/mobile has no
  screen of this area (UNVERIFIED)» уточняется: главный экран показывает список определений процессов (`apps/mobile/lib/definitions/tenant_home_screen.dart`).

## Compared with designer.ru-review.md

The earlier page (`docs/bp/designer.ru-review.md`, T-4000, read at `origin/main` 4c64b8da6) was opened only after this page
was written. Its line numbers still resolve to the keys it names at the revision read here (893cfaba0), and none of the three
files it read changed on the trunk up to d9a3ff8bc (the re-check revision of this page): checked
`web/src/i18n/processDiagramMessages.ts`, `web/src/i18n/designerErrorMessages.ts`, `web/src/pages/definitions/definitionsMessages.ts`. It read three files in full (`definitionsMessages.ts`, `processDiagramMessages.ts`,
`designerErrorMessages.ts`); this page read the same three plus the other screens of the area.

**Rows of the earlier page that this page does not have** (by its number; the key is named so the line does not depend on the
revision):

| # | Key | Earlier proposal | Why it is not here |
|---|---|---|---|
| 1, 2 | `type.EXCLUSIVE_GATEWAY`, `type.PARALLEL_GATEWAY` | «Исключающий шлюз» / «Параллельный шлюз» instead of «Решение» / «Параллельно» | This page took the existing Russian names of the diagram as the reference for the palette (row D) and did not judge them |
| 3 | `type.START`, `type.END` | «Начало процесса» / «Конец процесса» | not noticed |
| 4 | `type.SERVICE_TASK` vs `platform_call_node_type_not_supported` | one word for the service step | not noticed |
| 5-10 | `edit.edgeAria`, `edit.panel.edge`, `announce.connectionDeleted`, `refusal.into_start`, `refusal.out_of_end`, `announce.connected` | «переход» instead of «связь» (and `field.isDefault` «Переход по умолчанию») | This page flagged only «маршрут» in two senses; the wider «связь» → «переход» rename is the earlier page's finding |
| 11 | `start_form_not_after_start` | rewrite without «стрелка» | not noticed |
| 12 | `edit.starterHint` | «Шаг назначается тому, кто запустил процесс» | not noticed |
| 15 | `announce.undo`, `announce.redo` | «Действие отменено» / «Действие возвращено» | not noticed |
| 16 (part) | `edit.stale.text`, `edit.field.subDefinition` | «Процесс изменился…», «Вызываемый процесс (подпроцесс)» | this page lists the other «определение» places () but not these two |
| 18 | `edit.field.label` vs `edit.vars.name` | keep «Название» for a step and «Имя» for a variable | not noticed |
| 22 | `active`, `deprecated`, `archived` | «Активна» / «Устарела» / «В архиве» (the label names a version) | not noticed; this page quotes  only in the glossary |
| 26 | `copyAsDraft` | «Создать черновик на основе версии» | not noticed |
| 29 | `details.platformFunction`, `edit.platform.useFunction`, `announce.platformCallRemoved`, `platform_call_malformed` | «функция платформы» in all four | not noticed as one row |
| 33 | `details.timeout` | «Время ожидания, мс» | judged acceptable and left out |
| 34 | `state.unclear` | «Не определено» | not noticed |
| 37 (part) | `edit.valid` | «Проблем нет» instead of «Без ошибок» | this page has the «проблемы»/«ошибки» row for `publishFailed` only |
| 40 | `multiple_start_form_nodes` | «Оставьте отметку на одном» | not noticed |
| 42 | `edit.sub.option` | no change (the kk form differs) | kk was out of scope here |

**Where the two pages propose different words for the same row** (the owner's choice, nothing is a production rule):
`noEditPermission` — «Нет права на изменение» (earlier) / «Нет прав на изменение» (here, matching `web/src/components/ui/feedbackMessages.ts`);
undo / redo — «Отменить» / «Вернуть» (earlier) / «Отменить действие» / «Повторить действие» (here); the tenant — «компания»
(earlier, from `web/src/i18n/designerErrorMessages.ts`) / «организация» (here, from `web/src/pages/scheduledJobs/scheduledJobsMessages.ts`,
`web/src/pages/tasks/taskMessages.ts`, `docs/bp/designer.ru.md`); `showTestRuns` — «Показать тестовые версии» / «Показать версии пробных
запусков»; `rollback` — «Вернуться к версии…» / «Вернуть прежнюю версию…»; `pageEyebrow` — «Процессы» / «Бизнес-процессы»;
связь между шагами — «переход» (earlier) / «связь» (here; the Russian term of BPMN per S3 is «Поток управления»).

**Rows this page has that the earlier page does not** (it read three files, so everything outside them is new):

- Raw English status codes on the Russian screens (`web/src/components/ui/StatusBadge.tsx` and its six call sites) next to Russian filters.
- Screens with no Russian at all: `DlqPage`, `WebhooksPage`, `PromotionReviewListPage`, `PromotionReviewPage`,
  `DefinitionRollbackPage`, the messages of `DefinitionEditorPage`, `PropertyPanel`, `NodePalette`, `ValidationSummaryBar`,
  `ReleaseCheckPanel`, `DefinitionEditorTabs`.
- Server texts reaching the user (`web/src/api/client.ts`; `lib/letflow/api/error.ex`; four screens). The earlier page states
  the opposite — «the web maps the codes through DE, so the user sees DE, not the server text» — which holds for the diagram
  view only; the four places in section E show `err.message` or the server `detail` as is.
- The other catalogues of the area: `instancesMessages`, `instanceDetailMessages`, `taskMessages`, `scheduledJobsMessages`,
  `entitiesMessages`, `navMessages`, `feedbackMessages` — with the rows «экземпляр», «администратор тенанта» / «арендатор»,
  «запись» / «сущность», «вид» / «представление», «схема» / «граф», «повтор» / «повторить», the three-form plurals of
  `web/src/i18n/processDiagramMessages.ts` and `web/src/pages/tasks/taskMessages.ts`, the `lede` of the task inbox, the menu path
  «Модули», `hint.badKey`, the two `variableError` texts, the `PT15M` hint, the correlation key and the JSON example.
- Mobile: the earlier page names one key (`apps/mobile/lib/i18n/l10n/app_ru.arb`) and says «The mobile app has no designer screen». The home screen
  lists process definitions (`apps/mobile/lib/definitions/tenant_home_screen.dart`) under the title «Определения» (`apps/mobile/lib/i18n/l10n/app_ru.arb`), and
  `apps/mobile/lib/i18n/l10n/app_ru.arb` are the mobile counterparts of the web rows on permission wording and the inbox name.

**Sources.** The earlier page cites three external sources (BPMN 2.0, a Microsoft Russian style guide, ISO 8601) with its own marks.
This page cites the same family with its own: S1 (BPMN 2.0 — date, formal URL, element names verified; the text not opened), S2
(ГОСТ Р 7.0.64-2018 — read, п. 4.4.3 quoted), S3 (Russian BPMN vocabulary), S4 (Microsoft's Russian UI terms — UNVERIFIED), S5
(the product's strings, `file:line`). A term that rests on a source that could not be checked is marked UNVERIFIED.
