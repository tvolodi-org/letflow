# Русский текст экранов области tenant-admin — обзор M4

Слепой обзор (canary) русских строк экранов области `tenant-admin`: веб-приложение (`web/src`), мобильное
приложение (`apps/mobile`, файлы `.arb`) и сообщения сервера, которые видит пользователь. Документ только
читает код: строки не изменялись. Обзор сделан до чтения более ранней страницы
`docs/bp/tenant-admin.ru-review.md`; сравнение с ней — в последнем разделе.

- Прочитана ревизия: `origin/main` = `d9a3ff8bc` (product repo; ствол прочитан в рабочем дереве этой ветки
  после слияния с `origin/main`, его дерево равно `d9a3ff8bc`).
  Первое чтение было на `893cfaba0`; между ними ствол сдвинулся на 129 коммитов, поэтому каждая ссылка
  открыта и перечитана на новой ревизии, а сдвинувшиеся номера строк исправлены (раздел «Что изменилось на стволе»).
- Состав области взят из `docs/bp/tenant-admin.json`: 48 записей, 22 экранные формы, 91 маршрут.
- Прочитаны каталоги (русские части), 28 штук: `usersMessages.ts`, `passwordResetMessages.ts`, `signInMessages.ts`,
  `groupsMessages.ts`, `tokensMessages.ts`, `storekeeperGrantMessages.ts`, `companySettingsMessages.ts`,
  `companyConfigMessages.ts`, `notificationTemplatesMessages.ts`, `printTemplatesMessages.ts`,
  `usersImportMessages.ts`, `approvalRulesMessages.ts`, `ledgerSettingsMessages.ts`, `numberSequencesMessages.ts`,
  `currenciesMessages.ts`, `officialFormsMessages.ts`, `auditMessages.ts`, `importMessages.ts`,
  `coreHelpMessages.ts`, `loginMessages.ts`, `dashboardMessages.ts`, `mySettingsMessages.ts`,
  `myProblemReportsMessages.ts`, `taskMessages.ts`, `feedbackMessages.ts`, `navMessages.ts`, `docLayouts.ts`,
  `moduleLifecycleErrors.ts`; страницы `UsersPage`, `UserDetailPage`, `GroupsPage`, `TokensPage`,
  `AppearanceSettingsPage`, `AuditLogPage`, `ModuleUninstallPage`, `TenantLayoutDefault`, `MySettingsPage`,
  `TaskInboxPage`, `TaskDetail`, `TaskList`, `OfficialFormTemplatesPage` (вместе с новыми
  `FieldPicker.tsx` и `CopyDefaultDialog.tsx`); `apps/mobile/lib/i18n/l10n/app_{en,ru,kk}.arb`;
  сервер: `routers/identity.ex`, `routers/tenant_settings.ex`, `routers/tenant_config.ex`, `identity/tenant.ex`,
  `identity/sign_in.ex`, `identity/tenant_logo.ex`, `identity.ex`, `labels.ex`, `approval_rules.ex`,
  `ledger_settings.ex`, `currencies.ex`, `api/tenant_grants.ex`, `module_upgrade/{apply,rollback}.ex`.
- Не прочитаны (вне области или не успел): `moduleRolloutsMessages.ts` и `problemReportsMessages.ts`
  (экранные формы платформы, группа меню `platform`), `solutionOverridesMessages.ts` (кроме одной строки),
  `instanceDetailMessages.ts`, серверные сообщения остальных маршрутов области.
  На стволе добавились два экрана вне этой области — `admin/process-metrics` (`ProcessMetricsPage.tsx`) и
  `admin/approval-routes` (`approval-routes/*`): карта processes относит их к `docs/bp/platform.json`
  (`BP-PLATFORM-31`, `BP-PLATFORM-39`), поэтому в этот обзор они не входят. Новые маршруты прав
  (`routers/tenant_role_grants.ex`, `routers/tenant_role_scope_grants.ex`) — API без текста экрана.
- Счёт «компания» против «организация»: по русским частям тех же 28 каталогов — 24 вхождения «компани»
  и 37 вхождений «организац».

## Словарь (источник каждого термина)

