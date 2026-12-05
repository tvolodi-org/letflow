# Русский текст экранов области tenant-admin — обзор M4

Слепой обзор (canary) русских строк экранов области `tenant-admin`: веб-приложение (`web/src`), мобильное
приложение (`apps/mobile`, файлы `.arb`) и сообщения сервера, которые видит пользователь. Документ только
читает код: строки не изменялись. Обзор сделан до чтения более ранней страницы
`docs/bp/tenant-admin.ru-review.md`; сравнение с ней — в последнем разделе.

- Прочитана ревизия: `origin/main` = `893cfaba0` (product repo, чтение через `git -C <product> show origin/main:<path>`).
- Состав области взят из `docs/bp/tenant-admin.json`: 48 записей, 22 экранные формы, 101 маршрут.
- Прочитаны каталоги (русские части): `usersMessages.ts`, `passwordResetMessages.ts`, `signInMessages.ts`,
  `groupsMessages.ts`, `tokensMessages.ts`, `storekeeperGrantMessages.ts`, `companySettingsMessages.ts`,
  `companyConfigMessages.ts`, `notificationTemplatesMessages.ts`, `printTemplatesMessages.ts`,
  `usersImportMessages.ts`, `approvalRulesMessages.ts`, `ledgerSettingsMessages.ts`, `numberSequencesMessages.ts`,
  `currenciesMessages.ts`, `officialFormsMessages.ts`, `auditMessages.ts`, `importMessages.ts`,
  `coreHelpMessages.ts`, `loginMessages.ts`, `dashboardMessages.ts`, `mySettingsMessages.ts`,
  `myProblemReportsMessages.ts`, `taskMessages.ts`, `feedbackMessages.ts`, `navMessages.ts`, `docLayouts.ts`,
  `moduleLifecycleErrors.ts`; страницы `UsersPage`, `UserDetailPage`, `GroupsPage`, `TokensPage`,
  `AppearanceSettingsPage`, `AuditLogPage`, `ModuleUninstallPage`, `TenantLayoutDefault`, `MySettingsPage`,
  `TaskInboxPage`, `TaskDetail`, `TaskList`; `apps/mobile/lib/i18n/l10n/app_{en,ru,kk}.arb`;
  сервер: `routers/identity.ex`, `routers/tenant_settings.ex`, `routers/tenant_config.ex`, `identity/tenant.ex`,
  `identity/sign_in.ex`, `identity/tenant_logo.ex`, `labels.ex`, `approval_rules.ex`, `ledger_settings.ex`,
  `currencies.ex`, `api/tenant_grants.ex`, `module_upgrade/{apply,rollback}.ex`.
- Не прочитаны (вне области или не успел): `moduleRolloutsMessages.ts` и `problemReportsMessages.ts`
  (экранные формы платформы, группа меню `platform`), `solutionOverridesMessages.ts` (кроме одной строки),
  `instanceDetailMessages.ts`, серверные сообщения остальных маршрутов области.
- Счёт «компания» против «организация»: `python3 -I count.py` по русским частям 23 каталогов —
  19 вхождений «компани» и 40 вхождений «организац».

## Словарь (источник каждого термина)

| Термин | Значение | Источник |
|---|---|---|
| организация | компания-арендатор (tenant) | собственные русские строки продукта: `companySettingsMessages.ts:29`, `navMessages.ts:119-120`; выбор слова — на усмотрение владельца |
| администратор организации | роль TENANT_ADMIN | `taskMessages.ts:173`, `feedbackMessages.ts:51` |
| API-токен, выпустить, отозвать | токен доступа | `tokensMessages.ts:91,92,118` |
| оформить документ, провести, сторнировать | состояния и действия документа | `taskMessages.ts:141,144,145,151`; «сторно» — бухгалтерский термин |
| номенклатура, партия, место хранения, материально ответственный | складские термины | `taskMessages.ts:150,152` |
| отрицательный остаток | настройка учёта | `ledgerSettingsMessages.ts` (заголовок и меню) |
| поле подстановки / заполнитель | placeholder в шаблоне | два разных слова в продукте: `notificationTemplatesMessages.ts:59` и `officialFormsMessages.ts:125-133` |
| столбец (вместо «колонка») | столбец таблицы Excel | UNVERIFIED: в русском интерфейсе Excel используется «Столбец»; проверить |
| десятичных знаков (вместо «дробные единицы») | minor unit валюты | UNVERIFIED: стандартный русский термин не проверен |
| WCAG AA | стандарт контраста | имя стандарта, оставить |

