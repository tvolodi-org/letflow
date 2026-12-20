# Производство (MES): проверка русских текстов экранов (mes.ru-review.m4)

Docs only: строки не менялись. Прочитано на `origin/main` (read-only, `git show origin/main:<path>`, продукт не клонировался). Номера строк относятся к `origin/main` на 2026-12-10; их надо перепроверить после движения trunk.

**Что прочитано.** Веб: `web/src/pages/entities/EntityCrudPage.tsx` (заголовок типа и подписи полей: 160–182, 300–341, 386–420), `web/src/i18n/entitiesMessages.ts` (en 100–172, ru 285–355, kk 490–537), `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` (весь файл) и `moduleLifecycleErrors.ts` (весь файл), `web/src/pages/admin/AuditLogPage.tsx–126, 264–265`, `web/src/i18n/auditMessages.ts–2`.

Пакет площадки: `priv/modules/mes_core/pack.json` (все 9 типов и их 47 полей).

Сервер: `lib/letflow/modules/mes_core/{recipes,work_orders,deviations,qc}.ex` (статусы и коды отказов), `lib/letflow/routers/tenant_modules.ex::POST /api/v1/tenant/modules/:module_id/ensure-seeds` (тексты отказов при установке модуля), `lib/letflow/api/error.ex–473` (`entity_type_managed`), `lib/letflow/routers/entities.ex::POST /api/v1/entities/records/:entity_type/export–568`. Мобильное: `apps/mobile/lib/i18n/l10n/app_ru.arb` (ключи `codes.*`, `stock.*`, `maintenance.*`; ключей MES нет). Сверка терминов с другими площадками: `web/src/modules/{stock,catalog_items,locations,assets,maintenance}` и `apps/mobile/lib/i18n/l10n/app_ru.arb`.

**Не прочитано (честно):** `web/src/pages/entities/EntityListBrowserPage.tsx` (прочитан только поиск по строкам с текстами ошибок), `web/src/pages/entities/ReportBuilderPage.tsx`, справочник `priv/labels/entities_defaults.json` (прочитан ключ `entities.*`), каталог `web/src/i18n/uiMessages.ts` (только поиск терминов), мобильные экраны (в площадке MES их нет), `docs/design/mes/*` (кроме §5–6 файла 06 — список стандартов).

**Главный вывод.** У площадки MES **нет своих экранов и нет своих русских строк**: в `web/src` и `apps/mobile/lib` нет ни одного ключа или текста с пометкой MES (проверено поиском по `mes`, `recipe`, `work order`, `batch`, `deviation`). Всё, что пользователь производства видит сегодня, — это (а) общие экраны записей, которые берут название типа и подписи полей из пакета площадки, (б) экран жизненного цикла модулей, где администратор ставит и снимает `mes_core`, и (в) коды отказов сервера, у которых нет русского текста нигде. Поэтому ниже почти все строки — **M (отсутствует)**: нечего переводить, потому что перевода нет.

## Источники терминов (проверка статуса)

Стандарты перечислены по источникам самого продукта (`docs/design/mes/06-market-and-standards-scan.md` §5–6 и комментарии в коде MES); сами стандарты в этой сессии **не открывались**, поэтому номера частей и редакции — **UNVERIFIED**.
- S1. ANSI/ISA-88 = IEC 61512 (управление партиями: рецептура, процедура, запись партии) — части и редакции UNVERIFIED (`docs/design/mes/06-market-and-standards-scan.md` §6).
- S2. ANSI/ISA-95 = IEC 62264 (уровень 3, производственный заказ) — части и редакции UNVERIFIED (там же §5).
- S3. 21 CFR Part 11.50 (проявление подписи: кто, когда, смысл) — номер части приведён по коду продукта (`lib/letflow/modules/mes_core/deviations.ex`, `priv/modules/mes_core/pack.json`), сам текст регулирования не открывался — UNVERIFIED.
- S4. ISO 9001 (п. 7.5 документированная информация, п. 8.6 выпуск продукции, п. 8.7 несоответствующие выходы) — пункты приведены по комментариям кода продукта (`lib/letflow/modules/mes_core/work_orders.ex`, `lib/letflow/modules/mes_core/qc.ex`, `lib/letflow/modules/mes_core/deviations.ex`; `lib/letflow/modules/mes_core/recipes.ex` — «ISO 9001 controlled records» без номера пункта), сам стандарт не открывался — UNVERIFIED.
- S5. Русские каталоги самого продукта — проверено чтением: «Количество» (`web/src/modules/stock/stockMessages.ts`), «Код партии» (`web/src/modules/catalog_items/catalogItemsMessages.ts`), «Единицы измерения» (`web/src/modules/catalog_items/catalogItemsMessages.ts`), «Код»/«Наименование» (`web/src/modules/locations/locationsMessages.ts`), «Наименование» (`web/src/modules/assets/assetsMessages.ts`), «Единица»/«Партия»/«Количество» (мобильное `apps/mobile/lib/i18n/l10n/app_ru.arb`).
- S6. Русская карта процессов площадки: `docs/bp/mes.ru.md` («модуль производства», «Администратор организации», «управление модулями»).
- S7. Карта процессов площадки (английская): `docs/bp/mes.json` (BP-MES-01…05, коды отказов при установке модуля).

