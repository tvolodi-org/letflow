# Russian text review: area `platform`

Docs only: no string was edited. Revision read: `origin/main` of the product (3 Dec 2026), via `git show origin/main:<path>`.
Every `file:line` below is a path under `web/src/` unless it starts with `lib/` or `apps/`.

Scope read: the screens of the platform operator (Health, Metrics, Module rollouts, Tenants, Edit tenant, Register tenant,
Platform migrations, Event retention, Platform dashboard), the shared platform-call strings of the designer, the mobile `.arb`
files (`apps/mobile/lib/i18n/l10n/app_ru.arb`) and the server texts a user sees (`lib/`).
Not covered: the stock, assets and maintenance modules (other areas); the Kazakh texts (only noted where they decide a finding).

## Sources for the terms (D-251/D-252)

All three are UNVERIFIED: no source could be opened in this step, so none is quoted by clause or page.
- S1 Microsoft Language Portal / Microsoft Style Guide, ru-RU (the de-facto vocabulary of Russian software UI). UNVERIFIED.
- S2 ITIL 4 / ISO/IEC 20000 vocabulary as used in Russian service-management texts (incident, change, release, rollout). UNVERIFIED.
- S3 GOST R ISO/IEC 2382 (information-technology vocabulary) and the Russian-language Prometheus / PostgreSQL / Keycloak documentation for infrastructure terms. UNVERIFIED.

## Glossary (proposed single term per concept)

| English | Used now | Proposed | Source |
|---|---|---|---|
| tenant | арендатор / компания / организация (three words on the same concept) | **компания** in every user text (the UI already says «компания» 56 times against «арендатор» 19, «организаци-» 46: grep over `web/src`, tests excluded); «арендатор» only in developer-facing text | S1 (uses «клиент»/«организация» for tenant: UNVERIFIED), consistency with the owner's vocabulary in `docs/roles.md` |
| rollout | развёртывание | **развертывание** is S1's spelling; keep «развёртывание» if the project keeps ё everywhere, but then use it everywhere | S1, S2 |
| platform call / function | «функция платформы», «платформенная функция», «вызов платформы» | **функция платформы** (step: «вызов функции платформы») | consistency |
| endpoint | endpoint (Latin) | **конечная точка** (first use), «адрес» in plain text | S3 |
| dump / base backup | дамп, базовая копия | **резервная копия базы (дамп)**, **полная копия** | S3 PostgreSQL ru docs: UNVERIFIED |
| status / state | Статус, Состояние | **Статус** for a process/object, **Состояние** for a service part | S1 |
| slot / pool | слот, использование подключений | **подключение к базе** (pool = «пул подключений») | S3 |
| deactivate / reactivate (tenant) | деактивировать | **отключить / включить** company (user words); «деактивировать» only in admin text | S1 |
| purge | purge | **удалить данные безвозвратно** | S2 |

## Findings

Columns: place | current text | problem | proposed Russian text.
Problem codes: W wrong term, I inconsistent, M missing (no Russian at all), S machine-sounding, T too technical.

### A. Missing Russian (the screens ship in English only to a Russian user): the main defect

These pages call no message catalog: the strings are literals in the component (a `grep -nP "[А-Яа-я]"` over each file returned nothing; `Messages`/`useIntl` do not appear in them).

