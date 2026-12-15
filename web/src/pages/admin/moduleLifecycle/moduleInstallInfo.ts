/** T-4490: what the install section tells a tenant administrator about each product module.
 *  The lists are the modules' own `depends_on` and menu permissions (lib/letflow/modules/<id>/<id>.ex), written by hand:
 *  there is no catalogue route. Order = the install order (a missing dependency is a 422).
 *  T-4505: the base modules are in the list too (a tenant of a fresh registration has no module row at all,
 *  so `hr` could never be installed: the server asks for an active `tenant_modules` row of every `depends_on`). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface InstallableModule {
  id: string
  /** The module's own `depends_on`, written in the install order (the order of this list). */
  dependsOn: readonly string[]
  /** Permission atoms that its menu items need (data only; the screen shows the plain `access` text; never gated here: D-277). */
  permissions: readonly string[]
}

export const INSTALLABLE_MODULES: readonly InstallableModule[] = [
  { id: 'org', dependsOn: [], permissions: ['OrgStructureWrite', 'OrgEmployeesWrite'] },
  { id: 'locations', dependsOn: ['org'], permissions: ['LocationsWrite'] },
  { id: 'catalog_items', dependsOn: [], permissions: ['CatalogLotsWrite', 'CatalogConversionRead', 'CatalogLotQuality'] },
  { id: 'codes', dependsOn: [], permissions: [] },
  { id: 'stock', dependsOn: ['org', 'locations', 'catalog_items', 'codes'], permissions: ['StockRead', 'StockPost'] },
  { id: 'assets', dependsOn: ['org', 'locations', 'catalog_items', 'codes', 'stock'], permissions: ['AssetsRead', 'AssetsPost'] },
  { id: 'maintenance', dependsOn: ['assets'], permissions: ['MaintenanceRead', 'MaintenanceOrderManage'] },
  { id: 'hr', dependsOn: ['org'], permissions: ['HrOfficersManage', 'HrAccess'] },
  { id: 'procurement', dependsOn: ['org', 'catalog_items'], permissions: ['ProcurementRequestRead', 'ProcurementRequestWrite'] },
]

/** Product modules whose absence makes the first-login hint show (stock and codes are default or plumbing). */
export const PRODUCT_MODULE_IDS: readonly string[] = ['assets', 'maintenance', 'hr', 'procurement', 'exam', 'mes_core']

export interface ModuleLifecycleMessages {
  installHeading: string
  installLede: string
  order: string
  needsModules: string
  needsPermissions: string
  rolesNote: string
  install: string
  installed: string
  installTitle: (id: string) => string
  rationale: string
  rationaleDefault: string
  confirm: string
  cancel: string
  done: (id: string) => string
  failed: string
  loading: string
  pageTitle: string
  moduleCol: string
  installedHeading: string
  uninstall: string
  uninstallTitle: (id: string) => string
  moduleName: Record<string, string>
  access: Record<string, string>
}