| Термин | Значение | Источник |
|---|---|---|
| организация | компания-арендатор (tenant) | собственные русские строки продукта: `web/src/pages/admin/companySettingsMessages.ts`, `web/src/components/layout/navMessages.ts`, `web/src/pages/admin/official-forms/officialFormsMessages.ts`; выбор слова — на усмотрение владельца |
| администратор организации | роль TENANT_ADMIN | `web/src/pages/tasks/taskMessages.ts`, `web/src/pages/tasks/taskMessages.ts`, `web/src/components/ui/feedbackMessages.ts` |
| API-токен, выпустить, отозвать | токен доступа | `web/src/pages/admin/tokensMessages.ts` |
| оформить документ, провести, сторнировать | состояния и действия документа | `web/src/pages/tasks/taskMessages.ts`, `web/src/pages/tasks/taskMessages.ts`, `web/src/pages/tasks/taskMessages.ts`; «сторно» — бухгалтерский термин |
| номенклатура, партия, место хранения, материально ответственный | складские термины | `web/src/pages/tasks/taskMessages.ts`, `web/src/pages/tasks/taskMessages.ts` |
| отрицательный остаток | настройка учёта | `web/src/components/layout/navMessages.ts` (меню), `ledgerSettingsMessages.ts` (заголовок) |
| поле подстановки / заполнитель | placeholder в шаблоне | два разных слова в продукте: `web/src/pages/admin/notificationTemplatesMessages.ts` и `web/src/pages/admin/official-forms/officialFormsMessages.ts` |
| столбец (вместо «колонка») | столбец таблицы Excel | UNVERIFIED: в русском интерфейсе Excel используется «Столбец»; проверить |
| десятичных знаков (вместо «дробные единицы») | minor unit валюты | UNVERIFIED: стандартный русский термин не проверен |
| WCAG AA | стандарт контраста | имя стандарта, оставить |

## A. Нет русского текста (экран или его часть на английском)

| Место | Сейчас | Проблема | Предложение |
|---|---|---|---|
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | `Module lifecycle` | нет перевода; в меню уже «Жизненный цикл модулей» (`web/src/components/layout/navMessages.ts`) | «Жизненный цикл модулей» |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | `Installed modules` | нет перевода | «Установленные модули» |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | `Rationale (required)` | нет перевода; на других экранах «Причина» (`ledgerSettingsMessages.ts`, `approvalRulesMessages.ts`) | «Причина (обязательно)» |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | `Loading installed modules…` | нет перевода | «Загрузка установленных модулей…» |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | `No installed modules.` | нет перевода | «Установленных модулей нет.» |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | `['Module', 'Version', '']` | нет перевода | «Модуль», «Версия» |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | `Uninstall` | нет перевода | «Удалить модуль» |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | `Reactivate` | нет перевода | «Реактивировать» (как «Деактивировать» в `web/src/pages/admin/usersMessages.ts`) |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | `Uninstalled modules are not listed. Type the module id to reactivate it.` | нет перевода | «Удалённые модули не показаны. Введите идентификатор модуля, чтобы реактивировать его.» |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | `Module id` | нет перевода | «Идентификатор модуля» |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | `Uninstall ${pending}?` | нет перевода | «Удалить модуль {id}?» |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | `Running work blocks the uninstall. Data is kept, and you can reactivate the module later.` | нет перевода | «Незавершённая работа мешает удалению. Данные сохраняются; модуль можно реактивировать позже.» |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | `This module still has running work…`, `Open instances`, `Open tasks`, `Finish or cancel the work and try again.` | нет перевода | «В этом модуле ещё есть незавершённая работа, поэтому его нельзя удалить.», «Открытых экземпляров: {n}», «Открытых задач: {n}», «Завершите или отмените работу и повторите попытку.» |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | `Other installed modules depend on this one:` | нет перевода | «От этого модуля зависят другие установленные модули:» |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | `Module ${id} is now ${status}.` | нет перевода; статус подставлен из ответа сервера как есть | «Модуль {id}: статус «{статус}».» (статус перевести, см. D) |
| `web/src/pages/admin/moduleLifecycle/moduleLifecycleErrors.ts` | `Module not found, or this action is not available` | нет перевода | «Модуль не найден, либо это действие недоступно.» |
| `web/src/pages/admin/moduleLifecycle/moduleLifecycleErrors.ts` | `You do not have access to this area. Contact your tenant administrator.` | нет перевода; тот же смысл уже по-русски в `web/src/components/ui/feedbackMessages.ts` | «У вас нет доступа к этому разделу. Обратитесь к администратору организации.» |
| `web/src/pages/admin/moduleLifecycle/moduleLifecycleErrors.ts` | `This module needs an upgrade before this action can be done.` | нет перевода | «Этот модуль нужно обновить, прежде чем это действие станет доступно.» |
| `web/src/pages/admin/moduleLifecycle/moduleLifecycleErrors.ts` | `Something went wrong. Try again.` | нет перевода; тот же текст по-русски в `web/src/i18n/solutionOverridesMessages.ts` | «Что-то пошло не так. Повторите попытку.» |
| `web/src/pages/admin/GroupsPage.tsx` | `Groups` | нет перевода; в меню «Группы» (`web/src/components/layout/navMessages.ts`) | «Группы» |
| `web/src/pages/admin/GroupsPage.tsx` | `+ New Group` | нет перевода | «+ Новая группа» |
| `web/src/pages/admin/GroupsPage.tsx` | `Name`, `Display name`, `Description`, `Actions` | нет перевода, хотя заголовок `Roles` в той же таблице переведён (`web/src/pages/admin/groupsMessages.ts`) | «Название», «Отображаемое имя», «Описание», «Действия» |
| `web/src/pages/admin/GroupsPage.tsx` | `Manage members` | нет перевода | «Состав группы» |
| `web/src/pages/admin/GroupsPage.tsx` | `Delete` | нет перевода | «Удалить» |
| `web/src/pages/admin/GroupsPage.tsx` | `Create group` | нет перевода | «Создать группу» |
| `web/src/pages/admin/GroupsPage.tsx` | подпись из имени поля: `name`, `display name`, `description` | машинный вывод имени поля | «Название», «Отображаемое имя», «Описание» |
| `web/src/pages/admin/GroupsPage.tsx` | `Save`, `Cancel`, `Close`, `Cancel` | нет перевода | «Сохранить», «Отмена», «Закрыть», «Отмена» |
| `web/src/pages/admin/GroupsPage.tsx` | `Current members` | нет перевода | «Текущий состав» |
| `web/src/pages/admin/GroupsPage.tsx` | `This group has more than 50 members. The list below shows only the first 50 — some members may not appear.` | нет перевода | «В этой группе больше 50 участников. Показаны только первые 50 — некоторые участники могут не отображаться.» |
| `web/src/pages/admin/GroupsPage.tsx` | `No members in this group.` | нет перевода | «В этой группе нет участников.» |
| `web/src/pages/admin/GroupsPage.tsx` | `Remove` | нет перевода | «Исключить» |
| `web/src/pages/admin/GroupsPage.tsx` | `Unnamed group` | нет перевода | «Группа без названия» |
| `web/src/pages/admin/GroupsPage.tsx` | `aria-label="Manage group members"`, `aria-label="Delete group"` | нет перевода (читает диктор) | «Управление составом группы», «Удаление группы» |
| `web/src/pages/admin/GroupsPage.tsx` | `Delete group?` | нет перевода | «Удалить группу?» |
| `web/src/pages/admin/AppearanceSettingsPage.tsx` | `Appearance` | нет перевода; ниже на той же странице русские разделы (`companySettingsMessages.ts`, `companyConfigMessages.ts`) | «Оформление» |
| `web/src/pages/admin/AppearanceSettingsPage.tsx` | `Primary brand colour` | нет перевода | «Основной фирменный цвет» |
| `web/src/pages/admin/AppearanceSettingsPage.tsx` | `title="Currently applied colour"` | нет перевода | «Применённый цвет» |
| `web/src/pages/admin/AppearanceSettingsPage.tsx` | `Saving…` / `Save` | нет перевода | «Сохранение…» / «Сохранить» |
| `web/src/pages/admin/AppearanceSettingsPage.tsx` | `Appearance settings saved.`, `Appearance settings saved. The new colour is applied on this screen.` | нет перевода | «Настройки оформления сохранены.», «Настройки оформления сохранены. Новый цвет применён на этом экране.» |