## A. Нет русского текста (экран или его часть на английском)

| Место | Сейчас | Проблема | Предложение |
|---|---|---|---|
| `ModuleUninstallPage.tsx:113` | `Module lifecycle` | нет перевода; в меню уже «Жизненный цикл модулей» (`navMessages.ts:116`) | «Жизненный цикл модулей» |
| `ModuleUninstallPage.tsx:116` | `Installed modules` | нет перевода | «Установленные модули» |
| `ModuleUninstallPage.tsx:118`, `:176` | `Rationale (required)` | нет перевода; на других экранах «Причина» (`ledgerSettingsMessages.ts`, `approvalRulesMessages.ts`) | «Причина (обязательно)» |
| `ModuleUninstallPage.tsx:129` | `Loading installed modules…` | нет перевода | «Загрузка установленных модулей…» |
| `ModuleUninstallPage.tsx:131` | `No installed modules.` | нет перевода | «Установленных модулей нет.» |
| `ModuleUninstallPage.tsx:136` | `['Module', 'Version', '']` | нет перевода | «Модуль», «Версия» |
| `ModuleUninstallPage.tsx:156`, `:204` | `Uninstall` | нет перевода | «Удалить модуль» |
| `ModuleUninstallPage.tsx:169`, `:193` | `Reactivate` | нет перевода | «Реактивировать» (как «Деактивировать» в `usersMessages.ts:102`) |
| `ModuleUninstallPage.tsx:170` | `Uninstalled modules are not listed. Type the module id to reactivate it.` | нет перевода | «Удалённые модули не показаны. Введите идентификатор модуля, чтобы реактивировать его.» |
| `ModuleUninstallPage.tsx:172` | `Module id` | нет перевода | «Идентификатор модуля» |
| `ModuleUninstallPage.tsx:202` | `Uninstall ${pending}?` | нет перевода | «Удалить модуль {id}?» |
| `ModuleUninstallPage.tsx:203` | `Running work blocks the uninstall. Data is kept, and you can reactivate the module later.` | нет перевода | «Незавершённая работа мешает удалению. Данные сохраняются; модуль можно реактивировать позже.» |
| `ModuleUninstallPage.tsx:24-27` | `This module still has running work…`, `Open instances`, `Open tasks`, `Finish or cancel the work and try again.` | нет перевода | «В этом модуле ещё есть незавершённая работа, поэтому его нельзя удалить.», «Открытых экземпляров: {n}», «Открытых задач: {n}», «Завершите или отмените работу и повторите попытку.» |
| `ModuleUninstallPage.tsx:34` | `Other installed modules depend on this one:` | нет перевода | «От этого модуля зависят другие установленные модули:» |
| `ModuleUninstallPage.tsx:63` | `Module ${id} is now ${status}.` | нет перевода; статус подставлен из ответа сервера как есть | «Модуль {id}: статус «{статус}».» (статус перевести, см. D) |
| `moduleLifecycleErrors.ts:9` | `Module not found, or this action is not available` | нет перевода | «Модуль не найден, либо это действие недоступно.» |
| `moduleLifecycleErrors.ts:10` | `You do not have access to this area. Contact your tenant administrator.` | нет перевода; тот же смысл уже по-русски в `feedbackMessages.ts:51` | «У вас нет доступа к этому разделу. Обратитесь к администратору организации.» |
| `moduleLifecycleErrors.ts:11` | `This module needs an upgrade before this action can be done.` | нет перевода | «Этот модуль нужно обновить, прежде чем это действие станет доступно.» |
| `moduleLifecycleErrors.ts:12` | `Something went wrong. Try again.` | нет перевода; тот же текст по-русски в `solutionOverridesMessages.ts:121` | «Что-то пошло не так. Повторите попытку.» |
| `GroupsPage.tsx:305` | `Groups` | нет перевода; в меню «Группы» (`navMessages.ts:103`) | «Группы» |
| `GroupsPage.tsx:309` | `+ New Group` | нет перевода | «+ Новая группа» |
| `GroupsPage.tsx:262,263,275,280` | `Name`, `Display name`, `Description`, `Actions` | нет перевода, хотя заголовок `Roles` в той же таблице переведён (`groupsMessages.ts:55`) | «Название», «Отображаемое имя», «Описание», «Действия» |
| `GroupsPage.tsx:286`, `:360` | `Manage members` | нет перевода | «Состав группы» |
| `GroupsPage.tsx:293` | `Delete` | нет перевода | «Удалить» |
| `GroupsPage.tsx:323` | `Create group` | нет перевода | «Создать группу» |
| `GroupsPage.tsx:326` | подпись из имени поля: `name`, `display name`, `description` | машинный вывод имени поля | «Название», «Отображаемое имя», «Описание» |
| `GroupsPage.tsx:335,336,370,490` | `Save`, `Cancel`, `Close`, `Cancel` | нет перевода | «Сохранить», «Отмена», «Закрыть», «Отмена» |
| `GroupsPage.tsx:448` | `Current members` | нет перевода | «Текущий состав» |
| `GroupsPage.tsx:451` | `This group has more than 50 members. The list below shows only the first 50 — some members may not appear.` | нет перевода | «В этой группе больше 50 участников. Показаны только первые 50 — некоторые участники могут не отображаться.» |
| `GroupsPage.tsx:458` | `No members in this group.` | нет перевода | «В этой группе нет участников.» |
| `GroupsPage.tsx:470` | `Remove` | нет перевода | «Исключить» |
| `GroupsPage.tsx:32` | `Unnamed group` | нет перевода | «Группа без названия» |
| `GroupsPage.tsx:356`, `:485` | `aria-label="Manage group members"`, `aria-label="Delete group"` | нет перевода (читает диктор) | «Управление составом группы», «Удаление группы» |
| `GroupsPage.tsx:487` | `Delete group?` | нет перевода | «Удалить группу?» |
| `AppearanceSettingsPage.tsx:118` | `Appearance` | нет перевода; ниже на той же странице русские разделы (`companySettingsMessages.ts`, `companyConfigMessages.ts`) | «Оформление» |
| `AppearanceSettingsPage.tsx:158` | `Primary brand colour` | нет перевода | «Основной фирменный цвет» |
| `AppearanceSettingsPage.tsx:169` | `title="Currently applied colour"` | нет перевода | «Применённый цвет» |
| `AppearanceSettingsPage.tsx:181` | `Saving…` / `Save` | нет перевода | «Сохранение…» / «Сохранить» |
| `AppearanceSettingsPage.tsx:90`, `:134` | `Appearance settings saved.`, `Appearance settings saved. The new colour is applied on this screen.` | нет перевода | «Настройки оформления сохранены.», «Настройки оформления сохранены. Новый цвет применён на этом экране.» |

