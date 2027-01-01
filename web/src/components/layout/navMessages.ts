/** navMessages — D-083. Labels of the left menu in en, ru, kk, keyed by the route (`to`). This file holds the words
 *  of the core entries only: the words of a module's entries are declared in the module's folder
 *  (`web/src/modules/<id>/`, `ModuleDefinition.navLabels`) and merged in below, so a new module adds no line here.
 *  An entry with no key keeps its own label.
 *  The ru and kk words are a machine draft: docs/design-system/language-switch.md lists them for a native check. */
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { REGISTERED_MODULES, mergeModuleWords } from '@/modules/registry'
import { GLOSSARY } from '@/i18n/glossary'

export type NavGroupId = 'work' | 'tenantAdmin' | 'platform'

/** REQ-945: the five groups of the section Company administration. */
export type NavAdminGroupId = 'people' | 'documents' | 'reference' | 'integrations' | 'system'

export interface NavCatalog {
  groups: Record<NavGroupId, string>
  /** REQ-945: the names of the five groups the 22 items of Company administration are drawn under. */
  adminGroups: Record<NavAdminGroupId, string>
  items: Record<string, string>
  signOut: string
  /** REQ-957: the accessible name of the trigger of the menu of the person and of the menu itself. */
  accountMenu: string
  /** REQ-957: the label of the line of the organisation in the header of the menu of the person. */
  organisation: string
  /** Accessible name of the main `nav` landmark. */
  mainNav: string
  /** Accessible name of the `aside` that holds the menu. */
  sidebar: string
  /** T-3298: shown when the server cut the list of processes that can be started from the menu. */
  startTruncated: string
  /** T-4632: the search field over the menu. `found` is read to a screen reader; `{n}` is the number of links shown. */
  search: { placeholder: string; nothingFound: string; found: string }
  /** T-4711: the module entries come only from the server's menu: the words of its loading and load-error states. */
  moduleMenu: { loading: string; failed: string; retry: string }
}

/** The word of the running processes comes from the glossary (T-5435): the menu and the page of the
 *  processes say one word, and the word is decided in one place. */
const RUNNING_PROCESSES = GLOSSARY['nav.runningProcesses']

