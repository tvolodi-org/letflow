<!-- Russian text review of the screens of the area `designer` (docs/bp/designer.json), written blind: the earlier page
     docs/bp/designer.ru-review.md was NOT opened before this page was written (task T-4092, canary of MiniMax-M4).
     Docs only: no string was edited, nothing was run on QA.
     Read at revision origin/main 893cfaba0 (merged into this branch): web/src (pages/definitions, pages/instances,
     pages/tasks, pages/entities, pages/dlq, pages/promotions, pages/solution-packs, pages/mappings,
     pages/scheduledJobs, components/canvas, components/diagram, components/ui, components/layout, i18n, api/client.ts),
     apps/mobile/lib/i18n/l10n/app_ru.arb and the screens that use those keys, lib/letflow/api/error.ex.
     Sources of terms: (1) the Russian strings of the product itself, cited file:line; (2) docs/bp/designer.ru.md and
     docs/bp/designer.json (the area's own process map). No external standard was opened in this session, so no clause
     number is quoted anywhere; a term that only one source supports is marked UNVERIFIED.
     Checks of this file: 1. Scope: documentation, no scenario, no tenant. 2. Actors: none invented; roles are only
     quoted from the strings. 3. Host and screens: routes read in web/src/router.tsx:148-235. 4. Data: none.
     5. Executable: not a scenario. 6. Dry run: not applicable. -->

# Дизайнер процессов: вычитка русских текстов экранов (M4)

Как читать. Одна строка таблицы — одно место в коде. «Текст сейчас» приведён дословно. «Проблема» — одна из:
**термин** (неверное слово), **несогласованно** (на разных экранах одно и то же названо по-разному),
**нет русского** (экран или сообщение остаётся английским), **машинный** (звучит как перевод машины),
**технический** (понятно только разработчику), **грамматика** (числительные, знаки, кавычки).
«Предлагаемый текст» — рекомендация; решение о замене принимает владелец, строки в коде не менялись.

## Словарь

| Термин | Как пишется в продукте | Источники |
|---|---|---|
| процесс (process definition) | «Бизнес-процессы» в меню и списке; «Процесс» в заданиях по расписанию и во входящих задачах; «Определение» на схеме, на доске экземпляров и в мобильном приложении | `web/src/pages/definitions/definitionsMessages.ts:133`; `web/src/pages/scheduledJobs/scheduledJobsMessages.ts:42`; `web/src/pages/tasks/taskMessages.ts:151`; `web/src/i18n/processDiagramMessages.ts:14`; `web/src/pages/instances/instancesMessages.ts:86`; `apps/mobile/lib/i18n/l10n/app_ru.arb:18`; `docs/bp/designer.ru.md` (заголовки «определение процесса») |
| активный / действующий | статус «Активно» в списке; «действующие процессы» в подборе подпроцесса | `definitionsMessages.ts:158`; `processDiagramMessages.ts:198` |
| право (permission) | «прав» / «права» / «разрешение» / «право» в четырёх разных местах | `web/src/components/ui/feedbackMessages.ts:62`; `taskMessages.ts:173`; `definitionsMessages.ts:145`; `web/src/i18n/designerErrorMessages.ts:36`; `app_ru.arb:37` |
| администратор организации | «администратор организации», «администратор компании», «администратор тенанта», «администратор платформы» | `taskMessages.ts:173`; `scheduledJobsMessages.ts:6`; `designerErrorMessages.ts:35`; `web/src/i18n/entitiesMessages.ts:300`; `docs/bp/designer.ru.md` («администратор организации») |
| запись (record) | «Записи» в списке записей; «тип сущности» в отчётах | `entitiesMessages.ts:291`; `entitiesMessages.ts:308`; `docs/bp/designer.ru.md` («тип записи») |
| вид (view) | «Вид определения», «Вид схемы»; «Представление» в сохранённых видах списка | `processDiagramMessages.ts:14`; `processDiagramMessages.ts:441`; `entitiesMessages.ts:357` |
| схема (diagram/graph) | «Схема процесса»; «Граф» на странице экземпляра | `processDiagramMessages.ts:12`; `web/src/pages/instances/instanceDetailMessages.ts:130` |
| экземпляр (instance) | «Экземпляры» в меню и на доске; казахский вариант того же пункта — «Орындалып жатқан процестер» (идущие процессы) | `web/src/components/layout/navMessages.ts:95`; `navMessages.ts:162` (kk) |

## A. «Определение» против «процесс» — несогласованно

Один и тот же объект на экранах назван двумя словами. В списке и в меню это «Бизнес-процессы», в редакторе схемы,
на доске экземпляров и в мобильном приложении — «определение» (калька с *definition*). Предлагается оставить
«определение» только там, где речь о техническом артефакте (выгрузка, номер, снимок), а в текстах для пользователя
писать «процесс».

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `processDiagramMessages.ts:14` `view.group` | Вид определения | несогласованно | Вид процесса |
| `processDiagramMessages.ts:23` `empty.title` | В этом определении пока нет шагов | несогласованно | В этом процессе пока нет шагов |
| `processDiagramMessages.ts:117` `edit.copyNote` + `web/src/components/diagram/DiagramEditPane.tsx:259` | Определение в статусе {status}. | несогласованно + нет русского: `{status}` — сырой код (`DRAFT`, `ACTIVE`), вставляется без перевода | Процесс в статусе «{status}». (подставлять русский статус из `definitionsMessages.ts:157-160`) |
| `processDiagramMessages.ts:155` `edit.pageEyebrow` | Определения | несогласованно | Бизнес-процессы |
| `processDiagramMessages.ts:95` `details.subDefinition` | Вызываемое определение | несогласованно | Вызываемый процесс |
| `processDiagramMessages.ts:422` `versions.lede` | Сравните две версии этого определения на одной схеме. | несогласованно | Сравните две версии этого процесса на одной схеме. |
| `processDiagramMessages.ts:158` `edit.tooBig` | Слишком велика для правки на рисунке (больше {max} шагов) | несогласованно, машинный («на рисунке») | Слишком большой для редактирования в виде схемы (больше {max} шагов) |
| `instancesMessages.ts:86`, `:87`, `:94` | Определение / Введите название определения / Название определения | несогласованно | Процесс / Введите название процесса / Название процесса |
| `instancesMessages.ts:75` `emptyHint` | Запустите его из определения процесса. | несогласованно | Запустите его из списка процессов. |
| `instancesMessages.ts:102` `invalidDefinition` | Выберите действующее название активного определения. | машинный, несогласованно (в одной фразе и «действующее», и «активное») | Выберите процесс с активной версией. |
| `instanceDetailMessages.ts:113`, `:114`, `:117` | Снимок определения / ID определения / Текущая версия определения | несогласованно | Снимок процесса / ID процесса / Текущая версия процесса |
| `definitionsMessages.ts:186` `importExists` | Определение с таким названием и версией уже существует. | несогласованно | Процесс с таким названием и версией уже существует. |
| `designerErrorMessages.ts:44` `http_409` | Определение было изменено или уже не черновик. Перезагрузите его и повторите. | несогласованно; «перезагрузите» неоднозначно | Процесс был изменён или уже не черновик. Обновите страницу и повторите. |
| `app_ru.arb:18`, `:19` (экран `apps/mobile/lib/definitions/tenant_home_screen.dart:129`, `:164`; список — `DefinitionCacheEntry`, строка `:49`) | Определения / Пока нет определений | несогласованно, машинный | Процессы / Процессов пока нет |
| `app_ru.arb:20` | Неподдерживаемый тип определения | несогласованно, машинный | Этот тип процесса не поддерживается |

## B. «Действующий» против «активный»; «опубликовать» против «активировать» — несогласованно

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `processDiagramMessages.ts:198`, `:203` `sub.loading`, `sub.chosenMissing` | Загружаем действующие процессы… / У процесса «{name}» нет действующей версии. Выберите действующий процесс. | несогласованно: статус в списке назван «Активно» (`definitionsMessages.ts:158`), в `docs/bp/designer.ru.md` — «действующая версия» | Загружаем активные процессы… / У процесса «{name}» нет активной версии. Выберите активный процесс. |
| `definitionsMessages.ts:136` `publish` и `:165` `activate` | Опубликовать сохранённую версию / Активировать | несогласованно: обе кнопки вызывают одно и то же действие (`DefinitionEditorPage.tsx:730` и `DefinitionListPage.tsx:271` — `useActivateDefinition`), в `docs/bp/designer.ru.md` оно названо «включить» | Одно слово на обоих экранах: «Сделать версию активной» (кнопка) и «Версия активна» (результат, уже есть в `:140`) |
| `definitionsMessages.ts:167` `archiveRefused` | Не удалось архивировать версию. Архивировать можно только устаревшую версию, и для этого нужно право на архивирование. | машинный: два разных отказа слиты в одну фразу | Не удалось архивировать версию. Архивировать можно только устаревшую версию. Если версия устаревшая — обратитесь к администратору: нужны права на архивирование. |

## C. «Экземпляр» — машинный

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `instancesMessages.ts:74`, `:76`, `:77`; `navMessages.ts:95` | Экземпляров процессов пока нет. / Экземпляры / Запустить экземпляр | машинный (калька с *instance*). Казахский вариант того же пункта меню — «Орындалып жатқан процестер», то есть «идущие процессы» (`navMessages.ts:162`); русский от него отстаёт | Запущенных процессов пока нет. / Запущенные процессы / Запустить процесс |
| `instanceDetailMessages.ts:96` `title` | Экземпляр | машинный | Запущенный процесс |
| `definitionsMessages.ts:140` `published` | Версия активна. Новые экземпляры будут использовать её. | машинный | Версия активна. Новые запуски будут использовать её. |
| `instanceDetailMessages.ts:133` `graphHeading` | Граф процесса с токенами | технический: «токены» не объяснены; слово «граф» расходится со «схемой» (см. H) | Схема процесса с отметками выполнения (если термин «токен» сохраняется — добавить подсказку «точка, показывающая, где сейчас процесс»). UNVERIFIED: общепринятый русский термин BPMN в этой сессии не проверялся |

## D. Русского текста нет

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `web/src/components/ui/StatusBadge.tsx:111` (`{status}`) — `DefinitionListPage.tsx:253`, `:485`; `DefinitionEditorPage.tsx:823`; `DefinitionVersionsPane.tsx:116`; `InstanceBoardPage.tsx:321`; `InstanceDetailPage.tsx:203` | DRAFT / ACTIVE / DEPRECATED / ARCHIVED; ACTIVE / COMPLETED / CANCELLED / ERROR | нет русского: на том же экране фильтр статусов на русском (`DefinitionListPage.tsx:409-412` — «Черновик», «Активно», «Устарело», «В архиве»), а столбец показывает сырой код | Черновик / Активно / Устарело / В архиве; Активен / Завершён / Отменён / Ошибка |
| `DefinitionEditorPage.tsx:545`, `:548`, `:556`, `:566`, `:580` | Graph must contain a START node. / …END node. / {TYPE} node "{id}" has no name. / EXCLUSIVE_GATEWAY "{id}" should have at least 2 outgoing edges. / SUB_PROCESS "{id}" interface: {message} | нет русского: вкладка «Редактор» показывает английские замечания проверки | В схеме должно быть начало. / В схеме должен быть конец. / У шага «{id}» не указано название. / У шлюза «{id}» должно быть не меньше двух исходящих связей. / Интерфейс подпроцесса «{id}»: {message} |
| `DefinitionEditorPage.tsx:343`, `:405`, `:410`, `:428`, `:443`, `:521`, `:523` | Merge save failed / Definition not found / Export failed / Canvas not ready. / Fix validation errors before saving: SUB_PROCESS … / Invalid condition / Invalid graph data, Save failed | нет русского | Не удалось сохранить. / Процесс не найден. / Не удалось выгрузить. / Схема ещё не готова. / Перед сохранением исправьте замечания: подпроцесс «{id}» — {message} / Неверное условие / Неверные данные схемы, Не удалось сохранить. |
| `web/src/components/canvas/PropertyPanel.tsx:348`, `:356-359`, `:363`, `:373`, `:424`, `:433`, `:443`, `:467`, `:481`, `:545`, `:592` | Assignee Type / Not set, Role, User, Group / Assignee Ref / Form Schema / Bound Service / Script Key / Script Version / Timer Duration / Interface (inputs/outputs contract) / Name / Connection | нет русского: те же поля в панели «Править схему» уже переведены (`processDiagramMessages.ts:182-184`, `:192-194`) | Тип исполнителя / Не задано, Роль, Пользователь, Группа / Исполнитель / Схема формы / Привязанный сервис / Ключ скрипта / Версия скрипта / Длительность таймера / Интерфейс (входы и выходы) / Название / Связь |
| `web/src/components/canvas/NodePalette.tsx:11-18`, `:21` (показан на `DefinitionEditorTabs.tsx:78`) | Start, End, Human Task, Service Task, Exclusive Gateway, Parallel Gateway, Timer, Sub-process; Events, Tasks, Gateways | нет русского + несогласованно: те же типы шагов на схеме названы «Начало», «Конец», «Задача пользователя», «Сервисная задача», «Решение», «Параллельно» (`processDiagramMessages.ts:54-62`) | Начало, Конец, Задача пользователя, Сервисная задача, Решение, Параллельно, Таймер, Подпроцесс; События, Задачи, Шлюзы |
| `web/src/components/canvas/ValidationSummaryBar.tsx:44`, `:46`; `ReleaseCheckPanel.tsx:58`, `:81-82`, `:121` | {n} error(s) / {n} warning(s) / All rules passed a fresh check at {time}. / Release blocked — {n} problem(s) found on submission / Release check failed: {message} | нет русского | Ошибок: {n} / Предупреждений: {n} / Все правила проверены повторно в {time}. / Публикация отклонена: найдено проблем — {n} / Проверка перед публикацией не выполнена: {message} |
| `web/src/pages/dlq/DlqPage.tsx` (весь файл, 532 строки, кириллицы нет; `:356-360`) | All statuses / Pending / Retrying / Resolved / Discarded | нет русского: пункт меню на русском — «Очередь ошибок» (`navMessages.ts:100`) | Все статусы / Ожидает / Повторяется / Исправлено / Отброшено |
| `web/src/pages/dlq/WebhooksPage.tsx:215`, `:253`, `:276`, `:298-299` | Webhook Subscriptions / Create subscription / Event types / Save / Cancel | нет русского: пункт меню — «Вебхуки» (`navMessages.ts:101`) | Подписки на события / Новая подписка / Типы событий / Сохранить / Отмена |
| `web/src/pages/promotions/PromotionReviewListPage.tsx:93`, `:127-128`; `web/src/pages/definitions/PromotionReviewPage.tsx:58` | All statuses / Status / Definition / Promotion Review | нет русского: пункт меню — «Проверка переноса» (`navMessages.ts:99`) | Все статусы / Статус / Процесс / Проверка переноса |
| `web/src/pages/definitions/DefinitionRollbackPage.tsx:141`, `:255-258`, `:263-264` | Roll back process definition / Version {n} is already the active version… / The rollback could not be completed ({message}). No change was made — try again. | нет русского | Вернуть прежнюю версию процесса / Версия {n} уже активна — возвращать не к чему. / Не удалось вернуть прежнюю версию ({message}). Ничего не изменено — повторите попытку. |
| `web/src/pages/definitions/DefinitionEditorTabs.tsx:99` | Raw Graph JSON (debug) | нет русского, технический | Исходный JSON схемы (для отладки) |

## E. Сообщения сервера доходят до пользователя на английском

`web/src/api/client.ts:139`, `:177` строят текст ошибки из `title`/`message` тела ответа; сервер отдаёт английские
заголовки (`lib/letflow/api/error.ex:158` «Bad Request», `:185` «Forbidden», `:202` «Not Found», `:236` «Conflict»,
`:401` «Record Version Conflict», `:467` «Entity Type Is Managed by a Module»). Везде, где экран показывает
`err.message`, русский пользователь видит английский текст, иногда вместо уже готового русского.

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `DefinitionListPage.tsx:181`, `:187` | `apiErr.message` (английский заголовок сервера) | нет русского: готовые строки `definitionsMessages.ts:185` `importInvalid` и `:187` `importUnreadable` используются только как запасной вариант | Показывать `importInvalid` / `importUnreadable`; для 422 без известного кода — «Файл не подходит: проверьте, что он выгружен из раздела «Бизнес-процессы».» |
| `DefinitionEditorPage.tsx:343`, `:407`, `:523` | `err.message` | нет русского | Как в `designerErrorMessages.ts`: подобрать текст по коду отказа, для неизвестного — `fallback` (`:48`) |
| `web/src/pages/entities/EntityListBrowserPage.tsx:55-63` | `detail` сервера (английский) или `title`; запасной текст «An error occurred» | нет русского: русская строка `entities.crud.list.loadError` есть (`entitiesMessages.ts:292`), но её использует только `EntityCrudPage.tsx:365` | Не удалось загрузить записи. (плюс текст по коду отказа, если он известен) |
| `DefinitionRollbackPage.tsx:263` | The rollback could not be completed ({rollbackError.message}). | нет русского | см. D |

## F. «Право» / «разрешение» / «права» — несогласованно

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `definitionsMessages.ts:145` `noEditPermission` | Нет разрешения на изменение | несогласованно | Нет прав на изменение |
| `designerErrorMessages.ts:36` `platform_call_permission_required` | У вас нет права использовать эту функцию. Обратитесь к администратору. | несогласованно (единственное число, «администратор» без уточнения) | У вас нет прав на использование этой функции. Обратитесь к администратору организации. |
| `taskMessages.ts:173` `errForbidden`; `web/src/components/ui/feedbackMessages.ts:62` `saveForbidden` | У вас нет прав на это действие. Обратитесь к администратору. / … к администратору организации. | несогласованно: в одном месте «администратору», в другом «администратору организации» | У вас нет прав на это действие. Обратитесь к администратору организации. |
| `app_ru.arb:37` | У вас нет разрешения на выполнение этой задачи. | несогласованно с веб-версией | У вас нет прав на выполнение этой задачи. |
| `entitiesMessages.ts:414` `reports.run.missingAccess` | Для запуска отчёта нужно право на агрегирующие запросы. | технический | Для запуска отчёта нужно право на построение отчётов. |

## G. Администратор и организация — четыре варианта

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `entitiesMessages.ts:300` `crud.form.restrictedFieldError` | У вас нет прав на запись защищённого поля. Обратитесь к администратору тенанта. | термин: «тенант» — юридический термин (арендатор), в продукте организация называется «организация» (`scheduledJobsMessages.ts:6`, `taskMessages.ts:173`, `docs/bp/designer.ru.md`) | У вас нет прав на запись защищённого поля. Обратитесь к администратору организации. |
| `processDiagramMessages.ts:227`, `:334` `platform.forbidden`, `notify.forbidden` | Каталог платформенных функций недоступен в этом арендаторе. / Каталог шаблонов недоступен в этом арендаторе. | термин, несогласованно | … недоступен в вашей организации. |
| `designerErrorMessages.ts:35` `platform_call_not_allowed` | Эта функция не разрешена в вашей компании. | несогласованно («компания» против «организации») | Эта функция не разрешена в вашей организации. |
| `taskMessages.ts:172` `errModuleUpgrade` | Этой компании нужно обновить модуль… Администратор организации должен запустить обновление модуля… | несогласованно: в одной фразе «компания» и «организация» | Этой организации нужно обновить модуль… Администратор организации должен запустить обновление модуля… |
| `designerErrorMessages.ts:24` `platform_call_activator_required` | Активировать этот процесс может только администратор платформы. Попросите его об этом. | машинный («попросите его об этом») | Сделать этот процесс активным может только администратор платформы. Обратитесь к нему. |

## H. «Запись» / «сущность», «вид» / «представление», «схема» / «граф»

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `entitiesMessages.ts:308` `crud.notFound`; `:365`, `:389` | Неизвестный тип сущности. / Тип сущности | несогласованно: в том же каталоге объект назван «записью» (`:291`), в `docs/bp/designer.ru.md` — «тип записи» | Неизвестный тип записи. / Тип записи |
| `entitiesMessages.ts:357`, `:358`, `:367` | Представление / (без представления) / Название представления | несогласованно: «вид» в `processDiagramMessages.ts:14`, `:441` | Вид / (без вида) / Название вида |
| `instanceDetailMessages.ts:119`, `:130`, `:133` | Для этого экземпляра нет снимка графа. / Граф / Граф процесса с токенами | несогласованно: на схеме процесса — «Схема процесса» (`processDiagramMessages.ts:12`), в казахском варианте той же вкладки — «Сызба», то есть «Схема» (`instanceDetailMessages.ts:174`) | Для этого процесса нет снимка схемы. / Схема / Схема процесса с отметками выполнения |
| `instanceDetailMessages.ts:136` `scrubberFailed` | Не удалось загрузить ползунок хронологии. | технический («ползунок») | Не удалось загрузить шкалу времени. |

## I. Одно слово в разных значениях

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `processDiagramMessages.ts:443`, `:444` `replay.modeReplay`, `replay.controls` | Повтор / Шаги повтора | несогласованно: «Повторить» — это и «повторить действие» (`:134` Redo), и «повторить попытку» (`:229`, `:340` Try again) | Воспроизведение / Шаги воспроизведения; для Redo — «Повторить действие», для Try again — «Повторить попытку» |
| `processDiagramMessages.ts:133` `edit.undo`, `:140` `edit.discard`, `:127` `edit.discardConfirm` | Отменить / Отменить изменения / Отменить все несохранённые изменения схемы? | несогласованно: «отменить» означает и отмену действия, и сброс правок, и отмену экземпляра (`taskMessages.ts:177`) | Отменить действие / Сбросить изменения / Сбросить все несохранённые изменения схемы? |
| `processDiagramMessages.ts:174`, `:353` | у шага нет маршрута, пока не указан скрипт | несогласованно: «маршрут» здесь — привязка шага, а в `:215` и `:417` — исходящая связь шлюза | у шага не задано действие, пока не указан скрипт |
| `processDiagramMessages.ts:231` `platform.arguments` против `designerErrorMessages.ts:25-31` | Аргументы / Не заполнен обязательный параметр функции | несогласованно | Параметры / Не заполнен обязательный параметр функции |
| `processDiagramMessages.ts:114`, `:130`, `:399` против `:156` | Править схему / Правка схемы / …правятся в редакторе — против «Редактируйте процесс на схеме» | несогласованно, «править» — разговорное | Редактировать схему / Редактирование схемы / …редактируются в редакторе |
| `processDiagramMessages.ts:235` `platform.source.unset` против `:323` `notify.source.unset` | Не задано / Не заполнено | несогласованно (один и тот же элемент выбора источника) | Не задано (в обоих) |
| `processDiagramMessages.ts:253` `announce.platformSelected` | Шаг теперь вызывает платформенную функцию {name} | грамматика: имя без кавычек, в остальных строках — «{name}» | Шаг теперь вызывает платформенную функцию «{name}» |
| `taskMessages.ts:137` `lede` | Документы, которые ждут проведения, утверждения или сторнирования. | термин: входящие задачи — общий список (`docs/bp/designer.json`, BP-DESIGNER-16), а подпись говорит только о складских документах | Задачи, которые ждут вашего действия. |
| `taskMessages.ts:167` `errNotHeld` | У вас нет роли, на которую назначена эта задача. | машинный | Эта задача назначена на роль, которой у вас нет. |

## J. Машинный перевод и технический жаргон

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `processDiagramMessages.ts:216` `hint.badKey` | Строчные буквы, цифры и _, начинать с буквы (до 64). | машинный, неполный: правило — `^[a-z][a-z0-9_]{0,63}$` (`web/src/utils/canvas/graphEdit.ts:20`), то есть только латинские буквы; «до 64» не сказано чего | Только строчные латинские буквы, цифры и подчёркивание; начинается с буквы; не длиннее 64 символов. |
| `processDiagramMessages.ts:240`, `:327` `platform.variableError`, `notify.variableError` | Имя переменной: не пустое, без точки и не имя системы. | машинный («не имя системы»); правило — имя `_sys` или начинается с `_sys.` (`web/src/utils/canvas/platformCall.ts:71-74`); в `:277` то же правило сформулировано понятно | Имя переменной: не пустое, без точки и не начинается с _sys. |
| `processDiagramMessages.ts:194` `field.duration` + `web/src/components/diagram/NodeEditPanel.tsx:326` | Длительность (ISO 8601), подсказка «PT15M» | технический: подсказка состоит из кода формата без объяснения | Длительность (формат ISO 8601), подсказка «например, PT15M — 15 минут» |
| `processDiagramMessages.ts:74` `details.startInputs` | Входные переменные запуска | машинный | Переменные, передаваемые при запуске |
| `processDiagramMessages.ts:399` `structuredInEditor` | Формы, записи модуля, интерфейс и адрес правятся в редакторе | машинный, неоднозначный («записи модуля» — записи или запись в модуль) | Формы, операции записи в модуль, интерфейс и адрес редактируются в редакторе |
| `processDiagramMessages.ts:459` `replay.none` | Вид «Сейчас» показывает путь, выведенный из событий задач. | машинный | Вид «Сейчас» показывает путь, построенный по событиям задач. |
| `processDiagramMessages.ts:311` `notify.fileNameError` | Только простое имя: без разделителя, без «..», без буквы диска. | машинный («буква диска») | Только простое имя: без разделителя пути, без «..», без имени диска (например, C:). |
| `processDiagramMessages.ts:67` `state.pending` | Не достигнуто | машинный | Ещё не начато |
| `instancesMessages.ts:97` `correlationKey`; `taskMessages.ts:151` `correlation` | Ключ корреляции (необязательно) / Ключ корреляции | технический: термин не объяснён ни на одном экране | Ключ связи (необязательно) + подсказка «общий признак, по которому находят связанные запуски одного процесса» |
| `instancesMessages.ts:98` `initialVariables` | Начальные переменные (объект JSON) | технический, нет примера (в `scheduledJobsMessages.ts:48` пример есть) | Начальные переменные (JSON-объект), например `{"site": "A"}` |
| `scheduledJobsMessages.ts:58` `error.invalid_scope_node` | Узел области недоступен. | технический, нет указания, что делать | Выбранный узел структуры недоступен. Выберите другой. |
| `scheduledJobsMessages.ts:64` `error.api_token_not_allowed` | Войдите как человек, чтобы создать или включить задание; токен API не подходит. | машинный («как человек») | Это действие недоступно для API-токена. Войдите в систему как пользователь. |
| `definitionsMessages.ts:169` `showTestRuns` | Показать версии тестовых прогонов | машинный | Показать версии пробных запусков |
| `definitionsMessages.ts:172` `rollback` | Откатить… | разговорное, технический | Вернуть прежнюю версию… |
| `definitionsMessages.ts:185` `importInvalid` | Неверный файл: ожидается JSON-файл экспорта BPM | технический («экспорт BPM») | Неверный файл: нужен JSON-файл, выгруженный из раздела «Бизнес-процессы». |
| `entitiesMessages.ts:392`, `:397`, `:420` | Агрегаты / Добавить агрегат / Добавьте хотя бы один агрегат (функцию и поле, кроме count). | технический | Итоги / Добавить итог / Добавьте хотя бы один итог (показатель и поле; для количества поле не нужно). |
| `entitiesMessages.ts:432`, `:434`, `:435` | Список группировки недопустим. / Столбцы недопустимы. / Сортировка недопустима: нужны столбцы и известное поле. | машинный | Не удалось разобрать список группировки. / Не удалось разобрать список столбцов. / Не удалось разобрать сортировку: нужны столбцы и существующее поле. |
| `entitiesMessages.ts:447` `admin.landing.examAssignmentGap` | Известное ограничение: … Назначения записываются только оператором через seed/release, пока не будет реализовано требование… | технический: служебная заметка с внутренними словами («seed/release», номер требования) показана пользователю | «Назначить экзамен конкретным кандидатам с этого экрана пока нельзя. Обратитесь к администратору организации.» |
| `app_ru.arb:72` `maintenance.orders.cut` | Показаны первые 1000 задач из вашего входящего; список обрезан. | машинный («входящее» — калька с *inbox*; в веб-версии список назван «Мои задачи», `taskMessages.ts:137`) | Показаны первые 1000 задач из списка «Мои задачи»; остальные не показаны. |

## K. Грамматика и формат

| Место | Текст сейчас | Проблема | Предлагаемый текст |
|---|---|---|---|
| `processDiagramMessages.ts:27`, `:80`, `:96`, `:158` | Определение большое ({count} шагов). / Форма: полей {count} / Других атрибутов: {count} / больше {max} шагов | грамматика: в русском три формы числительного, а в каталоге форма с числом используется только в `:139` | `{count, plural, one {# шаг} few {# шага} many {# шагов} other {# шага}}` (аналогично для «поле» и «атрибут») |
| `taskMessages.ts:142` `linesMany` | Строк: {n} | грамматика: для 2, 3, 4 — «Строки: 2» | `{n, plural, one {# строка} few {# строки} many {# строк} other {# строки}}` |
| `definitionsMessages.ts:153`, `:174`, `:184` | Поиск процессов... / Загрузка версий... / Создание... | грамматика: три точки из ASCII, рядом строки с «…» (`:137`, `:143`, `:154`) | «…» во всех строках |
| `definitionsMessages.ts:141` `publishFailed` | Не удалось опубликовать. Исправьте ошибки ниже и повторите попытку. | несогласованно: в `:139` и `processDiagramMessages.ts:157` то же самое названо «проблемами» | Не удалось опубликовать. Исправьте проблемы ниже и повторите попытку. |
| `designerErrorMessages.ts:46` `conflict_duplicate` | Процесс с таким именем и версией уже есть. | несогласованно: поле называется «Название» (`definitionsMessages.ts:176`), в `:186` — «с таким названием» | Процесс с таким названием и версией уже есть. Измените версию и повторите. |
| `processDiagramMessages.ts:121` `edit.stale.reload` | Перезагрузить | неоднозначно (перезагрузить процесс или страницу) | Обновить страницу |
| `taskMessages.ts:172` `errModuleUpgrade` | … запустить обновление модуля (Администрирование > Модули) … | термин: пункта «Модули» в меню нет; есть «Жизненный цикл модулей» (`navMessages.ts:116`), экран — `web/src/pages/admin/moduleLifecycle/` | … запустить обновление модуля (Администрирование > Жизненный цикл модулей) … |
| `designerErrorMessages.ts:48` `fallback` | Что-то пошло не так. Проверьте процесс и повторите; если не помогает, обратитесь к администратору. | разговорное («если не помогает») | Что-то пошло не так. Проверьте процесс и повторите попытку; если ошибка повторяется, обратитесь к администратору организации. |

## L. Что не проверялось

- Казахские тексты (`kk`) не вычитывались; они использовались только как свидетельство расхождения (строки H).
- Внешние стандарты и словари (ISO/IEC 19510, ГОСТ Р ИСО 9001) в этой сессии не открывались, номера пунктов не приводятся.
  Термины «токен», «шлюз», «агрегат» оставлены как рекомендация к обсуждению — UNVERIFIED.
- Строки `web/src/i18n/importMessages.ts`, `solutionOverridesMessages.ts`, `integrationMappingsMessages.ts`,
  `web/src/pages/admin/printTemplatesMessages.ts` в этот проход не читались построчно: они относятся к
  BP-DESIGNER-08, -05, -19, -21, но их вычитка — отдельная работа.
- Мобильные экраны: прочитаны ключи `app_ru.arb`, которые использует главный экран (`tenant_home_screen.dart`) и
  задачи (строки 1-80 файла); в файле 417 ключей, остальные не вычитывались. Утверждение `docs/bp/designer.ru.md` «apps/mobile has no screen of
  this area (UNVERIFIED)» уточняется: главный экран мобильного приложения показывает список определений процессов
  (`tenant_home_screen.dart:49`, `:110`).

## Compared with designer.ru-review.md

The earlier page (`docs/bp/designer.ru-review.md`, T-4000, read at `origin/main` 4c64b8da6) was opened only after this page
was written. Its line numbers still resolve to the keys it names at the revision read here (893cfaba0): checked
`processDiagramMessages.ts:26, 54-60, 67-68, 80, 86, 93, 119, 138, 142, 155, 158, 161-162, 170, 172, 176-177, 180, 186, 194,
197, 213, 215, 251, 266`, `designerErrorMessages.ts:23-24, 34, 41-42, 44, 46`, `definitionsMessages.ts:133, 136, 140-141, 145,
158-160, 165, 169-170, 172, 186`. It read three files in full (`definitionsMessages.ts`, `processDiagramMessages.ts`,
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
| 16 (part) | `edit.stale.text`, `edit.field.subDefinition` | «Процесс изменился…», «Вызываемый процесс (подпроцесс)» | this page lists the other «определение» places (`:14`, `:23`, `:117`, `:155`, `:158`, `:422`, `:95`) but not these two |
| 18 | `edit.field.label` vs `edit.vars.name` | keep «Название» for a step and «Имя» for a variable | not noticed |
| 22 | `active`, `deprecated`, `archived` | «Активна» / «Устарела» / «В архиве» (the label names a version) | not noticed; this page quotes `:158` only in the glossary |
| 26 | `copyAsDraft` | «Создать черновик на основе версии» | not noticed |
| 29 | `details.platformFunction`, `edit.platform.useFunction`, `announce.platformCallRemoved`, `platform_call_malformed` | «функция платформы» in all four | not noticed as one row |
| 33 | `details.timeout` | «Время ожидания, мс» | judged acceptable and left out |
| 34 | `state.unclear` | «Не определено» | not noticed |
| 37 (part) | `edit.valid` | «Проблем нет» instead of «Без ошибок» | this page has the «проблемы»/«ошибки» row for `publishFailed` only |
| 40 | `multiple_start_form_nodes` | «Оставьте отметку на одном» | not noticed |
| 42 | `edit.sub.option` | no change (the kk form differs) | kk was out of scope here |

**Where the two pages propose different words for the same row** (the owner's choice, nothing is a production rule):
`noEditPermission` — «Нет права на изменение» (earlier) / «Нет прав на изменение» (here, matching `feedbackMessages.ts:62`);
undo / redo — «Отменить» / «Вернуть» (earlier) / «Отменить действие» / «Повторить действие» (here); the tenant — «компания»
(earlier, from `designerErrorMessages.ts:16`, `:35`) / «организация» (here, from `scheduledJobsMessages.ts:6`,
`taskMessages.ts:173`, `docs/bp/designer.ru.md`); `showTestRuns` — «Показать тестовые версии» / «Показать версии пробных
запусков»; `rollback` — «Вернуться к версии…» / «Вернуть прежнюю версию…»; `pageEyebrow` — «Процессы» / «Бизнес-процессы».

**Rows this page has that the earlier page does not** (it read three files, so everything outside them is new):

- Raw English status codes on the Russian screens (`StatusBadge.tsx:111` and its six call sites) next to Russian filters.
- Screens with no Russian at all: `DlqPage`, `WebhooksPage`, `PromotionReviewListPage`, `PromotionReviewPage`,
  `DefinitionRollbackPage`, the messages of `DefinitionEditorPage`, `PropertyPanel`, `NodePalette`, `ValidationSummaryBar`,
  `ReleaseCheckPanel`, `DefinitionEditorTabs`.
- Server texts reaching the user (`client.ts:139`, `:177`; `lib/letflow/api/error.ex`; four screens). The earlier page states
  the opposite — «the web maps the codes through DE, so the user sees DE, not the server text» — which holds for the diagram
  view only; the four places in section E show `err.message` or the server `detail` as is.
- The other catalogues of the area: `instancesMessages`, `instanceDetailMessages`, `taskMessages`, `scheduledJobsMessages`,
  `entitiesMessages`, `navMessages`, `feedbackMessages` — with the rows «экземпляр», «администратор тенанта» / «арендатор»,
  «запись» / «сущность», «вид» / «представление», «схема» / «граф», «повтор» / «повторить», the three-form plurals of
  `processDiagramMessages.ts:27`, `:96`, `:158` and `taskMessages.ts:142`, the `lede` of the task inbox, the menu path
  «Модули», `hint.badKey`, the two `variableError` texts, the `PT15M` hint, the correlation key and the JSON example.
- Mobile: the earlier page names one key (`app_ru.arb:20`) and says «The mobile app has no designer screen». The home screen
  lists process definitions (`tenant_home_screen.dart:49`, `:110`) under the title «Определения» (`app_ru.arb:18`, `:19`), and
  `app_ru.arb:37`, `:72` are the mobile counterparts of the web rows on permission wording and the inbox name.

**Sources.** The earlier page cites three external sources (BPMN 2.0, a Microsoft Russian style guide, ISO 8601) with its own
verification marks. This page cites no external source: only the product's strings (`file:line`) and the area's own map
(`docs/bp/designer.json`, `docs/bp/designer.ru.md`); every term that would need a standard or a dictionary is marked UNVERIFIED.