## B. Текст противоречит правилу системы или логике

| Место | Сейчас | Проблема | Предложение |
|---|---|---|---|
| `GroupsPage.tsx:488` | `Delete {group} only if it is empty. This action cannot be undone.` | названо одно условие; сервер отказывает и за участников (`identity.ex:798`), и за привязку к роли (`identity.ex:800`) | «Удалить можно только пустую группу, не привязанную к роли. Отменить это действие нельзя.» |
| `groupsMessages.ts:74` | «Система отказалась удалить группу: она связана с ролью или содержит последнего администратора.» | текст нельзя увидеть: `GroupsPage.tsx:147` показывает его только для кодов `last_tenant_wide_admin` / `last_interactive_tenant_wide_admin` (`GroupsPage.tsx:52`), а удаление группы таких кодов не возвращает (`identity.ex:796-801`). Вместо него администратор видит «Этой записи больше нет. Обновите страницу.» (`feedbackMessages.ts:63`) для группы с участниками и «Запись тем временем изменили. Обновите страницу и повторите.» (`feedbackMessages.ts:64`) для группы, привязанной к роли | два текста: «Группу нельзя удалить: в ней есть участники. Сначала исключите их.» и «Группу нельзя удалить: она привязана к роли.» |
| `taskMessages.ts:172` | «…Администратор организации должен запустить обновление модуля (Администрирование > Модули)…» | в меню нет пункта «Модули»: есть «Жизненный цикл модулей» (`AppShell.tsx:87`, `navMessages.ts:116`), и на этом экране только удаление и реактивация (`ModuleUninstallPage.tsx:113-197`); обновление модуля администратору организации недоступно | «…Администратор организации должен обратиться к оператору платформы. Повтор не поможет.» |
| `coreHelpMessages.ts:104` | «…ничего не записывается, пока все строки не верны.» | смысл перевёрнут: запись ждёт, пока строки не станут верны | «…ничего не записывается, пока в файле остаются отклонённые строки.» |
| `coreHelpMessages.ts:111` | «Это не читаемый файл .xlsx…» | орфография | «Это нечитаемый файл .xlsx…» |
| `notificationTemplatesMessages.ts:52` | «Используйте только {поля}, перечисленные для каждого шаблона.» | фигурные скобки читаются как незаполненная подстановка; экран называет их «Поля подстановки» (`:59`) | «Используйте только поля подстановки, перечисленные для каждого шаблона.» |
| `companyConfigMessages.ts:86` | «Логотипа организации нет, либо логотип не включён в этой установке.» | «установка» — калька; правило — флаг платформы `:tenant_logo_upload_enabled` (`tenant_config.ex:107,113`) | «Логотипа организации нет, либо загрузка логотипов отключена на этой платформе.» |
| `signInMessages.ts:76` | «Пароль показан только один раз. Передайте его человеку; при первом входе он должен его сменить.» | «Передайте его человеку» звучит машинно; обещание «должен сменить» UNVERIFIED: в репозитории видно только, что служба входа возвращает временный пароль (`sign_in.ex:34`) | «Пароль показан только один раз. Передайте его сотруднику лично.»; обещание смены пароля подтвердить у владельца |