## B. Текст противоречит правилу системы или логике

| Место | Сейчас | Проблема | Предложение |
|---|---|---|---|
| `web/src/pages/admin/GroupsPage.tsx` | `Delete {group} only if it is empty. This action cannot be undone.` | названо одно условие; сервер отказывает и за участников (`lib/letflow/routers/identity.ex::GET /api/v1/identity/pending-admin-grants`), и за привязку к роли (`lib/letflow/routers/identity.ex::GET /api/v1/identity/pending-admin-grants`) | «Удалить можно только пустую группу, не привязанную к роли. Отменить это действие нельзя.» |
| `web/src/pages/admin/groupsMessages.ts` | «Система отказалась удалить группу: она связана с ролью или содержит последнего администратора.» | текст нельзя увидеть: `web/src/pages/admin/GroupsPage.tsx` показывает его только для кодов `last_tenant_wide_admin` / `last_interactive_tenant_wide_admin` (`web/src/pages/admin/GroupsPage.tsx`), а удаление группы таких кодов не возвращает (`lib/letflow/routers/identity.ex::GET /api/v1/identity/pending-admin-grants`). Вместо него администратор видит «Этой записи больше нет. Обновите страницу.» (`web/src/components/ui/feedbackMessages.ts`) для группы с участниками и «Запись тем временем изменили. Обновите страницу и повторите.» (`web/src/components/ui/feedbackMessages.ts`) для группы, привязанной к роли | два текста: «Группу нельзя удалить: в ней есть участники. Сначала исключите их.» и «Группу нельзя удалить: она привязана к роли.» |
| `web/src/pages/tasks/taskMessages.ts` | «Этой компании нужно обновить модуль, прежде чем это действие заработает. Администратор организации должен запустить обновление модуля (Администрирование > Модули) или обратиться к оператору платформы. Повтор не поможет.» | первая половина фразы неверна: пункта меню «Модули» нет (список меню `web/src/components/layout/AppShell.tsx`, единственный близкий пункт — «Жизненный цикл модулей» `web/src/components/layout/AppShell.tsx`, `web/src/components/layout/navMessages.ts`), и на этом экране только удаление и реактивация (`web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx`); обновление модуля администратору организации недоступно. Вторая половина фразы (обратиться к оператору платформы) верна | «Этой организации нужно обновить модуль, прежде чем это действие заработает. Обратитесь к оператору платформы. Повтор не поможет.» |
| `web/src/pages/help/coreHelpMessages.ts` | «…ничего не записывается, пока все строки не верны.» | смысл перевёрнут: запись ждёт, пока строки не станут верны | «…ничего не записывается, пока в файле остаются отклонённые строки.» |
| `web/src/pages/help/coreHelpMessages.ts` | «Это не читаемый файл .xlsx…» | орфография | «Это нечитаемый файл .xlsx…» |
| `web/src/pages/admin/notificationTemplatesMessages.ts` | «Используйте только {поля}, перечисленные для каждого шаблона.» | фигурные скобки читаются как незаполненная подстановка; экран называет их «Поля подстановки» () | «Используйте только поля подстановки, перечисленные для каждого шаблона.» |
| `web/src/pages/admin/companyConfigMessages.ts` | «Логотипа организации нет, либо логотип не включён в этой установке.» | «установка» — калька; правило — флаг платформы `:tenant_logo_upload_enabled` (`lib/letflow/routers/tenant_config.ex`) | «Логотипа организации нет, либо загрузка логотипов отключена на этой платформе.» |
| `web/src/pages/admin/signInMessages.ts` | «Пароль показан только один раз. Передайте его человеку; при первом входе он должен его сменить.» | «Передайте его человеку» звучит машинно; обещание «должен сменить» UNVERIFIED: в репозитории видно только, что служба входа возвращает временный пароль (`lib/letflow/identity/sign_in.ex`) | «Пароль показан только один раз. Передайте его сотруднику лично.»; обещание смены пароля подтвердить у владельца |