export const moduleLifecycleMessages: Record<UiLocale, ModuleLifecycleMessages> = {
  en: {
    installHeading: 'Install modules',
    installLede: 'Install the product modules your company needs. Install them in this order: organisation, locations, catalogue items, codes, stock, assets, maintenance, HR, procurement.',
    order: 'Order',
    needsModules: 'Needs these modules first:',
    needsPermissions: 'Its menu items appear for people who hold:',
    rolesNote: 'Installing a module does not give anyone its menu. Give the role of the module on the Users screen (yourself too).',
    install: 'Install',
    installed: 'Installed',
    installTitle: (id) => `Install ${id}?`,
    rationale: 'Reason (optional)',
    rationaleDefault: 'Needed by the company',
    confirm: 'Install',
    cancel: 'Cancel',
    done: (id) => `Module ${id} is installed.`,
    failed: 'The module was not installed. Install the modules it needs first, then try again.',
    loading: 'Loading installed modules…',
    pageTitle: 'Module lifecycle',
    moduleCol: 'Module',
    installedHeading: 'Installed modules',
    uninstall: 'Uninstall',
    uninstallTitle: (id) => `Uninstall ${id}?`,
    moduleName: { org: 'Organisation', locations: 'Locations', catalog_items: 'Catalogue items', codes: 'Codes', stock: 'Stock', assets: 'Assets', maintenance: 'Maintenance', hr: 'HR', procurement: 'Procurement' },
    access: { org: 'A group with the organisation access (structure, employees)', locations: 'A group with the locations access (read, write)', catalog_items: 'A group with the catalogue access (items, lots, conversions)', codes: 'Nothing to give', stock: 'Role "Storekeeper"', assets: 'A group with the assets access (read, post)', maintenance: 'A group with the maintenance access (read, orders)', hr: 'A group with the HR officers access, and the HR access of each Chief HR Officer', procurement: 'A group with the purchase requests access (read, write)' },
  },
  ru: {
    installHeading: 'Установка модулей',
    installLede: 'Установите модули продукта, которые нужны вашей компании. Порядок установки: организация, локации, номенклатура, коды, склад, активы, обслуживание, кадры, закупки.',
    order: 'Порядок',
    needsModules: 'Сначала нужны модули:',
    needsPermissions: 'Пункты меню видны тем, у кого есть права:',
    rolesNote: 'Установка модуля не даёт никому его меню. Назначьте роль модуля на экране «Пользователи» (себе тоже).',
    install: 'Установить',
    installed: 'Установлен',
    installTitle: (id) => `Установить ${id}?`,
    rationale: 'Причина (необязательно)',
    rationaleDefault: 'Нужен компании',
    confirm: 'Установить',
    cancel: 'Отмена',
    done: (id) => `Модуль ${id} установлен.`,
    failed: 'Модуль не установлен. Сначала установите нужные ему модули и повторите.',
    loading: 'Загрузка установленных модулей…',
    pageTitle: 'Жизненный цикл модулей',
    moduleCol: 'Модуль',
    installedHeading: 'Установленные модули',
    uninstall: 'Удалить',
    uninstallTitle: (id) => `Удалить ${id}?`,
    moduleName: { org: 'Организация', locations: 'Локации', catalog_items: 'Номенклатура', codes: 'Коды', stock: 'Склад', assets: 'Активы', maintenance: 'Обслуживание', hr: 'Кадры', procurement: 'Закупки' },
    access: { org: 'Группа с доступом к организации (структура, сотрудники)', locations: 'Группа с доступом к локациям (чтение, запись)', catalog_items: 'Группа с доступом к номенклатуре (позиции, партии, пересчёты)', codes: 'Ничего назначать не нужно', stock: 'Роль «Кладовщик»', assets: 'Группа с доступом к активам (чтение, проведение)', maintenance: 'Группа с доступом к обслуживанию (чтение, заказы)', hr: 'Группа с доступом кадровых специалистов и права HR у каждого ответственного за HR', procurement: 'Группа с доступом к заявкам на закупку (чтение, запись)' },
  },
  kk: {
    installHeading: 'Модульдерді орнату',
    installLede: 'Компанияңызға қажет өнім модульдерін орнатыңыз. Орнату тәртібі: ұйым, локациялар, номенклатура, кодтар, қойма, активтер, қызмет көрсету, кадрлар, сатып алу.',
    order: 'Тәртіп',
    needsModules: 'Алдымен мына модульдер қажет:',
    needsPermissions: 'Мәзір тармақтары мына құқығы барларға көрінеді:',
    rolesNote: 'Модульді орнату ешкімге оның мәзірін бермейді. «Пайдаланушылар» экранында модуль рөлін тағайындаңыз (өзіңізге де).',
    install: 'Орнату',
    installed: 'Орнатылған',
    installTitle: (id) => `${id} орнату керек пе?`,
    rationale: 'Себебі (міндетті емес)',
    rationaleDefault: 'Компанияға қажет',
    confirm: 'Орнату',
    cancel: 'Бас тарту',
    done: (id) => `${id} модулі орнатылды.`,
    failed: 'Модуль орнатылмады. Алдымен оған қажет модульдерді орнатып, қайталаңыз.',
    loading: 'Орнатылған модульдер жүктелуде…',
    pageTitle: 'Модульдердің өмірлік циклі',
    moduleCol: 'Модуль',
    installedHeading: 'Орнатылған модульдер',
    uninstall: 'Жою',
    uninstallTitle: (id) => `${id} жою керек пе?`,
    moduleName: { org: 'Ұйым', locations: 'Локациялар', catalog_items: 'Номенклатура', codes: 'Кодтар', stock: 'Қойма', assets: 'Активтер', maintenance: 'Қызмет көрсету', hr: 'Кадрлар', procurement: 'Сатып алу' },
    access: { org: 'Ұйымға қолжетімділігі бар топ (құрылым, қызметкерлер)', locations: 'Локацияларға қолжетімділігі бар топ (оқу, жазу)', catalog_items: 'Номенклатураға қолжетімділігі бар топ (позициялар, партиялар, қайта есептеулер)', codes: 'Ештеңе тағайындау қажет емес', stock: '«Қоймашы» рөлі', assets: 'Активтерге қолжетімділігі бар топ (оқу, өткізу)', maintenance: 'Қызмет көрсетуге қолжетімділігі бар топ (оқу, тапсырыстар)', hr: 'Кадр мамандарының қолжетімділігі бар топ және әр HR жауаптысының HR құқығы', procurement: 'Сатып алу өтініштеріне қолжетімділігі бар топ (оқу, жазу)' },
  },
}
