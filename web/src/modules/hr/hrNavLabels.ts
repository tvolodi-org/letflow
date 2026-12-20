/** The words of the module's menu items in en, ru and kk, keyed by the route. The ru and kk words are a machine
 *  draft: docs/design-system/language-switch.md lists them for a native check. */
import type { ModuleWords } from '@/modules/types'

export const hrNavLabels: ModuleWords = {
  en: {
    '/admin/hr/employees': 'Employees (HR)',
    '/admin/hr/calendar': 'Working calendar',
    '/admin/hr/orders': 'Orders',
    '/admin/hr/orders?filter=signature': 'Orders waiting for signature',
    '/admin/hr/series': 'Order numbering',
    '/hr/timesheets': 'Timesheet',
    '/admin/hr/hirings': 'Hirings',
    '/admin/hr/registers/contracts': 'Registers (HR)',
  },
  ru: {
    '/admin/hr/employees': 'Сотрудники (HR)',
    '/admin/hr/calendar': 'Рабочий календарь',
    '/admin/hr/orders': 'Приказы',
    '/admin/hr/orders?filter=signature': 'Приказы, ожидающие подписи',
    '/admin/hr/series': 'Нумерация приказов',
    '/hr/timesheets': 'Табель',
    '/admin/hr/hirings': 'Наймы',
    '/admin/hr/registers/contracts': 'Реестры (HR)',
  },
  kk: {
    '/admin/hr/employees': 'Қызметкерлер (HR)',
    '/admin/hr/calendar': 'Жұмыс күнделі',
    '/admin/hr/orders': 'Бұйрықтар',
    '/admin/hr/orders?filter=signature': 'Қол қоюды күтетін бұйрықтар',
    '/admin/hr/series': 'Бұйрықтарды нөмірлеу',
    '/hr/timesheets': 'Табель',
    '/admin/hr/hirings': 'Жалдаулар',
    '/admin/hr/registers/contracts': 'Реестрлер (HR)',
  },
}