| Place | Current text | Problem | Proposed |
|---|---|---|---|
| pages/admin/platform-migrations/PlatformMigrationConsolePage.tsx:342 | `Platform Migrations` | M | Миграции платформы |
| pages/admin/event-retention/EventRetentionPage.tsx:219 | `Event Retention` | M | Хранение событий |
| pages/admin/event-retention/EventRetentionPage.tsx:34 | `Retention summary` | M | Сводка по хранению |
| pages/admin/event-retention/EventRetentionPage.tsx:43 | `None currently eligible` | M | Сейчас нет подходящих к архивации |
| pages/admin/event-retention/EventRetentionPage.tsx:141 | `Retired partition` | M | Выведенный раздел |
| pages/admin/event-retention/EventRetentionPage.tsx:142 | `Protected rows` | M | Защищённые записи |
| pages/admin/tenants/TenantsPage.tsx:109 | `Display name` | M | Название |
| pages/admin/tenants/TenantsPage.tsx:300 | `Confirm tenant lifecycle action` | M | Подтвердите действие с компанией |
| pages/admin/tenants/TenantsPage.tsx:354 | `An unexpected error occurred. Please try again.` | M | Непредвиденная ошибка. Повторите попытку. |
| pages/admin/tenants/TenantsPage.tsx:359 | `Tenant identifier is invalid. Use lowercase letters, digits, and hyphens only.` | M | Недопустимый идентификатор компании. Используйте строчные латинские буквы, цифры и дефис. |
| pages/admin/tenants/TenantsPage.tsx:362 | `Unsupported tenant lifecycle action.` | M | Это действие с компанией не поддерживается. |
| pages/admin/tenants/TenantsPage.tsx:368 | `This tenant no longer exists.` | M | Такой компании больше нет. |
| pages/admin/tenants/TenantsPage.tsx:371 | `This tenant is inactive. Contact a platform administrator.` | M | Компания отключена. Обратитесь к администратору платформы. |
| pages/admin/tenants/TenantsPage.tsx:374 | `You are not authorized to manage tenant lifecycle.` | M | У вас нет права управлять состоянием компаний. |
| pages/admin/tenants/EditTenantPage.tsx:110 | `Cannot update immutable fields. Only display_name, hostname, and redirect_uris may be changed.` | M, T | Эти поля изменить нельзя. Можно менять только название, адрес компании и адреса возврата после входа. |
| pages/admin/tenants/EditTenantPage.tsx:127 | `Tenant deactivated` / `Tenant reactivated` | M | Компания отключена / Компания снова включена |
| pages/admin/tenants/EditTenantPage.tsx:133 | `The platform tenant cannot be deactivated.` | M | Компанию платформы отключить нельзя. |
| pages/admin/tenants/EditTenantPage.tsx:188 | `No changes to save.` | M | Нет изменений для сохранения. |
| pages/admin/tenants/EditTenantPage.tsx:296 | `Display name` | M | Название |
| pages/admin/onboarding/RegisterTenantPage.tsx:45 | `The identity provider does not know this realm.` | M, T | Провайдер идентификации не знает такого realm. Проверьте идентификатор. (keep «realm»: the Keycloak term; S3 UNVERIFIED) |
| pages/admin/onboarding/RegisterTenantPage.tsx:46 | `The realm id must not be blank.` | M | Идентификатор realm не может быть пустым. |
| pages/admin/onboarding/RegisterTenantPage.tsx:63 | `Slug is required` | M, T | Укажите короткое имя компании (латиницей) |
| pages/admin/onboarding/RegisterTenantPage.tsx:71 | `Display name is required` | M | Укажите название компании |
| pages/admin/onboarding/RegisterTenantPage.tsx:77 | `Enter a valid email address` | M | Введите корректный адрес электронной почты |
| pages/admin/onboarding/RegisterTenantPage.tsx:87 | `Hostname is required` | M | Укажите адрес сайта компании |
| pages/admin/onboarding/RegisterTenantPage.tsx:121 | `The server rejected the submission due to a validation error. Please check all fields.` | M | Сервер отклонил заявку: часть полей заполнена неверно. Проверьте все поля. |
| pages/admin/onboarding/RegisterTenantPage.tsx:122 | `The server rejected this realm id.` | M | Сервер не принял этот идентификатор realm. |

Note: the English literals in these files are also outside the Kazakh catalog, so the same rows are missing in `kk`; the fix is one catalog per page
(the way `module-rollouts/moduleRolloutsMessages.ts:9` does it: a triple `[en, ru, kk]`).

### B. Inconsistent terms across screens

