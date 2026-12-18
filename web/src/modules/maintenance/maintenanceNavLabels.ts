/** The words of the module's menu items in en, ru and kk, keyed by the route. The ru and kk words are a machine
 *  draft: docs/design-system/language-switch.md lists them for a native check. */
import type { ModuleWords } from '@/modules/types'

export const maintenanceNavLabels: ModuleWords = {
  en: {
    '/admin/maintenance/requests': 'Maintenance requests',
    '/admin/maintenance/orders': 'Maintenance orders',
    '/admin/maintenance/calendar': 'Maintenance calendar',
    '/maintenance/my-orders': 'My maintenance orders',
  },
  ru: {
    '/admin/maintenance/requests': 'Заявки на обслуживание',
    '/admin/maintenance/orders': 'Наряды на обслуживание',
    '/admin/maintenance/calendar': 'Календарь обслуживания',
    '/maintenance/my-orders': 'Мои наряды на обслуживание',
  },
  kk: {
    '/admin/maintenance/requests': 'Қызмет көрсету өтініштері',
    '/admin/maintenance/orders': 'Қызмет көрсету тапсырмалары',
    '/admin/maintenance/calendar': 'Қызмет көрсету күнтізбесі',
    '/maintenance/my-orders': 'Менің қызмет көрсету тапсырмаларым',
  },
}
