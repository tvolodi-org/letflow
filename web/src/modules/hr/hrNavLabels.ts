/** The words of the module's menu items in en, ru and kk, keyed by the route. The ru and kk words are a machine
 *  draft: docs/design-system/language-switch.md lists them for a native check. */
import type { ModuleWords } from '@/modules/types'

export const hrNavLabels: ModuleWords = {
  en: {
    '/admin/hr/employees': 'Employees (HR)',
    '/admin/hr/orders': 'Orders',
    '/hr/timesheets': 'Timesheet',
    '/admin/hr/hirings': 'Hirings',
    '/admin/hr/registers/contracts': 'Registers (HR)',
  },
  ru: {
    '/admin/hr/employees': 'Сотрудники (HR)',
    '/admin/hr/orders': 'Приказы',
    '/hr/timesheets': 'Табель',
    '/admin/hr/hirings': 'Наймы',
    '/admin/hr/registers/contracts': 'Реестры (HR)',
  },
  kk: {
    '/admin/hr/employees': 'Қызметкерлер (HR)',
    '/admin/hr/orders': 'Бұйрықтар',
    '/hr/timesheets': 'Табель',
    '/admin/hr/hirings': 'Жалдаулар',
    '/admin/hr/registers/contracts': 'Реестрлер (HR)',
  },
}