| Place | Current text | Problem | Proposed |
|---|---|---|---|
| pages/dashboard/dashboardMessages.ts:24 | `Не удалось загрузить название организации.` | I | …название компании. |
| pages/admin/module-rollouts/moduleRolloutsMessages.ts:55 | `Вне окна обновления компании` | I (company here, tenant elsewhere) | keep «компании»; this is the target word |
| pages/admin/MetricsSummaryPanel.tsx:74, :78, :79 | `Версии модулей по арендаторам`, `…для каждого арендатора`, `…журнале модулей арендатора` | I | …по компаниям; …для каждой компании; …журнале модулей компании |
| i18n/processDiagramMessages.ts:227, :230, :336 | `недоступен в этом арендаторе`, `В этом арендаторе нет…` | I | …недоступен в вашей компании; В вашей компании нет доступных функций платформы. |
| lib/letflow/platform_processes/definition_v4.ex:61 | `Регистрация организации` | I | Регистрация компании |
| lib/letflow/tenant_provisioner/limit_messages.ex:24, :31, :40 | `демо-пространств` (a fourth word for the same thing) | I, S | достигнут лимит демо-компаний; с этого источника за сегодня создано слишком много демо-компаний; для этого почтового домена за сегодня создано слишком много демо-компаний |
| i18n/processDiagramMessages.ts:86 vs :174, :251 vs :227 | `Функция платформы` / `Платформенная функция` / `платформенных функций` | I | Функция платформы (all four) |
| pages/admin/HealthDashboardPage.tsx:87 vs :91 | `Ключ секретов` vs `Главный ключ секретов` | I | Главный ключ секретов (both) |
| pages/admin/HealthDashboardPage.tsx:83 vs :101 | `Сбой` (part) vs `Сбой` (backup state) but «Норма» and «Работает» for ok | I | part: Работает / Не работает; backup: Норма / Сбой |
| pages/admin/MetricsSummaryPanel.tsx:68, :71, :76 | «сообщите оператору», «позвоните оператору», «обратитесь к оператору» | I | one verb: «сообщите оператору платформы» |
| pages/admin/module-rollouts/moduleRolloutsMessages.ts:42 | `Попытка` for column «Attempted» | W (it is a time) | Время попытки |
| pages/admin/module-rollouts/moduleRolloutsMessages.ts:43 | `Завершено` for «Completed» (time column) | W | Время завершения |
| pages/admin/module-rollouts/moduleRolloutsMessages.ts:38 | `Остановлено` for column «Halted» (a time) | W | Время остановки |
| pages/admin/module-rollouts/moduleRolloutsMessages.ts:37 | `Начато` (time column) | W | Время начала |
| pages/admin/module-rollouts/moduleRolloutsMessages.ts:36 | `Компании` for a counts column | W | Компаний (успешно / всего) |

### C. Too technical for the reader of the text

| Place | Current text | Problem | Proposed |
|---|---|---|---|
| pages/admin/HealthDashboardPage.tsx:91 | `…Проверьте LETFLOW_SECRETS_MASTER_KEY в окружении сервиса.` | T | Главный ключ секретов отсутствует или неверен. Сообщите оператору платформы: нужно проверить настройку ключа секретов сервиса. |
| pages/admin/HealthDashboardPage.tsx:94 | `…(LETFLOW_BACKUP_STATUS_DIR не задана). Попросите инфраструктуру проверить файлы статуса.` | T | На этом сервере не настроено чтение состояния резервных копий. Попросите инфраструктуру включить его. |
| pages/admin/HealthDashboardPage.tsx:105 | `См. docs/runbooks/backup-restore.md и сообщите…` | T | Резервное копирование не в порядке. Сообщите оператору платформы (инструкция по восстановлению: «Резервные копии и восстановление»). |
| pages/admin/HealthDashboardPage.tsx:89, :90, :92 | PostgreSQL, «миграции релиза», Keycloak, OIDC | T | keep names of products; replace «Выполните миграции релиза» by «Попросите оператора применить обновление базы данных» |
| pages/admin/HealthDashboardPage.tsx:96, :97, :98 | `Последний дамп`, `Последняя базовая копия`, `Последняя очистка` | T | Последняя резервная копия (дамп); Последняя полная копия; Последняя очистка старых копий |
| pages/admin/MetricsPage.tsx:23 | `endpoint /metrics вернул не текст Prometheus` | T | Метрики недоступны в этой установке: служба не отдаёт показатели в формате Prometheus. |
| pages/admin/MetricsSummaryPanel.tsx:58, :59, :60 | `занято слотов`, `вызовов медленнее 1 с с момента запуска сервиса`, `мин с последнего запуска` | T | занято подключений; доля вызовов дольше 1 с с момента запуска; минут с последнего запуска |

### D. Machine-sounding or hard to read