Русские эквиваленты стандартов (ГОСТ Р ИСО 9001, ГОСТ Р ИСО 22400) как источники русских терминов **не проверялись** — номера и редакции UNVERIFIED; см. «Для владельца».

## Глоссарий (предлагаемый единый словарь площадки MES)

| Понятие | Принять | Не использовать | Источник |
|---|---|---|---|
| Recipe (master recipe) | **рецептура** | «рецепт» (кулинарный), «состав изделия» | S1; русская форма термина — UNVERIFIED |
| Recipe version | **версия рецептуры** | «рецепт №», «редакция рецепта» | S1 |
| Recipe ingredient line | **строка рецептуры** | «позиция рецептуры» (позиция = товар в этом продукте, S5) | S1 + S5 |
| Work order | **производственный заказ** | «рабочий заказ», «заказ-наряд» (наряд = смена на ремонте) | S2; точная русская форма — UNVERIFIED |
| Batch record | **запись партии** | «протокол партии», «журнал партии» | S1 |
| Batch (the produced quantity) | **партия (производственная)** | «партия» без уточнения — в продукте «партия» = партия товара (`catalog_lot`, S5) | S1 + S5 |
| Lot code | **код партии товара** | «лот», «лот-код» | S5 |
| Deviation (from the recipe or the process) | **отклонение** | «несоответствие» (по S4 — термин о готовой продукции, не об отклонении в процессе) | S4 + S1 |
| Deviation category | **категория отклонения** | «тип отклонения» (путается с типом записи) | S5 (паттерн «Категория») |
| Signature | **подпись** | «электронная подпись» (у нас проявление: кто, когда, смысл — S3) | S3 |
| Meaning of a signature | **смысл подписи** | «значение подписи», «назначение подписи» | S3 |
| QC sample | **проба контроля качества** | «образец», «выборка» (выборка — плановая, ГОСТ-оверка) | S4; точная русская форма — UNVERIFIED |
| QC result line | **строка результата контроля качества** | «результат QC», «измерение QC» (англицизм) | S4 |
| QC parameter | **показатель** | «параметр» (допустимо), «параметр QC» | S4 |
| Item (SKU) | **позиция** (справочник позиций) | «товар», «номенклатура» | S5 |
| The product a recipe makes | **изделие** | «позиция» (в производстве — изделие; термин расходится со справочником — см. «Для владельца») | S2; UNVERIFIED |
| Unit of measure | **единица измерения** | «ед. изм.» (в вебе склада так, S5), «юнит» | S5 |
| Quantity | **количество** | «объём» (другая величина) | S5 |
| Tolerance | **допуск** | «отклонение» (занято отклонением от рецептуры) | S1 (допуски в партиях) |
| Status | **статус** | «состояние» | S5 |
| Record (generic) | **запись** | «сущность», «объект» (машинные слова) | S5 (`entities.crud.list.emptyMessage` = «Записи не найдены.») |
| Reason for a refusal | **причина отказа** | «ошибка» (неизвестно, чья) | глоссарий склада (`stock.ru-review.md`) |
| Organisation (tenant) | **компания** | «тенант» (в русских каталогах — 6 случаев против 49 «компания» и 46 «организация») | S5 + измерение по каталогам; слово «организация» в `docs/bp/mes.ru.md` расходится — см. «Для владельца» |
| Module | **модуль** | «расширение», «плагин» | S6 |

## Таблица замечаний

Тип: **W** неверно (грамматика/термин), **I** не согласовано с другим экраном, **M** отсутствует/неполно, **S** звучит машинно, **T** слишком технично.

### A. Экран жизненного цикла модулей — единственный экран, где виден модуль `mes_core`