## C. Один и тот же смысл назван разными словами

| Место | Сейчас | Проблема | Предложение |
|---|---|---|---|
| `groupsMessages.ts:70,73`; `passwordResetMessages.ts:49,52`; `signInMessages.ts:85,86`; `storekeeperGrantMessages.ts:33,41`; `notificationTemplatesMessages.ts:52`; `taskMessages.ts:172`; `coreHelpMessages.ts:126`; `loginMessages.ts:61,63` | «компания» | рядом «организация» (40 вхождений против 19); в `taskMessages.ts:172` оба слова в одной фразе | «организация» везде; «Организация не найдена» |
| `navMessages.ts:105` против `auditMessages.ts:9` | «Аудит» / «Журнал аудита» | меню и заголовок экрана называют одно по-разному | «Журнал аудита» в меню |
| `navMessages.ts:104` против `tokensMessages.ts:91` | «Токены» / «API-токены» | то же | «API-токены» в меню |
| `navMessages.ts:115` против `importMessages.ts:9` | «Импорт данных» / «Импорт справочных данных» | то же | одно название в обоих местах |
| `auditMessages.ts:49` против `taskMessages.ts:151`, `:141` | «Документ выпущен» / «Оформлен», «Оформил» | одно состояние документа названо двумя словами | «оформлен» везде |
| `taskMessages.ts:173`, `feedbackMessages.ts:62` / `feedbackMessages.ts:51` / `app_ru.arb:37` / `app_ru.arb:22` | «нет прав на это действие» / «нет доступа к этому разделу» / «нет разрешения на выполнение этой задачи» / «нет доступа к этому разделу» | три формулировки запрета | действия — «нет прав»; разделы — «нет доступа»; мобильное: «У вас нет прав на выполнение этой задачи.» |
| `usersMessages.ts:91,92` против `groupsMessages.ts:62`, `tokensMessages.ts:120` | «АКТИВЕН», «НЕАКТИВЕН» / «неактивен», «Владелец неактивен» | разный регистр одного статуса | в тексте — строчными; прописными только в столбце статуса |
| `usersMessages.ts:86` против `loginMessages.ts:43` | «Эл. почта» / «Адрес электронной почты» | сокращение в столбце, полное написание на экране входа | «Электронная почта» в столбце, «почта» в тексте |
| `dashboardMessages.ts:25,28` против `navMessages.ts:97` | «Последние определения», «Определений пока нет.» / «Бизнес-процессы» | «определение» — калька с definition | «Бизнес-процессы» |
| `mySettingsMessages.ts:47,48,55,56`; `docLayouts.ts:26,37` | «Расположение документа», «Расположение форм документов»; варианты «В ряд», «Вкладки» | «расположение» — калька с layout; «В ряд» — про людей | «Вид формы документа»: «В строку» / «Во вкладках» |
| `officialFormsMessages.ts:125-133` против `notificationTemplatesMessages.ts:59` | «Заполнитель» / «Поля подстановки» | два слова для placeholder | одно слово на оба экрана |
| `navMessages.ts:95`, `dashboardMessages.ts:26`, `taskMessages.ts:177-179` | «Экземпляры», «Активные экземпляры», «экземпляр» | калька с instance, звучит машинно | «Запуски процессов» — решение владельца, термин общий для всего продукта |