## C. Один и тот же смысл назван разными словами

| Место | Сейчас | Проблема | Предложение |
|---|---|---|---|
| `web/src/pages/admin/groupsMessages.ts`; `web/src/pages/admin/passwordResetMessages.ts`; `web/src/pages/admin/signInMessages.ts`; `storekeeperGrantMessages.ts`; `web/src/pages/admin/notificationTemplatesMessages.ts`; `web/src/pages/tasks/taskMessages.ts`; `web/src/pages/help/coreHelpMessages.ts`; `web/src/i18n/loginMessages.ts` | «компания» | рядом «организация» (37 вхождений против 24); в `web/src/pages/tasks/taskMessages.ts` оба слова в одной фразе | «организация» везде; «Организация не найдена» |
| `web/src/pages/tasks/taskMessages.ts` (новые подсказки формы регистрации организации) | «компания» 11 раз в каталоге:  и строки  | самый новый код области говорит «компания», а меню — «Организации» (`web/src/components/layout/navMessages.ts`); экран этой формы относится к области platform, поэтому слово решается владельцем для всего продукта | «организация» и здесь |
| `web/src/components/layout/navMessages.ts` против `web/src/i18n/auditMessages.ts` | «Аудит» / «Журнал аудита» | меню и заголовок экрана называют одно по-разному | «Журнал аудита» в меню |
| `web/src/components/layout/navMessages.ts` против `web/src/pages/admin/tokensMessages.ts` | «Токены» / «API-токены» | то же | «API-токены» в меню |
| `web/src/components/layout/navMessages.ts` против `web/src/i18n/importMessages.ts` | «Импорт данных» / «Импорт справочных данных» | то же | одно название в обоих местах |
| `web/src/i18n/auditMessages.ts` против `web/src/pages/tasks/taskMessages.ts` | «Документ выпущен» / «Оформлен», «Оформил» | одно состояние документа названо двумя словами | «оформлен» везде |
| `web/src/pages/tasks/taskMessages.ts`, `web/src/components/ui/feedbackMessages.ts` / `web/src/components/ui/feedbackMessages.ts` / `apps/mobile/lib/i18n/l10n/app_ru.arb` / `apps/mobile/lib/i18n/l10n/app_ru.arb` | «нет прав на это действие» / «нет доступа к этому разделу» / «нет разрешения на выполнение этой задачи» / «нет доступа к этому разделу» | три формулировки запрета | действия — «нет прав»; разделы — «нет доступа»; мобильное: «У вас нет прав на выполнение этой задачи.» |
| `web/src/pages/admin/usersMessages.ts` против `web/src/pages/admin/groupsMessages.ts`, `web/src/pages/admin/tokensMessages.ts` | «АКТИВЕН», «НЕАКТИВЕН» / «неактивен», «Владелец неактивен» | разный регистр одного статуса | в тексте — строчными; прописными только в столбце статуса |
| `web/src/pages/admin/usersMessages.ts` против `web/src/i18n/loginMessages.ts` | «Эл. почта» / «Адрес электронной почты» | сокращение в столбце, полное написание на экране входа | «Электронная почта» в столбце, «почта» в тексте |
| `web/src/pages/dashboard/dashboardMessages.ts` против `web/src/components/layout/navMessages.ts` | «Последние определения», «Определений пока нет.» / «Бизнес-процессы» | «определение» — калька с definition | «Бизнес-процессы» |
| `web/src/pages/me/mySettingsMessages.ts`; `web/src/components/ui/doc/docLayouts.ts` | «Расположение документа», «Расположение форм документов»; варианты «В ряд», «Вкладки» | «расположение» — калька с layout; «В ряд» — про людей | «Вид формы документа»: «В строку» / «Во вкладках» |
| `web/src/pages/admin/official-forms/officialFormsMessages.ts` против `web/src/pages/admin/notificationTemplatesMessages.ts` | «Заполнитель» / «Поля подстановки» | два слова для placeholder | одно слово на оба экрана |
| `web/src/components/layout/navMessages.ts`, `web/src/pages/dashboard/dashboardMessages.ts`, `web/src/pages/tasks/taskMessages.ts` | «Экземпляры», «Активные экземпляры», «экземпляр» | калька с instance, звучит машинно | «Запуски процессов» — решение владельца, термин общий для всего продукта |

