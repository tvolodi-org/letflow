/** The words of the module's menu items in en, ru and kk, keyed by the route. The ru and kk words are a machine
 *  draft: docs/design-system/language-switch.md lists them for a native check. */
import type { ModuleWords } from '@/modules/types'

export const orgNavLabels: ModuleWords = {
  en: {
    '/admin/org/legal-entities': 'Legal companies',
    '/admin/org/sites': 'Sites',
    '/admin/org/units': 'Departments',
    '/admin/org/positions': 'Positions',
    '/admin/org/employees': 'Employees',
  },
  ru: {
    '/admin/org/legal-entities': 'Юридические лица',
    '/admin/org/sites': 'Площадки',
    '/admin/org/units': 'Подразделения',
    '/admin/org/positions': 'Должности',
    '/admin/org/employees': 'Сотрудники',
  },
  kk: {
    '/admin/org/legal-entities': 'Заңды тұлғалар',
    '/admin/org/sites': 'Алаңдар',
    '/admin/org/units': 'Бөлімшелер',
    '/admin/org/positions': 'Лауазымдар',
    '/admin/org/employees': 'Қызметкерлер',
  },
}