## D. Машинный или слишком технический текст

| Место | Сейчас | Проблема | Предложение |
|---|---|---|---|
| `auditMessages.ts:15` | «Id объекта» | латинское `Id` | «Идентификатор объекта» |
| `auditMessages.ts:16,17` | «С (ISO8601)», «По (ISO8601)» | формат без пояснения | «С (формат ISO 8601)», «По (формат ISO 8601)» |
| `AuditLogPage.tsx:126,265`; `auditMessages.ts:46-56` | код действия сервера (`document.posted`, `deactivate_user`…) | подпись есть только у 11 действий, у остальных показывается код; код показывается и под подписью. Без подписи, например: `user.create` (`identity.ex:290`), `user.password_reset_requested` (`identity.ex:583`), `deactivate_user` (`identity.ex:594`), `user.sign_in_created` (`sign_in.ex:123`), `group.create` (`identity.ex:862`), `tenant_settings.updated` (`tenant_settings.ex:154`), `tenant.role_grants_changed` (`tenant_grants.ex:115`), `approval_rule.changed` (`approval_rules.ex:223`), `ledger_setting.changed` (`ledger_settings.ex:161`), `currencies.switched` (`currencies.ex:206`), `tenant_logo.upload` и `tenant_logo.delete` (`tenant_logo.ex:120,160`), `labels.override_set` и `labels.override_delete` (`labels.ex:174,258`), `module.upgrade` и `module.rollback` (`apply.ex:524`, `rollback.ex:461`) | русская подпись для каждого действия; код убрать с экрана администратора |
| `importMessages.ts:90,147` | «Внешний id» | латинское `id` | «Внешний код» |
| `importMessages.ts:97` | «Строка отклонена ({type}).» | в скобках — код типа из ответа сервера | текст для каждого кода; без кода |
| `importMessages.ts:138-141`; `usersImportMessages.ts:35,39` | «Было бы создано», «Было бы обновлено» | сослагательное наклонение в итогах проверки | «Будет создано», «Будет обновлено» |
| `importMessages.ts:96,106,145,146`; `usersImportMessages.ts:42,84,85`; `coreHelpMessages.ts:111` | «Колонка» | калька; UNVERIFIED | «Столбец» |
| `importMessages.ts:103`; `usersImportMessages.ts:112` | «Файл не является читаемым xlsx.» | машинная формулировка | «Не удалось прочитать файл. Сохраните его как .xlsx и повторите.» |
| `usersImportMessages.ts:165` | «Не заполнено обязательное значение. Заполните его.» | повтор одного слова | «Не заполнено обязательное поле.» |
| `usersImportMessages.ts:178` | «Внутренняя ошибка. Загрузите файл снова позже.» | «внутренняя ошибка» — термин разработчика | «Не удалось обработать файл. Повторите попытку позже.» |
| `officialFormsMessages.ts:156,157` | «Просмотр ru», «Просмотр kk» | коды языков латиницей | «Просмотр (рус.)», «Просмотр (каз.)» |
| `officialFormsMessages.ts:67` | «Скачать заготовку» | «заготовка» — калька со starter | «Скачать пример шаблона» |
| `officialFormsMessages.ts:104` | «Шаблон отклонён по правилу, для которого на этом экране нет текста.» | говорит о себе как о системе | «Шаблон отклонён проверкой. Правило, по которому он отклонён, не описано; сообщите об этом оператору платформы.» |
| `currenciesMessages.ts:16` | «Дробные единицы» | калька с minor units; UNVERIFIED | «Десятичных знаков» |
| `numberSequencesMessages.ts` (`col.key`, `field.key`) | «Ключ» | техническое слово для поля, которое вводит администратор; UNVERIFIED | «Код нумерации» |
| `ledgerSettingsMessages.ts` (`list.label`, `col.registration`) | «Учёты», «Учёт» | множественное число от «учёт» в значении «регистр» звучит канцелярски; UNVERIFIED | «Виды учёта», «Учёт» |
| `tokensMessages.ts:127` | «Отзыв этого API-токена сразу лишает доступа связанного пользователя и его роли.» | «лишает доступа … его роли» неясно; точный эффект отзыва здесь не проверен | «После отзыва токена вход по нему сразу прекращается. Восстановить токен нельзя.» |
| `ModuleUninstallPage.tsx:63` | статус модуля из ответа сервера без перевода | машинное значение в сообщении об успехе | перевести статус |