## D. Машинный или слишком технический текст

| Место | Сейчас | Проблема | Предложение |
|---|---|---|---|
| `web/src/i18n/auditMessages.ts` | «Id объекта» | латинское `Id` | «Идентификатор объекта» |
| `web/src/i18n/auditMessages.ts` | «С (ISO8601)», «По (ISO8601)» | формат без пояснения | «С (формат ISO 8601)», «По (формат ISO 8601)» |
| `web/src/pages/admin/AuditLogPage.tsx`; `web/src/i18n/auditMessages.ts` | код действия сервера (`document.posted`, `deactivate_user`…) | подпись есть только у 11 действий, у остальных показывается код; код показывается и под подписью. Без подписи, например: `user.create` (`lib/letflow/identity.ex`), `user.password_reset_requested` (`lib/letflow/routers/identity.ex::GET /api/v1/identity/pending-admin-grants`), `deactivate_user` (`lib/letflow/identity.ex`), `user.sign_in_created` (`lib/letflow/identity/sign_in.ex`), `group.create` (`lib/letflow/identity.ex`), `tenant_settings.updated` (`lib/letflow/routers/tenant_settings.ex::POST /api/v1/tenant/settings/country-pack/load`), `tenant.role_grants_changed` (`lib/letflow/api/tenant_grants.ex`), `approval_rule.changed` (`lib/letflow/approval_rules.ex::Letflow.ApprovalRules.put`), `ledger_setting.changed` (`lib/letflow/ledger_settings.ex`), `currencies.switched` (`lib/letflow/currencies.ex`), `tenant_logo.upload` и `tenant_logo.delete` (`lib/letflow/identity/tenant_logo.ex`), `labels.override_set` и `labels.override_delete` (`lib/letflow/labels.ex`), `module.upgrade` и `module.rollback` (`lib/letflow/module_upgrade/apply.ex`, `lib/letflow/module_upgrade/rollback.ex`) | русская подпись для каждого действия; код убрать с экрана администратора |
| `web/src/i18n/importMessages.ts` | «Внешний id» | латинское `id` | «Внешний код» |
| `web/src/i18n/importMessages.ts` | «Строка отклонена ({type}).» | в скобках — код типа из ответа сервера | текст для каждого кода; без кода |
| `web/src/i18n/importMessages.ts`; `web/src/pages/admin/usersImport/usersImportMessages.ts` | «Было бы создано», «Было бы обновлено» | сослагательное наклонение в итогах проверки | «Будет создано», «Будет обновлено» |
| `web/src/i18n/importMessages.ts`; `web/src/pages/admin/usersImport/usersImportMessages.ts`; `web/src/pages/help/coreHelpMessages.ts` | «Колонка» | калька; UNVERIFIED | «Столбец» |
| `web/src/i18n/importMessages.ts`; `web/src/pages/admin/usersImport/usersImportMessages.ts` | «Файл не является читаемым xlsx.» | машинная формулировка | «Не удалось прочитать файл. Сохраните его как .xlsx и повторите.» |
| `web/src/pages/admin/usersImport/usersImportMessages.ts` | «Не заполнено обязательное значение. Заполните его.» | повтор одного слова | «Не заполнено обязательное поле.» |
| `web/src/pages/admin/usersImport/usersImportMessages.ts` | «Внутренняя ошибка. Загрузите файл снова позже.» | «внутренняя ошибка» — термин разработчика | «Не удалось обработать файл. Повторите попытку позже.» |
| `web/src/pages/admin/official-forms/officialFormsMessages.ts` | «Просмотр ru», «Просмотр kk» | коды языков латиницей | «Просмотр (рус.)», «Просмотр (каз.)» |
| `web/src/pages/admin/official-forms/officialFormsMessages.ts` | «Скачать заготовку» | «заготовка» — калька со starter | «Скачать пример шаблона» |
| `web/src/pages/admin/official-forms/officialFormsMessages.ts` | «Шаблон отклонён по правилу, для которого на этом экране нет текста.» | говорит о себе как о системе | «Шаблон отклонён проверкой. Правило, по которому он отклонён, не описано; сообщите об этом оператору платформы.» |
| `web/src/i18n/currenciesMessages.ts` | «Дробные единицы» | калька с minor units; UNVERIFIED | «Десятичных знаков» |
| `numberSequencesMessages.ts` (`col.key`, `field.key`) | «Ключ» | техническое слово для поля, которое вводит администратор; UNVERIFIED | «Код нумерации» |
| `ledgerSettingsMessages.ts` (`list.label`, `col.registration`) | «Учёты», «Учёт» | множественное число от «учёт» в значении «регистр» звучит канцелярски; UNVERIFIED | «Виды учёта», «Учёт» |
| `web/src/pages/admin/tokensMessages.ts` | «Отзыв этого API-токена сразу лишает доступа связанного пользователя и его роли.» | «лишает доступа … его роли» неясно; точный эффект отзыва здесь не проверен | «После отзыва токена вход по нему сразу прекращается. Восстановить токен нельзя.» |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | статус модуля из ответа сервера без перевода | машинное значение в сообщении об успехе | перевести статус |
| `web/src/pages/tasks/taskMessages.ts` | «Если на этой установке нет разрешённых окончаний…» | «установка» — та же калька, что в `web/src/pages/admin/companyConfigMessages.ts`; экран формы регистрации относится к области platform | «Если на этой платформе нет разрешённых окончаний…» |
| `web/src/pages/tasks/taskMessages.ts` | «…указан e-mail администратора (процесс создаст realm…)» | латинские `e-mail` и `realm` внутри русского текста подсказки | «…указан адрес почты администратора (процесс создаст область входа…)» — термин `realm` согласовать с владельцем (он же в `docs/migration/decisions/0072`) |
| `web/src/pages/tasks/taskMessages.ts` | «Это должна быть одна метка перед разрешённым суффиксом…» | «метка» — технический термин DNS без пояснения | «Это должен быть один доменный уровень перед разрешённым окончанием…» (термин UNVERIFIED) |