const coreNavMessages: Record<UiLocale, NavCatalog> = {
  en: {
    groups: { work: 'Work', tenantAdmin: 'Company administration', platform: 'Platform' },
    adminGroups: {
      people: 'People and access',
      documents: 'Documents and print',
      reference: 'Reference data',
      integrations: 'Integrations',
      system: 'System',
    },
    signOut: 'Sign out',
    accountMenu: 'Account menu',
    organisation: 'Organisation',
    mainNav: 'Main',
    sidebar: 'Sidebar',
    startTruncated: 'Not all processes you can start are listed here.',
    search: { placeholder: 'Search the menu', nothingFound: 'Nothing found', found: 'Found: {n}' },
    moduleMenu: { loading: 'Loading the menu…', failed: 'The menu of the modules could not be loaded.', retry: 'Retry' },
    items: {
      '/instances': RUNNING_PROCESSES.en,
      '/tasks': 'My Tasks',
      '/definitions': 'Business processes',
      '/reports': 'Reports',
      '/promotions': 'Promotion Reviews',
      '/dlq': 'DLQ',
      '/webhooks': 'Webhooks',
      '/admin/users': 'Users',
      '/admin/groups': 'Groups',
      '/admin/tokens': 'Tokens',
      '/admin/audit': 'Audit',
      '/admin/process-metrics': 'Process metrics',
      '/admin/print-templates': 'Print Templates',
      '/admin/notification-templates': 'Notification templates',
      '/admin/official-forms': 'Official forms',
      '/admin/currencies': 'Currencies',
      '/admin/integration-mappings': 'Integration mappings',
      '/admin/approval-rules': 'Approval rules',
      '/admin/approval-routes': 'Approval routes',
      '/admin/scheduled-jobs': 'Scheduled jobs',
      '/admin/ledger-settings': 'Negative balances',
      '/admin/number-sequences': 'Number sequences',
      '/admin/dictionaries': 'Dictionaries',
      '/admin/time-codes': 'Time codes',
      '/admin/import': 'Import data',
      '/admin/module-lifecycle': 'Module lifecycle',
      '/admin/health': 'Health',
      '/admin/metrics': 'Metrics',
      '/admin/onboarding/new': 'Register Tenant',
      '/admin/tenants': 'Tenants',
      '/admin/services': 'Services',
      '/admin/module-rollouts': 'Module rollouts',
      '/admin/problem-reports': 'Problem reports',
      '/admin/platform-migrations': 'Platform Migrations',
      '/solution-packs': 'Solution Packs',
      '/admin/event-retention': 'Event Retention',
    },
  },
  ru: {
    groups: { work: 'Работа', tenantAdmin: 'Администрирование', platform: 'Платформа' },
    adminGroups: {
      people: 'Люди и доступ',
      documents: 'Документы и печать',
      reference: 'Справочные данные',
      integrations: 'Интеграции',
      system: 'Система',
    },
    signOut: 'Выйти',
    accountMenu: 'Меню профиля',
    organisation: 'Организация',
    mainNav: 'Основная навигация',
    sidebar: 'Боковая панель',
    startTruncated: 'Показаны не все процессы, которые вы можете запустить.',
    search: { placeholder: 'Поиск по меню', nothingFound: 'Ничего не найдено', found: 'Найдено: {n}' },
    moduleMenu: { loading: 'Загрузка меню…', failed: 'Не удалось загрузить меню модулей.', retry: 'Повторить' },
    items: {
      '/instances': RUNNING_PROCESSES.ru,
      '/tasks': 'Мои задачи',
      '/definitions': 'Бизнес-процессы',
      '/reports': 'Отчёты',
      '/promotions': 'Проверка переноса',
      '/dlq': 'Очередь ошибок',
      '/webhooks': 'Вебхуки',
      '/admin/users': 'Пользователи',
      '/admin/groups': 'Группы',
      '/admin/tokens': 'Токены',
      '/admin/audit': 'Аудит',
      '/admin/process-metrics': 'Метрики процессов',
      '/admin/print-templates': 'Шаблоны печати',
      '/admin/notification-templates': 'Шаблоны уведомлений',
      '/admin/official-forms': 'Официальные формы',
      '/admin/currencies': 'Валюты',
      '/admin/integration-mappings': 'Маппинги интеграций',
      '/admin/approval-rules': 'Правила утверждения',
      '/admin/approval-routes': 'Маршруты утверждения',
      '/admin/scheduled-jobs': 'Задания по расписанию',
      '/admin/ledger-settings': 'Отрицательные остатки',
      '/admin/number-sequences': 'Нумерация документов',
      '/admin/dictionaries': 'Справочники',
      '/admin/time-codes': 'Коды времени',
      '/admin/import': 'Импорт данных',
      '/admin/module-lifecycle': 'Жизненный цикл модулей',
      '/admin/health': 'Состояние',
      '/admin/metrics': 'Метрики',
      '/admin/onboarding/new': 'Регистрация организации',
      '/admin/tenants': 'Организации',
      '/admin/services': 'Сервисы',
      '/admin/module-rollouts': 'Развёртывание модулей',
      '/admin/problem-reports': 'Сообщения о проблемах',
      '/admin/platform-migrations': 'Миграции платформы',
      '/solution-packs': 'Пакеты решений',
      '/admin/event-retention': 'Хранение событий',
    },
  },
  kk: {
    groups: { work: 'Жұмыс', tenantAdmin: 'Әкімшілік', platform: 'Платформа' },
    adminGroups: {
      people: 'Адамдар және қолжетімділік',
      documents: 'Құжаттар және баспа',
      reference: 'Анықтамалық деректер',
      integrations: 'Интеграциялар',
      system: 'Жүйе',
    },
    signOut: 'Шығу',
    accountMenu: 'Профиль мәзірі',
    organisation: 'Ұйым',
    mainNav: 'Негізгі навигация',
    sidebar: 'Бүйір панелі',
    startTruncated: 'Іске қоса алатын процестердің барлығы көрсетілмеген.',
    search: { placeholder: 'Мәзірден іздеу', nothingFound: 'Ештеңе табылмады', found: 'Табылды: {n}' },
    moduleMenu: { loading: 'Мәзір жүктелуде…', failed: 'Модульдер мәзірін жүктеу мүмкін болмады.', retry: 'Қайталау' },
    items: {
      '/instances': RUNNING_PROCESSES.kk,
      '/tasks': 'Менің тапсырмаларым',
      '/definitions': 'Бизнес-процестер',
      '/reports': 'Есептер',
      '/promotions': 'Көшірмені тексеру',
      '/dlq': 'Қателер кезегі',
      '/webhooks': 'Вебхуктар',
      '/admin/users': 'Пайдаланушылар',
      '/admin/groups': 'Топтар',
      '/admin/tokens': 'Токендер',
      '/admin/audit': 'Аудит',
      '/admin/process-metrics': 'Процесс метрикалары',
      '/admin/print-templates': 'Басып шығару үлгілері',
      '/admin/notification-templates': 'Хабарландыру үлгілері',
      '/admin/official-forms': 'Ресми нысандар',
      '/admin/currencies': 'Валюталар',
      '/admin/integration-mappings': 'Интеграция сәйкестіктері',
      '/admin/approval-rules': 'Бекіту ережелері',
      '/admin/approval-routes': 'Бекіту маршруттары',
      '/admin/scheduled-jobs': 'Кесте бойынша тапсырмалар',
      '/admin/ledger-settings': 'Теріс қалдықтар',
      '/admin/number-sequences': 'Құжаттарды нөмірлеу',
      '/admin/dictionaries': 'Анықтамалықтар',
      '/admin/time-codes': 'Уақыт кодтары',
      '/admin/import': 'Деректерді импорттау',
      '/admin/module-lifecycle': 'Модульдердің өмірлік циклі',
      '/admin/health': 'Күй',
      '/admin/metrics': 'Метрикалар',
      '/admin/onboarding/new': 'Ұйымды тіркеу',
      '/admin/tenants': 'Ұйымдар',
      '/admin/services': 'Сервистер',
      '/admin/module-rollouts': 'Модульдерді тарату',
      '/admin/problem-reports': 'Мәселе туралы хабарламалар',
      '/admin/platform-migrations': 'Платформа миграциялары',
      '/solution-packs': 'Шешім пакеттері',
      '/admin/event-retention': 'Оқиғаларды сақтау',
    },
  },
}

const moduleNavLabels = mergeModuleWords(REGISTERED_MODULES, 'navLabels')
const withModuleLabels = (locale: UiLocale): NavCatalog => ({
  ...coreNavMessages[locale],
  items: { ...coreNavMessages[locale].items, ...moduleNavLabels[locale] },
})

export const navMessages: Record<UiLocale, NavCatalog> = {
  en: withModuleLabels('en'),
  ru: withModuleLabels('ru'),
  kk: withModuleLabels('kk'),
}

/** Label of a menu entry in `locale`; the entry's own (English) label when the route has no translation. */
export function navLabel(locale: UiLocale, to: string, fallback: string): string {
  return navMessages[locale].items[to] ?? fallback
}