| Place | Current text | Problem | Proposed |
|---|---|---|---|
| pages/admin/MetricsSummaryPanel.tsx:77 | `Очереди задач для чтения пока нет, а плановые проверки не записывают время последнего запуска. Пока так, если…` | S | Состояние очереди и плановых проверок здесь пока не видно. Если плановая задача не сработала, сообщите оператору платформы. |
| pages/admin/MetricsSummaryPanel.tsx:78 | `Нужна отдельная страница, читающая модули самого арендатора. Пока её нет, обратитесь…` | S, T (describes a missing feature to the user) | Версии модулей здесь не показываются. Чтобы узнать версию модуля компании, обратитесь к оператору платформы. |
| pages/admin/MetricsSummaryPanel.tsx:79 | `…хранится в журнале модулей арендатора, который эта страница пока не умеет читать. Пока так, обратитесь…` | S | Результат последнего обновления модуля здесь не показывается. Обратитесь к оператору платформы. |
| pages/admin/MetricsSummaryPanel.tsx:57 | `в минуту` as a unit next to «Запросов в минуту» | S (repeats) | show «запросов/мин» once |
| pages/admin/module-rollouts/moduleRolloutsMessages.ts:21 | `Запуск развёртывания не завершился. Проверьте список и повторите попытку, если его там нет.` | S | Не удалось запустить развертывание. Проверьте список: если его там нет, повторите попытку. |
| pages/admin/module-rollouts/moduleRolloutsMessages.ts:64 | `Остановлено после {count} ошибок подряд…` (plural not declared) | W (grammar: «после 1 ошибок») | use ICU plural: «после {count, plural, one {# ошибки} few {# ошибок} many {# ошибок} other {# ошибки}} подряд» (check the ICU plural support of the catalog: UNVERIFIED) |
| pages/admin/module-rollouts/moduleRolloutsMessages.ts:59 | `Ошибок подряд: {count} из {limit}` | ok, kept as is (no plural problem: a colon form) | no change |
| pages/admin/module-rollouts/moduleRolloutsMessages.ts:52 | `Вне окна` | S | Вне окна обновления |
| pages/admin/module-rollouts/moduleRolloutsMessages.ts:50 | `Ошибка` as an outcome | I (other outcomes are states) | Не удалось |
| pages/admin/HealthDashboardPage.tsx:77 | `Если пользователи всё же жалуются на проблемы, откройте «Метрики».` | ok | no change |

### E. Designer platform-call messages (shared with the platform area)

| Place | Current text | Problem | Proposed |
|---|---|---|---|
| i18n/designerErrorMessages.ts:23 | `Шаг вызова платформы заполнен неверно.` | I | Шаг «вызов функции платформы» заполнен неверно. |
| i18n/designerErrorMessages.ts:24 | `Активировать этот процесс может только администратор платформы.` | ok | no change |
| i18n/designerErrorMessages.ts:27 | `Параметр ссылается на внутреннее системное…` | T | Параметр ссылается на служебное значение, которое здесь недоступно. Используйте переменную процесса. |
| i18n/designerErrorMessages.ts:35 | `Эта функция не разрешена в вашей компании.` | ok (uses «компании»: the target term) | no change |
| i18n/processDiagramMessages.ts:231 | `Аргументы` | I (the error texts say «параметр») | Параметры |
| i18n/processDiagramMessages.ts:232 | `Значения, записываемые в процесс` | S | Что функция запишет в процесс |
| i18n/processDiagramMessages.ts:237 | `Фиксированное значение` | ok | no change |
| i18n/processDiagramMessages.ts:244, :245, :246 | `из формы запуска`, `из предыдущего шага`, `из данных исполнителя` | ok | no change |
| i18n/processDiagramMessages.ts:174 | `Платформенная функция удалена: у ш…` | I | Функция платформы удалена: … |
| i18n/processDiagramMessages.ts:240 (en text read, ru not quoted) | variable-name rule | UNVERIFIED (ru not read in this step) | recheck |

### F. Mobile and server

| Place | Current text | Problem | Proposed |
|---|---|---|---|
| apps/mobile/lib/i18n/l10n/app_ru.arb:10-11 | `Компания не найдена` / `Не удалось найти компанию по этому коду…` | ok, uses the target term «компания» | no change; the mobile app has no other platform-scope string (grep `tenant\|platform\|company\|арендат` over `app_ru.arb` returned only these two keys) |
| lib/letflow/platform_processes/definition_v4.ex:61 | see B | I | Регистрация компании |
| lib/letflow/tenant_provisioner/limit_messages.ex:24-43 | see B | I, S | see B |

## Summary for the owner

- The decisive defect is A: nine platform-operator screens (tenants, edit tenant, register tenant, migrations, retention) have English literals only, so a Russian-speaking operator sees English; 26 rows listed.
- The decisive inconsistency is B: one concept ("tenant") has four Russian names («арендатор», «компания», «организация», «демо-пространство»); proposed one: «компания». The owner confirms the word.
- The module-rollouts time columns (B) name a moment with a noun for a state («Попытка», «Остановлено»).
- Nothing here was machine-checked by a native reviewer: the proposals are for a Russian-speaking owner to accept or change.