## E. Мобильное приложение (`apps/mobile/lib/i18n/l10n/app_ru.arb`)

| Место | Сейчас | Проблема | Предложение |
|---|---|---|---|
| `apps/mobile/lib/i18n/l10n/app_ru.arb` | «Код компании» | веб называет то же «Код организации» (`web/src/i18n/loginMessages.ts`) | «Код организации» |
| `apps/mobile/lib/i18n/l10n/app_ru.arb` | «Этот код вы получаете у администратора компании» | «компания»; порядок слов | «Получите этот код у администратора организации.» |
| `apps/mobile/lib/i18n/l10n/app_ru.arb`; `web/src/i18n/loginMessages.ts` | «Не удалось найти компанию по этому коду…» | то же слово; тексты совпадают между приложениями — менять оба | «Не удалось найти организацию по этому коду. Проверьте код и повторите попытку.» |
| `apps/mobile/lib/i18n/l10n/app_ru.arb` | «Эта задача больше не доступна.» | «недоступна» пишется слитно | «Эта задача больше недоступна.» |
| `apps/mobile/lib/i18n/l10n/app_ru.arb` | «У вас нет разрешения на выполнение этой задачи.» | «разрешение» против «прав» в веб-приложении | «У вас нет прав на выполнение этой задачи.» |
| `apps/mobile/lib/i18n/l10n/app_ru.arb` | `"bootstrap.slugEntry.hint": "acme"` | пример кода, одинаковый во всех трёх языках (проверено: 16 ключей совпадают в `en` и `ru`, среди них этот) | оставить; при смене примера менять во всех трёх файлах |

Пропущенных ключей в мобильных каталогах нет: в `app_en.arb` и `app_ru.arb` по 434 ключа, наборы совпадают
полностью. В `app_kk.arb` 439 ключей — пять лишних (`@@x-voice-draft`, `@@x-voice-draft-choosePlace`,
`@@x-voice-draft-fieldvoice`, `@@x-voice-draft-newKind`, `@@x-voice-draft-post`); это служебные пометки
«машинный черновик», а не текст интерфейса, поэтому на экране они не показываются.

## F. Сообщения сервера, которые видит пользователь