## E. Мобильное приложение (`apps/mobile/lib/i18n/l10n/app_ru.arb`)

| Место | Сейчас | Проблема | Предложение |
|---|---|---|---|
| `app_ru.arb:3` | «Код компании» | веб называет то же «Код организации» (`loginMessages.ts:58`) | «Код организации» |
| `app_ru.arb:5` | «Этот код вы получаете у администратора компании» | «компания»; порядок слов | «Получите этот код у администратора организации.» |
| `app_ru.arb:11`; `loginMessages.ts:63` | «Не удалось найти компанию по этому коду…» | то же слово; тексты совпадают между приложениями — менять оба | «Не удалось найти организацию по этому коду. Проверьте код и повторите попытку.» |
| `app_ru.arb:36` | «Эта задача больше не доступна.» | «недоступна» пишется слитно | «Эта задача больше недоступна.» |
| `app_ru.arb:37` | «У вас нет разрешения на выполнение этой задачи.» | «разрешение» против «прав» в веб-приложении | «У вас нет прав на выполнение этой задачи.» |
| `app_ru.arb:4` | `"bootstrap.slugEntry.hint": "acme"` | пример кода, одинаковый во всех трёх языках (проверено: 16 ключей совпадают в `en` и `ru`, среди них этот) | оставить; при смене примера менять во всех трёх файлах |

Пропущенных ключей в мобильных каталогах нет: в `app_en.arb`, `app_ru.arb` и `app_kk.arb` по 417 ключей, наборы совпадают.

## F. Сообщения сервера, которые видит пользователь

| Место | Сейчас | Проблема | Предложение |
|---|---|---|---|
| `identity/tenant.ex:686-689` (показывается в `AppearanceSettingsPage.tsx:96`) | `brand_colors.primary (#xxxxxx) does not meet the WCAG AA contrast minimum (4.5:1) against the page/card background; computed contrast ratio is …` | английское техническое сообщение на экране русского администратора: имя ключа, hex, оба коэффициента. Комментарий сервера (`:677-680`) прямо говорит, что текст предназначен для показа «дословно» | «Цвет {ключ} ({значение}) слишком светлый: контраст с фоном страницы {page}:1 и с фоном карточки {card}:1, а нужно не меньше {min}:1 (WCAG AA).» |
| `MySettingsPage.tsx:23-26` (и `TenantLayoutDefault.tsx:41`) | `details.detail` из ответа `PATCH /me/preferences` и `PATCH /tenant/settings` показывается как есть | тот же класс: английский текст сервера на экране | текст на языке интерфейса; коды и `detail` не показывать |
| `moduleLifecycleErrors.ts:48` | `details.detail` из ответа 422 показывается как есть | то же | то же |
| `identity.ex:800` | `group is bound to a role` (409) | единственная точная причина отказа на сервере; до экрана не доходит (`saveError.ts:2-3` намеренно скрывает текст сервера), и администратор получает неверный общий текст (см. B) | использовать эту причину для текста B |

## Что не проверено

- Обещание «при первом входе он должен его сменить» (`signInMessages.ts:76`): поведение службы входа в этом репозитории не видно.
- Точный эффект отзыва API-токена (`tokensMessages.ts:127`).
- Стандартные русские термины, помеченные UNVERIFIED: «Столбец», «Десятичных знаков», «Код нумерации», «Виды учёта».
- Экраны `admin/module-rollouts`, `admin/problem-reports` (группа меню `platform`) и `solution-packs` в этот обзор не входят.

## Сравнение с `tenant-admin.ru-review.md` (прочитана после написания этой страницы)

Ранняя страница (ревизия 3 дек 2026, 44 замечания) — подробный разбор семи каталогов
(`usersMessages`, `groupsMessages`, `tokensMessages`, `passwordResetMessages`, `companySettingsMessages`,
`storekeeperGrantMessages`, `signInMessages`) и входа по коду компании в мобильном приложении. Эта страница —
шире по охвату и грубее по строкам: 25 каталогов, страницы с зашитым текстом, сообщения сервера.

### Есть в ранней странице, нет у меня

