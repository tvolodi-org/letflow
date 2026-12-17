/** The words of the module's menu items in en, ru and kk, keyed by the route. The ru and kk words are a machine
 *  draft: docs/design-system/language-switch.md lists them for a native check. */
import type { ModuleWords } from '@/modules/types'

export const locationsNavLabels: ModuleWords = {
  en: {
    '/admin/locations': 'Locations',
    '/admin/locations/links': 'Location links',
  },
  ru: {
    '/admin/locations': 'Места хранения',
    '/admin/locations/links': 'Связи мест',
  },
  kk: {
    '/admin/locations': 'Орындар',
    '/admin/locations/links': 'Орын байланыстары',
  },
}