| Место | Сейчас | Проблема | Предложение |
|---|---|---|---|
| `lib/letflow/identity/tenant.ex` (показывается в `web/src/pages/admin/AppearanceSettingsPage.tsx`) | `brand_colors.primary (#xxxxxx) does not meet the WCAG AA contrast minimum (4.5:1) against the page/card background; computed contrast ratio is …` | английское техническое сообщение на экране русского администратора: имя ключа, hex, оба коэффициента. Комментарий сервера () прямо говорит, что текст предназначен для показа «дословно» | «Цвет {ключ} ({значение}) слишком светлый: контраст с фоном страницы {page}:1 и с фоном карточки {card}:1, а нужно не меньше {min}:1 (WCAG AA).» |
| `web/src/pages/me/MySettingsPage.tsx` (и `web/src/pages/admin/TenantLayoutDefault.tsx`) | `details.detail` из ответа `PATCH /me/preferences` и `PATCH /tenant/settings` показывается как есть | тот же класс: английский текст сервера на экране | текст на языке интерфейса; коды и `detail` не показывать |
| `web/src/pages/admin/moduleLifecycle/moduleLifecycleErrors.ts` | `details.detail` из ответа 422 показывается как есть | то же | то же |
| `lib/letflow/routers/identity.ex::GET /api/v1/identity/pending-admin-grants` | `group is bound to a role` (409) | единственная точная причина отказа на сервере; до экрана не доходит (`web/src/utils/saveError.ts` намеренно скрывает текст сервера), и администратор получает неверный общий текст (см. B) | использовать эту причину для текста B |

## Что изменилось на стволе между двумя чтениями

Ствёл сдвинулся с `893cfaba0` на `d9a3ff8bc` (129 коммитов). Проверено построчно:

- Номера строк сдвинулись в четырёх файлах, все ссылки на них исправлены: `navMessages.ts` (95→100, 97→102,
  103→108, 104→109, 105→110, 115→122, 116→123, 119-120→127), `taskMessages.ts` (141→174, 144→177, 145→178,
  150→183, 151→184, 152→185, 172→205, 173→205 и 206, 177-179→210-212), `officialFormsMessages.ts`
  (104→166, 125-133→187-195, 156-157→218-219), `AppShell.tsx` (87→73-91, пункт модулей на :89).
  На сервере: `lib/letflow/api/tenant_grants.ex→117`, `lib/letflow/routers/tenant_settings.ex::POST /api/v1/tenant/settings/country-pack/load→213`,
  `lib/letflow/identity/tenant.ex→737-740` (комментарий :677-680→:728-731). Остальные ссылки
  (28 файлов, 160+ строк) открыты и сверены — текст совпадает.
- Ссылка на `identity.ex` была без пути, а такой файл есть и в `lib/letflow/`, и в `lib/letflow/routers/`:
  теперь путь указан явно в каждой строке.
- Счёт слов «компания»/«организация» изменился: 29/40 → 24/37 по 28 каталогам (метод и набор каталогов —
  в шапке); рост числа «компания» дали новые подсказки формы регистрации (`web/src/pages/tasks/taskMessages.ts`).
- Мобильные каталоги выросли с 417 до 434 ключей (en и ru); в kk на 5 ключей больше — служебные пометки.
- Два новых экрана (`admin/process-metrics`, `admin/approval-routes`) и новые компоненты экрана официальных
  форм (`FieldPicker.tsx`, `CopyDefaultDialog.tsx`): экраны относятся к области platform и в этот обзор
  не входят; новые компоненты проверены — все ключи, которые они используют, имеют русский текст
  (`web/src/pages/admin/official-forms/officialFormsMessages.ts`).
- На стволе появился текст «Организация» в самом новом месте (`web/src/pages/admin/official-forms/officialFormsMessages.ts`) — это в пользу
  варианта «организация» из раздела C.

## Что не проверено

- Обещание «при первом входе он должен его сменить» (`web/src/pages/admin/signInMessages.ts`): поведение службы входа в этом репозитории не видно.
- Точный эффект отзыва API-токена (`web/src/pages/admin/tokensMessages.ts`).
- Стандартные русские термины, помеченные UNVERIFIED: «Столбец», «Десятичных знаков», «Код нумерации», «Виды учёта», «доменный уровень».
- Экраны `admin/module-rollouts`, `admin/problem-reports` (группа меню `platform`), `admin/process-metrics`,
  `admin/approval-routes` и `solution-packs` в этот обзор не входят.

## Сравнение с `tenant-admin.ru-review.md` (прочитана после написания этой страницы)

Ранняя страница (ревизия 3 дек 2026, 44 замечания; на `origin/main` = `d9a3ff8bc` она не менялась) —
подробный разбор семи каталогов
(`usersMessages`, `groupsMessages`, `tokensMessages`, `passwordResetMessages`, `companySettingsMessages`,
`storekeeperGrantMessages`, `signInMessages`) и входа по коду компании в мобильном приложении. Эта страница —
шире по охвату и грубее по строкам: 28 каталогов, страницы с зашитым текстом, сообщения сервера.

### Есть в ранней странице, нет у меня