- Строковые замечания, которые я не выписывал: №4 (`usersMessages.ts:79`, знак «+» и два названия одного
  действия), №8 (`:75` «Создайте первого кнопкой…»), №9 (`:76` против `groupsMessages.ts:63` — два текста
  пустого поиска), №10 (`:97`), №11 (`:99` «Членство в группах»), №12 (`groupsMessages.ts:56`, «—» вместо
  «Ролей нет»), №13 (`:57` «Даёт роль: {roles}»), №14 (`:60` «Выбрать всех показанных»), №16 (`:66`),
  №17 (`:67` «Они остаются выбранными»), №18 (`:69-70` «система может отказать»), №19 (`:71` «Всё равно
  удалить» — удалить или убрать из группы), №20 (`:73` «Система отказала»), №22 (`tokensMessages.ts:91-92,128` —
  три формы «выпустить»), №23 (`:95`), №24 (`:104`), №25 (`:101-102` «Набор ролей»), №26 (`:103,111` «Срок
  действия» против «Истекает»), №27 (`:113` «Кем выпущен»), №30 (`:99,107` — ошибка и пустой пункт одним
  текстом), №31 (`passwordResetMessages.ts:41-42`), №32 (`:43` — совпадение с подписью «Забыли пароль» на
  странице входа), №33 (`:47` «запрошена»), №34 (`:49,52` «сбрасывать здесь нечего»), №38
  (`storekeeperGrantMessages.ts:32-35` «активы»), №39 (`:33` «сверка»), №42 (`signInMessages.ts:71,86` — три
  точки вместо «…»).
- №6 (`groupsMessages.ts:58` «по имени, логину или e-mail»): смешение «логин»/«e-mail» с «имя пользователя»/
  «эл. почта» — я эту строку читал, но не выписал.
- №1-3, 15, 28: ранняя страница предлагает заменить «деактивировать» на «отключить». Я этот выбор не делал:
  отметил только разный регистр статуса (C). Слово — за владельцем.
- №44: ранняя страница не нашла словаря отказов. Механизм найден здесь: `saveError.ts:7-21` скрывает текст
  сервера и выбирает текст по классу статуса из `feedbackMessages.ts:61-67` (см. B и F).

### Есть у меня, нет в ранней странице

- Экраны и разделы без русского текста: `ModuleUninstallPage.tsx` (около 20 строк), `moduleLifecycleErrors.ts` (4),
  `GroupsPage.tsx` (около 25 зашитых строк, включая подписи столбцов и `aria-label`), `AppearanceSettingsPage.tsx` (6).
- Сообщения сервера, показываемые как есть: `AppearanceSettingsPage.tsx:96` вместе с текстом контраста
  `identity/tenant.ex:686-689`; `MySettingsPage.tsx:23-26`; `moduleLifecycleErrors.ts:48`.
- Удаление группы (B): текст `groupsMessages.ts:74` недостижим, а общие тексты `feedbackMessages.ts:63,64`
  говорят неправду о причине отказа.
- `taskMessages.ts:172`: указание на пункт меню «Модули», которого нет.
- `coreHelpMessages.ts:104` (перевёрнутый смысл), `:111` (орфография); `notificationTemplatesMessages.ts:52`
  (фигурные скобки); `companyConfigMessages.ts:86` («установка»).
- Журнал аудита: коды действий на экране и список действий сервера без подписи (`AuditLogPage.tsx:126,265`).
- Каталоги, которые ранняя страница не читала: `importMessages`, `usersImportMessages`,
  `officialFormsMessages`, `currenciesMessages`, `numberSequencesMessages`, `ledgerSettingsMessages`,
  `approvalRulesMessages` (замечаний нет), `printTemplatesMessages` (замечаний нет), `mySettingsMessages`,
  `docLayouts`, `dashboardMessages`, `taskMessages`, `feedbackMessages`, `navMessages`.
- Меню против заголовка экрана: «Аудит»/«Журнал аудита», «Токены»/«API-токены», «Импорт данных»/
  «Импорт справочных данных», «Определения»/«Бизнес-процессы».
- Мобильное приложение: полнота наборов ключей (417 в каждом языке), «не доступна», «разрешения».

### Расхождение по термину «компания» / «организация»

Ранняя страница выбирает «компания» (её глоссарий и №35, 37, 43). Я предлагаю «организация»: в коде области
слово «организация» встречается 40 раз против 19, меню называет арендаторов «Организации»
(`navMessages.ts:119-120`), а в `taskMessages.ts:172` оба слова стоят в одной фразе. Решение — за владельцем;
до него строки не меняются.
