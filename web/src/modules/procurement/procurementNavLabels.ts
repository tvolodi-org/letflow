/** The words of the module's menu items in en, ru and kk, keyed by the route. The ru and kk words are a machine
 *  draft: docs/design-system/language-switch.md lists them for a native check. */
import type { ModuleWords } from '@/modules/types'

export const procurementNavLabels: ModuleWords = {
  en: {
    '/admin/procurement/requests': 'Purchase requests',
  },
  ru: {
    '/admin/procurement/requests': 'Заявки на закупку',
  },
  kk: {
    '/admin/procurement/requests': 'Сатып алу өтінімдері',
  },
}