- Строковые замечания, которые я не выписывал: №4 (`web/src/pages/admin/usersMessages.ts`, знак «+» и два названия одного
  действия), №8 ( «Создайте первого кнопкой…»), №9 ( против `web/src/pages/admin/groupsMessages.ts` — два текста
  пустого поиска), №10 (), №11 ( «Членство в группах»), №12 (`web/src/pages/admin/groupsMessages.ts`, «—» вместо
  «Ролей нет»), №13 ( «Даёт роль: {roles}»), №14 ( «Выбрать всех показанных»), №16 (),
  №17 ( «Они остаются выбранными»), №18 ( «система может отказать»), №19 ( «Всё равно
  удалить» — удалить или убрать из группы), №20 ( «Система отказала»), №22 (`web/src/pages/admin/tokensMessages.ts` —
  три формы «выпустить»), №23 (), №24 (), №25 ( «Набор ролей»), №26 ( «Срок
  действия» против «Истекает»), №27 ( «Кем выпущен»), №30 ( — ошибка и пустой пункт одним
  текстом), №31 (`web/src/pages/admin/passwordResetMessages.ts`), №32 ( — совпадение с подписью «Забыли пароль» на
  странице входа), №33 ( «запрошена»), №34 ( «сбрасывать здесь нечего»), №38
  (`storekeeperGrantMessages.ts` «активы»), №39 ( «сверка»), №42 (`web/src/pages/admin/signInMessages.ts` — три
  точки вместо «…»).
- №6 (`web/src/pages/admin/groupsMessages.ts` «по имени, логину или e-mail»): смешение «логин»/«e-mail» с «имя пользователя»/
  «эл. почта» — я эту строку читал, но не выписал.
- №1-3, 15, 28: ранняя страница предлагает заменить «деактивировать» на «отключить». Я этот выбор не делал:
  отметил только разный регистр статуса (C). Слово — за владельцем.
- №44: ранняя страница не нашла словаря отказов. Механизм найден здесь: `web/src/utils/saveError.ts`
  скрывает текст сервера и выбирает текст по классу статуса из `web/src/components/ui/feedbackMessages.ts` (см. B и F).

### Есть у меня, нет в ранней странице

- Экраны и разделы без русского текста: `ModuleUninstallPage.tsx` (около 20 строк), `moduleLifecycleErrors.ts` (4),
  `GroupsPage.tsx` (около 25 зашитых строк, включая подписи столбцов и `aria-label`), `AppearanceSettingsPage.tsx` (6).
- Сообщения сервера, показываемые как есть: `web/src/pages/admin/AppearanceSettingsPage.tsx` вместе с текстом контраста
  `lib/letflow/identity/tenant.ex`; `web/src/pages/me/MySettingsPage.tsx`; `web/src/pages/admin/moduleLifecycle/moduleLifecycleErrors.ts`.
- Удаление группы (B): текст `web/src/pages/admin/groupsMessages.ts` недостижим, а общие тексты `web/src/components/ui/feedbackMessages.ts`
  говорят неправду о причине отказа.
- `web/src/pages/tasks/taskMessages.ts`: указание на пункт меню «Модули», которого нет.
- `web/src/pages/help/coreHelpMessages.ts` (перевёрнутый смысл) (орфография); `web/src/pages/admin/notificationTemplatesMessages.ts`
  (фигурные скобки); `web/src/pages/admin/companyConfigMessages.ts` («установка»).
- Журнал аудита: коды действий на экране и список действий сервера без подписи (`web/src/pages/admin/AuditLogPage.tsx`).
- Каталоги, которые ранняя страница не читала: `importMessages`, `usersImportMessages`,
  `officialFormsMessages`, `currenciesMessages`, `numberSequencesMessages`, `ledgerSettingsMessages`,
  `approvalRulesMessages` (замечаний нет), `printTemplatesMessages` (замечаний нет), `mySettingsMessages`,
  `docLayouts`, `dashboardMessages`, `taskMessages`, `feedbackMessages`, `navMessages`.
- Меню против заголовка экрана: «Аудит»/«Журнал аудита», «Токены»/«API-токены», «Импорт данных»/
  «Импорт справочных данных», «Определения»/«Бизнес-процессы».
- Мобильное приложение: полнота наборов ключей (434 в en и ru), «не доступна», «разрешения».

### Расхождение по термину «компания» / «организация»

Ранняя страница выбирает «компания» (её глоссарий и №35, 37, 43). Я предлагаю «организация»: в русских
частях 28 каталогов области слово «организация» встречается 37 раз против 24, меню называет арендаторов
«Организации» (`web/src/components/layout/navMessages.ts`), новый код называет группу полей «Организация»
(`web/src/pages/admin/official-forms/officialFormsMessages.ts`), а в `web/src/pages/tasks/taskMessages.ts` оба слова стоят в одной фразе. Решение — за
владельцем; до него строки не меняются.
