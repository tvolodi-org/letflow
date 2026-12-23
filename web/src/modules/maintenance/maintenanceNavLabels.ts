/** The words of the module's menu items in en, ru and kk, keyed by the route. The ru and kk words are a machine
 *  draft: docs/design-system/language-switch.md lists them for a native check. */
import type { ModuleWords } from '@/modules/types'

export const maintenanceNavLabels: ModuleWords = {
  en: {
    '/admin/maintenance/requests': 'Maintenance requests',
    '/admin/maintenance/orders': 'Maintenance orders',
    '/admin/maintenance/calendar': 'Maintenance calendar',
    '/maintenance/my-orders': 'My maintenance orders',
    '/admin/maintenance/classes': 'Equipment classes',
    '/admin/maintenance/plans': 'Maintenance plans',
    '/admin/maintenance/settings': 'Maintenance settings',
  },
  ru: {
    '/admin/maintenance/requests': 'Заявки на обслуживание',
    '/admin/maintenance/orders': 'Наряды на обслуживание',
    '/admin/maintenance/calendar': 'Календарь обслуживания',
    '/maintenance/my-orders': 'Мои наряды на обслуживание',
    '/admin/maintenance/classes': 'Классы оборудования',
    '/admin/maintenance/plans': 'Планы обслуживания',
    '/admin/maintenance/settings': 'Настройки обслуживания',
  },
  kk: {
    '/admin/maintenance/requests': 'Қызмет көрсету өтініштері',
    '/admin/maintenance/orders': 'Қызмет көрсету тапсырмалары',
    '/admin/maintenance/calendar': 'Қызмет көрсету күнтізбесі',
    '/maintenance/my-orders': 'Менің қызмет көрсету тапсырмаларым',
    '/admin/maintenance/classes': 'Жабдық сыныптары',
    '/admin/maintenance/plans': 'Қызмет көрсету жоспарлары',
    '/admin/maintenance/settings': 'Қызмет көрсету баптаулары',
  },
}
