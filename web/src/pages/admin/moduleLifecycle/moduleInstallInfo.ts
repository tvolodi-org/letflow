/** T-4490: what the install section tells a tenant administrator about each product module.
 *  The lists are the modules' own `depends_on` and menu permissions (lib/letflow/modules/<id>/<id>.ex), written by hand:
 *  there is no catalogue route. Order = the install order (a missing dependency is a 422). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface InstallableModule {
  id: string
  dependsOn: readonly string[]
  /** Permission atoms that its menu items need (data only; the screen shows the plain `access` text; never gated here: D-277). */
  permissions: readonly string[]
}

export const INSTALLABLE_MODULES: readonly InstallableModule[] = [
  { id: 'codes', dependsOn: [], permissions: [] },
  { id: 'stock', dependsOn: ['catalog_items', 'codes', 'locations', 'org'], permissions: ['StockRead', 'StockPost'] },
  { id: 'assets', dependsOn: ['catalog_items', 'codes', 'locations', 'org', 'stock'], permissions: ['AssetsRead', 'AssetsPost'] },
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
    installLede: 'Install the product modules your company needs. Install them in this order: codes, then stock, then assets, then maintenance.',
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
    moduleName: { codes: 'Codes', stock: 'Stock', assets: 'Assets', maintenance: 'Maintenance', hr: 'HR', procurement: 'Procurement' },
    access: { codes: 'Nothing to give', stock: 'Role "Storekeeper"', assets: 'A group with the assets access (read, post)', maintenance: 'A group with the maintenance access (read, orders)', hr: 'A group with the HR officers access, and the HR access of each Chief HR Officer', procurement: 'A group with the purchase requests access (read, write)' },
  },
  ru: {
    installHeading: 'Установка модулей',
    installLede: 'Установите модули продукта, которые нужны вашей компании. Порядок установки: коды, затем склад, затем активы, затем обслуживание.',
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
    moduleName: { codes: 'Коды', stock: 'Склад', assets: 'Активы', maintenance: 'Обслуживание', hr: 'Кадры', procurement: 'Закупки' },
    access: { codes: 'Ничего назначать не нужно', stock: 'Роль «Кладовщик»', assets: 'Группа с доступом к активам (чтение, проведение)', maintenance: 'Группа с доступом к обслуживанию (чтение, заказы)', hr: 'Группа с доступом кадровых специалистов и права HR у ответственных за HR', procurement: 'Группа с доступом к заявкам на закупку (чтение, запись)' },
  },
  kk: {
    installHeading: 'Модульдерді орнату',
    installLede: 'Компанияңызға қажет өнім модульдерін орнатыңыз. Орнату тәртібі: кодтар, содан кейін қойма, активтер, қызмет көрсету.',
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
    moduleName: { codes: 'Кодтар', stock: 'Қойма', assets: 'Активтер', maintenance: 'Қызмет көрсету', hr: 'Кадрлар', procurement: 'Сатып алу' },
    access: { codes: 'Ештеңе тағайындау қажет емес', stock: '«Қоймашы» рөлі', assets: 'Активтерге қолжетімділігі бар топ (оқу, өткізу)', maintenance: 'Қызмет көрсетуге қолжетімділігі бар топ (оқу, тапсырыстар)', hr: 'Кадр мамандарының қолжетімділігі бар топ және HR жауаптыларының HR құқығы', procurement: 'Сатып алу өтініштеріне қолжетімділігі бар топ (оқу, жазу)' },
  },
}
