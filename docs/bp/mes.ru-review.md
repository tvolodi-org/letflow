<!-- Russian text review of the area mes (T-4004). Docs only: no string was edited. Read at origin/main of the product, 3 Dec 2026, without a clone. -->

# MES: review of the Russian strings

## Scope and finding number one

The area `mes` has **no strings of its own**. The module `mes_core` is an empty shell: version 0.1.0, `permissions: []`, `route_policies: []` (`lib/letflow/modules/mes_core/mes_core.ex`). A search of `web/src` and `apps/mobile/lib` (and `app_ru.arb`) for `mes_core`, `production_order` and `work_order` found no MES screen, no MES key and no MES string. The only `work_orders` files belong to maintenance (`apps/mobile/lib/features/maintenance/work_orders_screen.dart`) and are not reviewed here.

What a MES user (the tenant administrator who installs the module) really sees are the **module-management** strings. This review covers these: (a) the server refusals of the install route, (b) the module-lifecycle page, (c) the module-rollouts catalog, (d) the navigation labels. Everything else for MES is a plan (`docs/design/mes/13-phase1-plan.md`, tasks M2..M11): when those screens exist, this review is repeated, and the glossary below is the starting vocabulary.

Overall verdict: the Russian that exists (rollouts catalog, navigation) is good and consistent. The real defects are **missing Russian**: the install refusals and the whole module-lifecycle page are English-only.

## Glossary (the terms the area needs)

| English | Russian to use | Source of the term |
|---|---|---|
| manufacturing execution system (MES) | система управления производством (MES) | ISA-95 / IEC 62264 title usage; Russian edition title UNVERIFIED |
| production order / work order | производственный заказ (not "наряд": "наряд-заказ" is repair-shop language) | GOST R 57194.1 / IEC 62264 Russian translation, number and clause UNVERIFIED |
| batch | партия (batch, ISA-88); lot = лот / партия поставки | ISA-88 / IEC 61512 Russian usage UNVERIFIED |
| recipe | рецептура (chemistry) / технологический маршрут (discrete) | ISA-88 (recipe), GOST 3.1109 "технологический маршрут" UNVERIFIED |
| module | модуль | catalog already uses it (`web/src/pages/admin/module-rollouts/moduleRolloutsMessages.ts`); consistent |
| company (tenant) | компания | catalog uses "компания" (`web/src/pages/admin/module-rollouts/moduleRolloutsMessages.ts`); keep, do not mix with "организация" / "арендатор" |
| rollout | развёртывание | `web/src/pages/admin/module-rollouts/moduleRolloutsMessages.ts`; consistent |
| uninstall / reactivate | удалить (снять) / включить снова | `web/src/components/layout/navMessages.ts` says "Жизненный цикл модулей" |
| rationale (reason) | причина (written reason) | `mes.ru.md` uses "причина"; keep |

Two recognised sources for the field vocabulary: ANSI/ISA-95 = IEC 62264 series (manufacturing operations) and ANSI/ISA-88 = IEC 61512 (batch control). Their Russian editions, numbers and clauses were **not opened: UNVERIFIED**. The terms above are proposals for the process owner to confirm, not quotations.

## Table 1. Server refusals shown to the administrator

The web app shows the 422 text of the server as it is (`web/src/pages/admin/moduleLifecycle/moduleLifecycleErrors.ts`: `details.detail` is passed through). The server texts are English only.

| Place | Current text | Problem | Proposed Russian text |
|---|---|---|---|
| `lib/letflow/routers/tenant_modules.ex::POST /api/v1/tenant/modules/:module_id/ensure-seeds` | `rationale is required` | missing Russian; too technical ("rationale") | Укажите причину установки. |
| `lib/letflow/routers/tenant_modules.ex::POST /api/v1/tenant/modules/:module_id/ensure-seeds` | `missing dependency: <dep_id>` | missing Russian; shows an internal module id | Нужный модуль не установлен: <имя модуля>. Сначала установите его. |
| install route, "already installed" 409 (text from `lib/letflow/design/req403-module-install-route.md`; the router line was not located: UNVERIFIED) | `module already installed` | missing Russian | Этот модуль уже установлен в вашей компании. |

Caution (flagged for the owner): the server has no Russian catalog; the web app would have to map the code to a catalog text, as it already does for 404/403/409 (see Table 2). Translating a free-text `detail` on the client is fragile. Option (a) a client map keyed by the 422 text (weak), (b) a stable error code in the answer, mapped on the client (preferred; a core change), (c) a server-side locale. Not decided here.

## Table 2. Module lifecycle page (`web/src/pages/admin/moduleLifecycle/`)

The page has no catalog: its texts are literals in the component, so a Russian or Kazakh user sees English.

