/** The words of the module's menu items in en, ru and kk, keyed by the route. The ru and kk words are a machine
 *  draft: docs/design-system/language-switch.md lists them for a native check. */
import type { ModuleWords } from '@/modules/types'

export const locationsNavLabels: ModuleWords = {
  en: {
    '/admin/locations': 'Storage places',
    '/admin/locations/links': 'Storage place links',
  },
  ru: {
    '/admin/locations': 'Места хранения',
    '/admin/locations/links': 'Связи мест хранения',
  },
  kk: {
    '/admin/locations': 'Сақтау орындары',
    '/admin/locations/links': 'Сақтау орындарының байланыстары',
  },
}