| № | Место (файл:строка) | Текущий текст | Тип | Проблема | Предлагаемый текст |
|---|---|---|---|---|---|
| R1 | `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | «Module lifecycle» | M, T | экран не переведён ни на один язык | «Жизненный цикл модулей» |
| R2 |  | «Installed modules» | M | то же | «Установленные модули» |
| R3 |  | «Rationale (required)» | M | то же | «Причина (обязательно)» |
| R4 |  | «Loading installed modules…»; «No installed modules.» | M | то же | «Загрузка установленных модулей…»; «Установленных модулей нет.» |
| R5 |  | «Module»; «Version» | M | то же | «Модуль»; «Версия» |
| R6 |  | «Uninstall» | M, I | в продукте запись удаляют («Удалить», `entities.crud.list.deleteAction`), код выводят («Вывести»); модуль удаляется безвозвратно | «Удалить» |
| R6a |  | ``Uninstall ${pending ?? ''}?`` | M, S | шаблон с переменной склеен без пробела — в русской строке порядок слов ломается | «Удалить модуль «{модуль}»?» |
| R6b |  | «Running work blocks the uninstall. Data is kept, and you can reactivate the module later.» | M | экран не переведён (см. R1–R10); по смыслу это главное предупреждение при удалении | «Незавершённая работа не даёт удалить модуль. Данные сохраняются, модуль можно включить снова позже.» |
| R6c |  | «Uninstall» (кнопка подтверждения) | M, I | кнопка повторяет R6, но в другом месте экрана | «Удалить» |
| R7 |  | «Reactivate»; «Uninstalled modules are not listed. Type the module id to reactivate it.» | M | то же | «Включить снова»; «Удалённые модули не показываются в списке. Введите идентификатор модуля, чтобы включить его снова.» |
| R8 |  | ``Module ${r.module_id} is now ${r.status}.`` | M, S | идентификатор и значение статуса подставляются как есть (английские) | «Модуль {id} теперь в статусе «{status}» (значения статусов — R75–R87)» |
| R9 |  | «This module still has running work and cannot be uninstalled.»; «Open instances: {n}»; «Open tasks: {n}»; «Finish or cancel the work and try again.» | M | то же | «По модулю есть незавершённая работа — удалить его нельзя.»; «Открытых экземпляров: {n}»; «Открытых задач: {n}»; «Завершите или отмените работу и повторите.» |
| R10 |  | «Other installed modules depend on this one:» | M | то же | «От этого модуля зависят другие установленные модули:» |
| R11 | `web/src/pages/admin/moduleLifecycle/moduleLifecycleErrors.ts` | «Module not found, or this action is not available» | M | то же | «Модуль не найден или это действие недоступно» |
| R12 | `web/src/pages/admin/moduleLifecycle/moduleLifecycleErrors.ts` | «You do not have access to this area. Contact your tenant administrator.» | M, W | «тенант» — в русских каталогах продукта «тенант» встречается 6 раз, «компания» — 49, «организация» — 46 (измерено поиском по `web/src/i18n/*.ts` и `web/src/modules/*/*Messages.ts`); «тенант» — outlier | «У вас нет доступа к этому разделу. Обратитесь к администратору компании.» |
| R13 | `web/src/pages/admin/moduleLifecycle/moduleLifecycleErrors.ts` | «This module needs an upgrade before this action can be done.» | M | то же | «Модуль нужно обновить, прежде чем выполнить это действие.» |
| R14 | `web/src/pages/admin/moduleLifecycle/moduleLifecycleErrors.ts` | «Something went wrong. Try again.» | M, I | в площадке склада такой же общий текст переведён как «Что-то пошло не так. Повторите.» (`docs/bp/stock.ru-review.md`, R34) | «Что-то пошло не так. Повторите.» |
| R15 | `web/src/pages/admin/moduleLifecycle/moduleLifecycleErrors.ts` + `lib/letflow/routers/tenant_modules.ex::POST /api/v1/tenant/modules/:module_id/ensure-seeds` | «rationale is required»; «missing dependency: <id>»; «module already installed» | M, I | `detail` от сервера показывается как есть, поэтому английский текст отказа попадает на русский экран установки/снятия модуля (BP-MES-01, BP-MES-02) | «Укажите причину.»; «Не хватает модуля: {id}.»; «Модуль уже установлен.» |

### B. Названия типов записей MES на общих экранах записей

Заголовок экрана и список берут название типа из пакета (`web/src/pages/entities/EntityCrudPage.tsx`: `definition?.display_name ?? entityType`), поэтому в русском интерфейсе тип называется по-английски. В каталоге `web/src/i18n/entitiesMessages.ts` есть ключи `entities.entityType.*` только для десяти типов экзамена (en 163–172, ru 346–355, kk 528–537); ключей `entities.entityType.mes_*` в вебе нет.

В справочнике `priv/labels/entities_defaults.json` их тоже нет. Названия в каталоге стоят во множественном числе («Категории», «Вопросы») — предлагаем держать тот же вид.

| № | Место (файл:строка) | Текущий текст | Тип | Проблема | Предлагаемый текст |
|---|---|---|---|---|---|
| R16 | `priv/modules/mes_core/pack.json` (`mes_recipe`) | «Recipe» | M, I | нет ключа `entities.entityType.mes_recipe`; имя типа в русском каталоге — во множественном числе | «Рецептуры» |
| R17 |  (`mes_recipe_version`) | «Recipe version» | M, I | то же | «Версии рецептур» |
| R18 |  (`mes_recipe_line`) | «Recipe ingredient line» | M, I, T | то же; «ingredient line» — калька | «Строки рецептур» |
| R19 |  (`mes_work_order`) | «Work order» | M, I | то же | «Производственные заказы» |
| R20 |  (`mes_batch_record`) | «Batch record» | M, I | то же | «Записи партий» |
| R21 |  (`mes_deviation`) | «Deviation» | M, I | то же | «Отклонения» |
| R22 |  (`mes_signature`) | «Signature» | M, I | то же | «Подписи» |
| R23 |  (`mes_qc_sample`) | «QC sample» | M, I, T | то же; «QC» — англицизм | «Пробы контроля качества» |
| R24 |  (`mes_qc_result`) | «QC result line» | M, I, T | то же | «Строки результатов контроля качества» |

### C. Подписи полей MES на общих экранах записей

Подпись поля ищется как `entities.field.<имя поля>`; если ключа нет, показывается сам идентификатор (`web/src/pages/entities/EntityCrudPage.tsx`, заголовок столбца — ). Из 47 различных имён полей MES русскую подпись имеют три — `name` («Название», `web/src/i18n/entitiesMessages.ts`), `status` («Статус»), `description` («Описание»); остальные **44** показываются как `product_item_id`, `version_no`, `in_limits` и т. п. Место в таблице — строка поля в `priv/modules/mes_core/pack.json`.

| № | Место (файл:строка, поле) | Текущий текст | Тип | Проблема | Предлагаемый текст |
|---|---|---|---|---|---|
| R25 | `pack.json` `code` | `code` | M, S | идентификатор поля вместо подписи | «Код» |
| R26 | `pack.json` `product_item_id` | `product_item_id` | M, S, T | идентификатор поля | «Изделие» (термин расходится со справочником позиций — см. «Для владельца») |
| R27 | `pack.json` `active` | `active` | M, S | идентификатор поля; значение показывается как «Да»/«Нет» | «Действует» |
| R28 | `pack.json` `recipe_id` | `recipe_id` | M, S | идентификатор поля | «Рецептура» |
| R29 | `pack.json` `version_no` | `version_no` | M, S | идентификатор поля | «Номер версии» |
| R30 | `pack.json` `approved_by` | `approved_by` | M, S | идентификатор поля | «Утвердил» |
| R31 | `pack.json` `approved_at` | `approved_at` | M, S | идентификатор поля; в значении время | «Утверждено» |
| R32 | `pack.json` `version_id` | `version_id` | M, S | идентификатор поля | «Версия рецептуры» |
| R33 | `pack.json` `line_no` | `line_no` | M, S | идентификатор поля | «Номер строки» |
| R34 | `pack.json` `item_id` | `item_id` | M, S | идентификатор поля | «Позиция» (S5) |
| R35 | `pack.json` `uom_id` | `uom_id` | M, S, T | идентификатор поля | «Единица измерения» |
| R36 | `pack.json` `quantity` | `quantity` | M, S | идентификатор поля | «Количество» (S5) |
| R37 | `pack.json` `tolerance_pct` | `tolerance_pct` | M, S, T | идентификатор поля; процент не назван | «Допуск, %» |
| R38 | `pack.json` `number` | `number` | M, S | идентификатор поля; непонятно, номер чего | «Номер производственного заказа» |
| R39 | `pack.json` `number_year` | `number_year` | M, S | идентификатор поля | «Год номера» |
| R40 | `pack.json` `number_seq` | `number_seq` | M, S, T | идентификатор поля | «Порядковый номер за год» |
| R41 | `pack.json` `recipe_version_id` | `recipe_version_id` | M, S | идентификатор поля | «Версия рецептуры» |
| R42 | `pack.json` `product_item_id` | `product_item_id` | M, S, T | идентификатор поля | «Изделие» |
| R43 | `pack.json` `uom_id` | `uom_id` | M, S | идентификатор поля | «Единица измерения» |
| R44 | `pack.json` `quantity` | `quantity` | M, S | идентификатор поля | «Количество» |
| R45 | `pack.json` `work_order_id` | `work_order_id` | M, S | идентификатор поля | «Производственный заказ» |
| R46 | `pack.json` `batch_no` | `batch_no` | M, S | идентификатор поля | «Номер партии» |
| R47 | `pack.json` `lot_code` | `lot_code` | M, S | идентификатор поля; «lot» — англицизм, в продукте «код партии» (S5) | «Код партии товара» |
| R48 | `pack.json` `quantity` | `quantity` | M, S | идентификатор поля | «Количество» |
| R49 | `pack.json` `recorded_by` | `recorded_by` | M, S | идентификатор поля | «Записал» |
| R50 | `pack.json` `recorded_at` | `recorded_at` | M, S | идентификатор поля | «Записано» |
| R51 | `pack.json` `deviation_no` | `deviation_no` | M, S | идентификатор поля | «Номер отклонения» |
| R52 | `pack.json` `category` | `category` | M, S, T | идентификатор поля; категория чего — не сказано | «Категория отклонения» |
| R53 | `pack.json` `raised_by` | `raised_by` | M, S | идентификатор поля | «Заявил» |
| R54 | `pack.json` `raised_at` | `raised_at` | M, S | идентификатор поля | «Заявлено» |
| R55 | `pack.json` `deviation_id` | `deviation_id` | M, S | идентификатор поля | «Отклонение» |
| R56 | `pack.json` `signer_id` | `signer_id` | M, S | идентификатор поля | «Подписал» |
| R57 | `pack.json` `meaning` | `meaning` | M, S, T | идентификатор поля; в S3 это смысл подписи | «Смысл подписи» |
| R58 | `pack.json` `signed_at` | `signed_at` | M, S | идентификатор поля | «Подписано» |
| R59 | `pack.json` `batch_record_id` | `batch_record_id` | M, S | идентификатор поля | «Запись партии» |
| R60 | `pack.json` `sample_no` | `sample_no` | M, S | идентификатор поля | «Номер пробы» |
| R61 | `pack.json` `drawn_by` | `drawn_by` | M, S | идентификатор поля | «Взял пробу» |
| R62 | `pack.json` `drawn_at` | `drawn_at` | M, S | идентификатор поля | «Время взятия пробы» |
| R63 | `pack.json` `decided_by` | `decided_by` | M, S | идентификатор поля | «Решение принял» |
| R64 | `pack.json` `decided_at` | `decided_at` | M, S | идентификатор поля | «Время решения» |
| R65 | `pack.json` `decision_note` | `decision_note` | M, S | идентификатор поля | «Примечание к решению» |
| R66 | `pack.json` `sample_id` | `sample_id` | M, S | идентификатор поля | «Проба» |
| R67 | `pack.json` `parameter` | `parameter` | M, S | идентификатор поля | «Показатель» |
| R68 | `pack.json` `value` | `value` | M, S | идентификатор поля | «Значение» |
| R69 | `pack.json` `limit_min` | `limit_min` | M, S | идентификатор поля | «Нижний предел» |
| R70 | `pack.json` `limit_max` | `limit_max` | M, S | идентификатор поля | «Верхний предел» |
| R71 | `pack.json` `unit` | `unit` | M, S | идентификатор поля | «Единица измерения» |
| R72 | `pack.json` `in_limits` | `in_limits` | M, S | идентификатор поля; «in_limits» — машинное имя булева | «В пределах» |
| R73 | `pack.json` `recorded_by` | `recorded_by` | M, S | идентификатор поля | «Записал» |
| R74 | `pack.json` `recorded_at` | `recorded_at` | M, S | идентификатор поля | «Записано» |

### D. Значения статусов и категорий (показываются «как есть» в столбце «Статус»)

Общий экран записей выводит значение поля без перевода (`web/src/pages/entities/EntityCrudPage.tsx` — `formatCellValue`), поэтому английские значения и `snake_case` видны пользователю.

| № | Место (файл:строка) | Текущий текст | Тип | Проблема | Предлагаемый текст |
|---|---|---|---|---|---|
| R75 | `lib/letflow/modules/mes_core/recipes.ex` | `draft`, `approved` | M, S | значения статуса версии рецептуры | «Черновик»; «Утверждена» |
| R76 | `lib/letflow/modules/mes_core/recipes.ex` | `superseded` | M, S | та же строка — заменённая версия | «Заменена» |
| R77 | `lib/letflow/modules/mes_core/work_orders.ex` | `draft` | M, S | статус производственного заказа | «Черновик» |
| R78 | `lib/letflow/modules/mes_core/work_orders.ex` | `released` | M, S | статус заказа; смысл — заказ отдан в производство | «Выпущен» |
| R79 | `lib/letflow/modules/mes_core/work_orders.ex` | `in_progress` | M, S, T | `snake_case` в интерфейсе | «В работе» |
| R80 | `lib/letflow/modules/mes_core/work_orders.ex` | `completed` | M, S | | «Завершён» |
| R81 | `lib/letflow/modules/mes_core/work_orders.ex` | `cancelled` | M, S | | «Отменён» |
| R82 | `lib/letflow/modules/mes_core/deviations.ex` | `open`, `closed` | M, S | статус отклонения | «Открыто»; «Закрыто» |
| R83 | `lib/letflow/modules/mes_core/qc.ex` | `open` | M, S | статус пробы (то же слово, что у отклонения, но о разных объектах) | «Открыта» |
| R84 | `lib/letflow/modules/mes_core/qc.ex` | `held` | M, S | проба приостановлена решением лаборанта | «Приостановлена» |
| R85 | `lib/letflow/modules/mes_core/qc.ex` | `released` | M, S | то же слово «released», что у заказа (R78), но означает выпуск партии по качеству | «Выпущена» |
| R86 | `lib/letflow/modules/mes_core/qc.ex` | `rejected` | M, S | партия забракована | «Забракована» |
| R87 | `lib/letflow/modules/mes_core/deviations.ex` | `process`, `material`, `equipment`, `other` | M, S | категории отклонения — четыре английских слова в списке | «Технологический процесс»; «Материал»; «Оборудование»; «Прочее» |

### E. Коды отказов сервера (у них нет русского текста нигде)

Писатели MES возвращают код (`{:error, :код}`), а не текст; маршрута для них на `origin/main` нет, поэтому код пока виден только в ответе API. Перевод нужен там, где маршрут появится (задачи плана M2…M11, `docs/design/mes/13-phase1-plan.md`).

| № | Место (файл:строка, код) | Текущий текст | Тип | Проблема | Предлагаемый текст |
|---|---|---|---|---|---|
| R88 | `lib/letflow/modules/mes_core/recipes.ex` `:code_invalid`, `:name_invalid` | — | M | кода-текста нет | «Код рецептуры не заполнен или слишком длинный.»; «Название рецептуры не заполнено.» |
| R89 | `lib/letflow/modules/mes_core/recipes.ex` `:product_not_found`, `:item_not_found` | — | M | то же | «Позиция не найдена или выведена из оборота.» |
| R90 | `lib/letflow/modules/mes_core/recipes.ex` `:recipe_exists`, `:code_taken` | — | M | то же | «Для этого изделия рецептура уже есть.»; «Такой код рецептуры уже занят.» |
| R91 | `lib/letflow/modules/mes_core/recipes.ex` `:recipe_not_found`, `:version_not_found` | — | M | то же | «Рецептура не найдена.»; «Версия рецептуры не найдена.» |
| R92 | `lib/letflow/modules/mes_core/recipes.ex` `:version_frozen` | — | M, T | код говорит «заморожена», а по S4 версия **утверждена** и потому неизменяема | «Версия рецептуры утверждена — строки добавить нельзя.» |
| R93 | `lib/letflow/modules/mes_core/recipes.ex`, `lib/letflow/modules/mes_core/work_orders.ex` `:uom_invalid` | — | M, T | код не говорит, что не так | «Единица измерения не совпадает с базовой единицей позиции.» |
| R94 | `lib/letflow/modules/mes_core/recipes.ex` `:quantity_invalid`, `:tolerance_invalid` | — | M | то же | «Количество должно быть числом больше нуля.»; «Допуск — число от 0 до 100.» |
| R95 | `lib/letflow/modules/mes_core/work_orders.ex` `:version_not_approved` | — | M | то же | «Версия рецептуры не утверждена — заказ на неё создать нельзя.» |
| R96 | `lib/letflow/modules/mes_core/work_orders.ex` `:order_not_found`, `lib/letflow/modules/mes_core/work_orders.ex` `:not_found` | — | M | то же | «Производственный заказ не найден.» |
| R97 | `lib/letflow/modules/mes_core/work_orders.ex` `:order_not_in_progress` | — | M | то же | «Заказ не в работе — действие доступно только в статусе «В работе».» |
| R98 | `lib/letflow/modules/mes_core/work_orders.ex` `:status_invalid`, `:transition_refused` | — | M | то же | «Такого статуса заказа нет.»; «Этот переход статуса запрещён.» |
| R99 | `lib/letflow/modules/mes_core/deviations.ex` `:description_invalid`; `lib/letflow/modules/mes_core/deviations.ex` `:category_invalid` | — | M | то же | «Описание отклонения не заполнено или слишком длинное.»; «Такой категории отклонения нет.» |
| R100 | `lib/letflow/modules/mes_core/deviations.ex` `:meaning_invalid` | — | M, T | код не говорит, что такое «смысл» | «Смысл подписи не заполнен или слишком длинный.» |
| R101 | `lib/letflow/modules/mes_core/deviations.ex` `:deviation_closed` | — | M | то же | «Отклонение уже закрыто — изменить его нельзя.» |
| R102 | `lib/letflow/modules/mes_core/qc.ex` `:order_not_sampleable` | — | M | то же | «Пробу взять нельзя: заказ не в работе и не завершён.» |
| R103 | `lib/letflow/modules/mes_core/qc.ex` `:sample_decided` | — | M | то же | «По пробе уже принято решение — изменить её нельзя.» |
| R104 | `lib/letflow/modules/mes_core/qc.ex` `:parameter_invalid`, `:unit_invalid`, `:value_invalid`, `:limit_invalid` | — | M | то же | «Показатель не заполнен или слишком длинный.»; «Единица измерения не заполнена или слишком длинная.»; «Значение — не число.»; «Предел — не число.» |
| R105 | `qc.ex` (`:results_out_of_limits` в тексте модуля) | — | M, T | код говорит «результаты вне пределов» | «По пробе есть результаты вне пределов — выпуск невозможен.» |

### F. Журнал аудита и общие формулировки общих экранов

| № | Место (файл:строка) | Текущий текст | Тип | Проблема | Предлагаемый текст |
|---|---|---|---|---|---|
| R106 | `web/src/pages/admin/AuditLogPage.tsx` + действия MES (`lib/letflow/modules/mes_core/recipes.ex`; `lib/letflow/modules/mes_core/work_orders.ex`; `lib/letflow/modules/mes_core/deviations.ex`; `lib/letflow/modules/mes_core/qc.ex`) | `mes_recipe.created`, `mes_recipe_version.approved`, `mes_work_order.in_progress`, `mes_qc_sample.release`, … | M, S | экран аудита показывает код действия как есть, если ключа `audit.action.<действие>` нет (`web/src/i18n/auditMessages.ts`); все 13 действий MES без русских подписей | «Рецептура создана»; «Версия рецептуры утверждена»; «Строка рецептуры добавлена»; «Производственный заказ создан»; «Заказ переведён в статус «{статус}»»; «Запись партии создана»; «Отклонение заявлено»; «Отклонение закрыто»; «Подпись поставлена»; «Проба взята»; «Результат записан»; «По пробе принято решение «{решение}»» |
| R107 | `lib/letflow/api/error.ex` (показ: `web/src/pages/entities/EntityListBrowserPage.tsx`) | «Entity Type Is Managed by a Module» / «this entity type is reserved for or managed by a module and cannot be changed through this route» | M, T | все девять типов MES — управляемые модулем (`lib/letflow/routers/entities.ex::POST /api/v1/entities/records/:entity_type/export`), поэтому пользователь производства видит этот английский отказ на общем экране записей | «Тип записи принадлежит модулю»; «Этот тип записи закреплён за модулем, изменить его через этот экран нельзя» |
| R108 | `web/src/i18n/entitiesMessages.ts` (`entities.crud.notFound`) | «Неизвестный тип сущности.» | T, I | «сущность» — машинное слово; в этом же каталоге запись называется «запись» ( «Записи не найдены.») | «Неизвестный тип записи.» |
| R109 | `web/src/i18n/entitiesMessages.ts` (`entities.reports.field.entityType`) | «Тип сущности» | T, I | то же | «Тип записи» |
| R110 | `web/src/i18n/entitiesMessages.ts` (`entities.crud.form.restrictedFieldError`) | «У вас нет прав на запись защищённого поля. Обратитесь к администратору тенанта.» | W, I | «тенант» — см. R12 (в каталоге площадки — «компания») | «У вас нет прав на запись защищённого поля. Обратитесь к администратору компании.» |

### G. Мобильный уровень

| № | Место (файл:строка) | Текущий текст | Тип | Проблема | Предлагаемый текст |
|---|---|---|---|---|---|
| R111 | `apps/mobile/lib/i18n/l10n/app_ru.arb` (434 ключа: `codes.*`, `stock.*`, `maintenance.*`) | ключей MES нет | M | у мобильного уровня площадки MES нет вообще (в `apps/mobile/lib/features` только `codes`, `maintenance`, `stock`); русских строк MES не существует | когда у площадки появится мобильный экран, тексты берутся из этого глоссария (R16–R87) |

## Что в русских текстах хорошо (проверено, менять не надо)

- Общие экраны записей переведены полностью и связно: «Новая запись», «Изменить», «Удалить», «Действия», «Записи не найдены.», «Не удалось сохранить эту запись.» (`web/src/i18n/entitiesMessages.ts`); значения «Да»/«Нет» (`entities.crud.boolean.*`) годятся для булева поля `active`.
- Подписи `name`, `status`, `description` уже есть по-русски и по смыслу подходят MES (`web/src/i18n/entitiesMessages.ts`).
- Русская карта процессов площадки (`docs/bp/mes.ru.md`) уже задаёт словарь: «модуль производства», «управление модулями», «причина установки» — предлагаемые тексты R12, R15 и глоссарий этому следуют.

## Для владельца (D-251/D-252)

- **Ядро или настройка.** Всё, что перечислено выше, — часть ядра платформы (общие экраны записей, журнал аудита, экран модулей), а не площадки: починка делается в ядре, а не в пакете `mes_core`. Тенантская настройка может поменять только словарь параметров, единиц и пределов (это уже настройка, `docs/design/mes/13-phase1-plan.md`), но не названия типов, подписи полей и тексты отказов.
- **«Изделие» против «позиции».** Платформа называет элемент справочника «позицией» (S5), а в производстве изделие — это то, что выпускают по рецептуре. Предлагаю «Изделие» для `product_item_id` (R26, R42) и «Позиция» для ингредиента `item_id` (R34); решение владельца.
- **Термин «партия».** В продукте «партия» — это партия товара (`catalog_lot`, S5). Запись о произведённой партии (R20, R46) предлагается называть «запись партии» / «номер партии», чтобы её не путали со справочником партий; «производственная партия» как термин — UNVERIFIED.
- **«Компания» или «организация».** В русских каталогах продукта эти слова делятся почти поровну (49 и 46 вхождений; «тенант» — 6, это outlier). Ранняя страница площадки (`docs/bp/mes.ru-review.md`, глоссарий) выбрала «компания», а русская карта процессов (`docs/bp/mes.ru.md`) пишет «организация». В этой странице (R12, R110) выбрано «компания» — так же, как в каталоге развёртываний модулей (`web/src/pages/admin/module-rollouts/moduleRolloutsMessages.ts`). Слово для площадки выбирает владелец, и после решения `docs/bp/mes.ru.md` надо привести к нему.
- **Русские эквиваленты стандартов.** Термины S1–S4 взяты из англоязычных стандартов; русские издания (ГОСТ Р ИСО 9001, ГОСТ Р ИСО 22400) не проверялись — номера и редакции UNVERIFIED. Для казахстанской практики их надо найти и проверить.
- **Каталоги ru/kk.** Любой новый ключ в `web/src/i18n/entitiesMessages.ts` обязан быть во всех трёх локалях (en/ru/kk) и быть перегенерирован в `priv/labels/entities_defaults.json` (`web/src/i18n/__tests__/entitiesDefaultsDrift.test.ts`), иначе сломается тест расхождения. Русские тексты выше требуют проверки носителем языка, казахские — по общему правилу продукта.
- **Коды отказов MES (R88–R105) сейчас не видны пользователю:** маршрутов у писателей MES на `origin/main` нет (`lib/letflow/modules/mes_core/mes_core.ex` — `permissions: []` — `route_policies: []`). Тексты из таблицы E — заготовка для маршрутов, а не исправление видимого дефекта.

## Compared with mes.ru-review.md

Ранняя страница площадки (`docs/bp/mes.ru-review.md`, задача T-4004, прочитана на `origin/main` 3 Dec 2026) разбирала ту же площадку, когда `mes_core` был пустой оболочкой (версия 0.1.0, типов записей не было). Поэтому совпадает только часть про управление модулями, а расходится всё, что появилось в модуле после 3 Dec.

**Строки, которые есть в ранней странице, а в моей нет.**
- Экран развёртываний модулей (`web/src/pages/admin/module-rollouts/moduleRolloutsMessages.ts`): ранняя страница проверила уже существующие русские тексты — «Код ошибки» (), «Попытка» против en «Attempted» (), «Пропущено» / «Вне окна» (), kk-текст от первого лица (). Я этот экран не разбирал: он административный платформенный (развёртывание версии модуля по компаниям), а не экран производства; модуль MES попадает на него только своим идентификатором `mes_core`. Из этих строк настоящим дефектом выглядит только  — и он в зоне платформы.
- Подписи меню `web/src/components/layout/navMessages.ts` («Жизненный цикл модулей») и  («Развёртывание модулей»): ранняя страница отметила, что подпись в меню уже русская. Я беру ту же формулировку в R1, но отдельной строкой подпись меню не разбираю.
- Строки по русской карте площадки (`docs/bp/mes.ru.md`, таблица 4 ранней страницы): «Администратор организации» против «компания» в интерфейсе и код «output_refused» в русском тексте. Первый пункт у меня вынесен в «Для владельца» (не строкой), второй не разобран вовсе.
- Рекомендация перенести экран жизненного цикла модулей в каталог сообщений с en/ru/kk (как `moduleRolloutsMessages.ts`) и вопрос о том, как тексты отказов при установке доходят до русского пользователя (клиентская карта / устойчивый код ответа / локаль на сервере). Моя R15 предлагает тексты, но механизм не решает; три варианта ранней страницы остаются в силе.
- Строка 409 «module already installed» ранней страницей не была найдена и помечена UNVERIFIED; на сегодняшнем `origin/main` она есть — `lib/letflow/routers/tenant_modules.ex::POST /api/v1/tenant/modules/:module_id/ensure-seeds` (а два других отказа —  и , а не : файл с 3 Dec сдвинулся).

**Строки, которые есть в моей странице, а в ранней нет.**
- Всё про типы записей: сегодня `mes_core` версии 0.5.0, в пакете девять типов (`priv/modules/mes_core/pack.json`), и общие экраны записей показывают название типа и подписи полей. Девять названий типов (R16–R24), 44 подписи полей (R25–R74), 13 значений статусов и категорий (R75–R87).
- Коды отказов писателей MES (R88–R105): ранняя страница разбирала только отказы при установке модуля.
- Действия аудита MES (R106) и отказ `entity_type_managed`, который девять типов MES дают на общих экранах (R107).
- Собственные формулировки общего каталога, которые наследуют экраны MES: «Неизвестный тип сущности.» (R108), «Тип сущности» (R109), «администратору тенанта» (R110).
- Мобильная строка (R111) и счёт различных имён полей MES: 47, из них три переведены, 44 нет.

**Где страницы расходятся.**
- Слово для организации: ранняя страница выбрала «компания» и запретила смешивать с «организация»; моя страница идёт по тому же выбору (R12, R110), но в глоссарии и в «Для владельца» прямо сказано, что `docs/bp/mes.ru.md` до сих пор пишет «организация», а русские каталоги продукта делятся 49/46. Ранняя страница вынесла это как рекомендацию — слово выбирает владелец.
- Партия: в глоссарии ранней страницы batch = «партия», lot = «лот / партия поставки». У меня «партия» — это произведённая партия, но код партии товара (`lot_code`) назван «Код партии товара» (R47), а запись о произведённой партии — «Запись партии» (R20, R45, R59): в продукте «партия» уже занята справочником партий товара (`catalog_lot`, «Партия» в `web/src/modules/catalog_items/catalogItemsMessages.ts`).
- Производственный заказ: обе страницы предлагают «производственный заказ»; ранняя ссылается на GOST R 57194.1 / IEC 62264 (UNVERIFIED), я — на собственный обзор продукта `docs/design/mes/06-market-and-standards-scan.md` §5, с той же пометкой UNVERIFIED о русской форме.
- Рецептура: ранняя страница даёт «рецептура (химия) / технологический маршрут (дискретное производство)»; я беру только «рецептуру», а дискретный случай оставляю решением владельца.
- Строки установки: обе страницы предлагают «Укажите причину установки.» / «Укажите причину.» и «Этот модуль уже установлен в вашей компании.» / «Модуль уже установлен.» — тексты близки; мои короче, чтобы читаться как подпись поля причины, а не как инструкция.