| Place | Current text | Problem | Proposed Russian text |
|---|---|---|---|
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | Module lifecycle | missing; the menu label is already Russian | Жизненный цикл модулей (same as `web/src/components/layout/navMessages.ts`) |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | Installed modules | missing | Установленные модули |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | Loading installed modules… | missing | Загрузка установленных модулей… |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | No installed modules. | missing | Установленных модулей нет. |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | Reactivate | missing | Включить снова |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | Uninstalled modules are not listed. Type the module id to reactivate it. | missing | Удалённые модули в списке не показываются. Чтобы включить модуль снова, введите его идентификатор. |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | `Uninstall ${pending}?` | missing; template glued with a variable (word order breaks in ru) | Удалить модуль «{модуль}»? |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | This module still has running work and cannot be uninstalled. | missing | В модуле есть незавершённая работа, поэтому его нельзя удалить. |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | Finish or cancel the work and try again. | missing | Завершите или отмените работу и повторите попытку. |
| `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` | Other installed modules depend on this one: | missing | От этого модуля зависят другие установленные модули: |
| `web/src/pages/admin/moduleLifecycle/moduleLifecycleErrors.ts` | Module not found, or this action is not available | missing | Модуль не найден, или это действие недоступно. |
| `web/src/pages/admin/moduleLifecycle/moduleLifecycleErrors.ts` | You do not have access to this area. Contact your tenant administrator. | missing; "tenant" is a technical term | У вас нет доступа к этому разделу. Обратитесь к администратору вашей компании. |
| `web/src/pages/admin/moduleLifecycle/moduleLifecycleErrors.ts` | This module needs an upgrade before this action can be done. | missing | Сначала обновите модуль, затем повторите действие. |
| `web/src/pages/admin/moduleLifecycle/moduleLifecycleErrors.ts` | Something went wrong. Try again. | missing | Что-то пошло не так. Повторите попытку. |

Note: the same page calls the action both "uninstall" and, in the nav, "lifecycle". The uninstall route is switched off today (`config/config.exs`, per `docs/bp/mes.json` BP-MES-01 gap), so these strings are rarely reached on QA; the defect is still real when the flag is turned on.

## Table 3. Russian strings that exist (checked)

| Place | Current text | Problem | Proposed Russian text |
|---|---|---|---|
| `web/src/pages/admin/module-rollouts/moduleRolloutsMessages.ts` | Платформа · Эксплуатация | none | keep |
| `web/src/pages/admin/module-rollouts/moduleRolloutsMessages.ts` | Идентификатор модуля | none (consistent with Table 2 proposals) | keep |
| `web/src/pages/admin/module-rollouts/moduleRolloutsMessages.ts` | Код ошибки | too technical for an administrator, acceptable in a detail table | keep; optional: «Код сбоя» |
| `web/src/pages/admin/module-rollouts/moduleRolloutsMessages.ts` | Попытка (en "Attempted") | inconsistent: en is a past participle ("Attempted"), ru is a noun; the neighbour column "Завершено" (:43) is a participle | Предпринято попыток is too long; use «Опробовано»? UNVERIFIED: prefer «Запущено» to match "Начато/Остановлено/Завершено" |
| `web/src/pages/admin/module-rollouts/moduleRolloutsMessages.ts` | Пропущено / Вне окна (:52) | "Вне окна" is short for "outside window"; unclear alone | Вне окна обновления (the tooltip at :55 explains it) |
| `web/src/pages/admin/module-rollouts/moduleRolloutsMessages.ts` | Ошибок подряд: {count} из {limit} | none; kk uses "/" while ru uses "из" | keep (kk: «{limit}-ден {count}» is optional) |
| `web/src/pages/admin/module-rollouts/moduleRolloutsMessages.ts` | «Продолжить» повторит неудачные. | none; "Продолжить" matches the button (:67) | keep |
| `web/src/pages/admin/module-rollouts/moduleRolloutsMessages.ts` | Остальные компании не затронуты | none | keep |
| `web/src/components/layout/navMessages.ts` | Жизненный цикл модулей | none; technical but understandable | keep |
| `web/src/components/layout/navMessages.ts` | Развёртывание модулей | none; matches the page title | keep |

The kk text at `web/src/pages/admin/module-rollouts/moduleRolloutsMessages.ts` ("Қалған компанияларға тиіспедік") uses the first person plural, unlike the rest; out of scope (Russian review) but worth a Kazakh review.

## Table 4. The Russian description of the area (`docs/bp/mes.ru.md`)

| Place | Current text | Problem | Proposed Russian text |
|---|---|---|---|
| `mes.ru.md` (BP-MES-01) | право «управление модулями» | consistent with the role charter wording only if `docs/roles.md` uses it: UNVERIFIED | check against `docs/roles.md` |
| `mes.ru.md` (BP-MES-04) | «output_refused» | a code in a Russian text | keep as a quoted code, add "(код отказа)" |
| `mes.ru.md` (BP-MES-01) | Администратор организации | "организация" vs "компания" in the UI | use «Администратор компании» as the UI does |

## Mobile

`apps/mobile/lib/i18n/l10n/app_ru.arb` has no MES key and no module-management key (the mobile app has no module administration). Nothing to review.

## Recommendations (order)

1. Move the module-lifecycle page to a message catalog with en/ru/kk, like `moduleRolloutsMessages.ts` (a web task; not done here). Highest value, because the defect is the whole page.
2. Decide how install refusals reach a Russian user (options a/b/c in Table 1); flagged for the owner, because it touches the API.
3. Unify "организация / компания" in the docs and the UI (glossary row "company").
4. When M2..M11 screens exist, review them against the glossary and the sources (ISA-95, ISA-88: Russian editions to be opened and verified).

## What was not verified

- The Russian editions and clause numbers of ISA-95 / IEC 62264, ISA-88 / IEC 61512 and GOST: not opened (UNVERIFIED); no clause number is quoted.
- The line of the "already installed" 409 text in the router.
- Whether `ProcessModulesPage.tsx` shows install strings: no install literal was found in it by grep (`install` search), so no row.
