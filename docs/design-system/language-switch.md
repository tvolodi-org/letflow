# Language switch

Owner decision D-083 (2026-11-03). The platform has a UI-language switch: English, Русский, Қазақша (en, ru, kk).
There is no `uz`.

## How it works

- One store: `web/src/i18n/uiLocaleStore.ts` (Zustand). `useUiLocale()` is the hook, `getUiLocale()` the plain accessor.
- Priority: `?lang=xx` address parameter > saved choice (`localStorage`, key `lf-locale`) > browser language
  (`navigator.languages`, read live) > `en`. An unsupported value is ignored at each step.
- `?lang` is not saved in `localStorage`. It is kept in `sessionStorage` (`lf-lang-param`) for the browser tab, because
  sign-in leaves the page and returns to `/` without the query. Choosing a language in the switcher saves it and clears
  the kept parameter. `<html lang>` follows the active language.
- The tenant `default_locale` tier stays unused, and there is no per-user profile setting yet (later work).
- The switcher of the shell is the group `Language` of the menu of the person (REQ-957,
  `web/src/components/layout/UserMenu.tsx`): the three locales with the check on the current one, and the choice is
  saved under the key of the store (`lf-locale`), as the switcher of the top bar saved it before. The per-user key of
  the component (`letflow.locale.<userKey>`) stays unused by the shell. The component `LanguageSwitcher`
  (`web/src/components/ui/`) is the switcher of the earlier top bar; the shell does not draw it any more. Choosing a
  language re-renders every area at once, without reload.
- Areas that read the store: `OrgIntlProvider`, `LocationsIntlProvider`, `CodesIntlProvider`,
  `CatalogItemsIntlProvider`, `ExamIntlProvider`, `EntitiesIntlProvider`, `ImportIntlProvider`, `LoginIntlProvider`,
  `ThemeToggle`, `useFormMessages`, `useUiMessages`, and the left menu. Each module's own `resolveUiLocale()` with no
  argument returns the store's language (`resolveUiLocale([tag])` with candidates is unchanged).
- The session-locale store (REQ-285, date and number formats) is unchanged: its supported set
  (`PLATFORM_SUPPORTED_LOCALES`) has no ru or kk formats, so it does not follow the switch.
- The screen harness has no workaround any more: `HarnessPage` sets the store (not saved) from `?lang`.
  `web/scripts/screenshot.sh` already builds the harness URL with `lang=`, so `LF_SHOT_LANG` is the `?lang` parameter.
  The harness screen `topbar-language` mounts the component `LanguageSwitcher` itself (state `default`: menu open,
  `empty`: closed).

## How to add a language

1. Add the code to `UI_LOCALES` and `UI_LOCALE_LABELS` in `uiLocaleStore.ts` (its own name as the label).
2. Add the code to every module's and shared `*_UI_LOCALES` list and give each catalog the same id set
   (`entitiesMessages`, `loginMessages`, `importMessages`, `uiMessages`, `formMessages`, `themeToggleMessages`,
   `orgMessages`, `codesMessages`, `locationsMessages`, `catalogItemsMessages`, `examMessages`).
3. Add a `navMessages` block (`web/src/components/layout/navMessages.ts`): groups and one word per core route. The words of
   a module's menu items, permissions and official print forms are in the module's folder (`web/src/modules/<id>/`,
   the fields `navLabels`, `permissionLabels`, `permissionNotes` and `printForms` of its `ModuleDefinition`): add the language there.
4. Add it to `HARNESS_LANGS`; run the tests; list the new machine-draft words below for a native check.

## Left menu: machine draft for a native check

The ru and kk words below are a machine draft. Routes without a word keep the entry's own English label.

| Route / group | English | Русский (draft) | Қазақша (draft) |
|---|---|---|---|
| group `work` | Work | Работа | Жұмыс |
| group `tenantAdmin` | Company administration | Администрирование | Әкімшілік |
| group `platform` | Platform | Платформа | Платформа |
| `/instances` | Running processes | Запущенные процессы | Іске қосылған процестер |
| `/tasks` | My Tasks | Мои задачи | Менің тапсырмаларым |
| `/definitions` | Definitions | Определения | Анықтамалар |
| `/promotions` | Promotion Reviews | Проверка переноса | Көшірмені тексеру |
| `/dlq` | DLQ | Очередь ошибок | Қателер кезегі |
| `/webhooks` | Webhooks | Вебхуки | Вебхуктар |
| `/admin/users` | Users | Пользователи | Пайдаланушылар |
| `/admin/groups` | Groups | Группы | Топтар |
| `/admin/tokens` | Tokens | Токены | Токендер |
| `/admin/audit` | Audit | Аудит | Аудит |
| `/admin/print-templates` | Print Templates | Шаблоны печати | Басып шығару үлгілері |
| `/admin/import` | Import data | Импорт данных | Деректерді импорттау |
| `/admin/module-lifecycle` | Module lifecycle | Жизненный цикл модулей | Модульдердің өмірлік циклі |
| `/admin/health` | Health | Состояние | Күй |
| `/admin/metrics` | Metrics | Метрики | Метрикалар |
| `/admin/onboarding/new` | Register Tenant | Регистрация организации | Ұйымды тіркеу |
| `/admin/tenants` | Tenants | Организации | Ұйымдар |
| `/admin/services` | Services | Сервисы | Сервистер |
| `/admin/platform-migrations` | Platform Migrations | Миграции платформы | Платформа миграциялары |
| `/solution-packs` | Solution Packs | Пакеты решений | Шешім пакеттері |
| `/admin/event-retention` | Event Retention | Хранение событий | Оқиғаларды сақтау |
| `/admin/codes` | Codes | Коды | Кодтар |
| `/admin/org/legal-entities` | Legal companies | Юридические лица | Заңды тұлғалар |
| `/admin/org/sites` | Sites | Площадки | Алаңдар |
| `/admin/org/units` | Departments | Подразделения | Бөлімшелер |
| `/admin/org/positions` | Positions | Должности | Лауазымдар |
| `/admin/locations` | Storage places | Места хранения | Сақтау орындары |
| `/admin/locations/links` | Storage place links | Связи мест хранения | Сақтау орындарының байланыстары |
| `/admin/stock/balances` | Balances | Остатки | Қалдықтар |
| `/admin/stock/movements` | Movements | Движения | Қозғалыстар |
| `/admin/stock/counts` | Counts | Инвентаризации | Түгендеулер |
| banner | TEST ENVIRONMENT | ТЕСТОВАЯ СРЕДА | СЫНАҚ ОРТАСЫ |
| `/admin/org/employees` | Employees | Сотрудники | Қызметкерлер |
| `/admin/catalog/lots` | Lots | Партии | Партиялар |
| `/exam` | Exams | Экзамены | Емтихандар |
| `/admin/questions` | Question Bank | Банк вопросов | Сұрақтар банкі |
| `/exam/grading` | Grading | Оценивание | Бағалау |
