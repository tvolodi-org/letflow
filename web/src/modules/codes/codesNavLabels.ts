/** The words of the module's menu items in en, ru and kk, keyed by the route. The ru and kk words are a machine
 *  draft: docs/design-system/language-switch.md lists them for a native check. */
import type { ModuleWords } from '@/modules/types'

export const codesNavLabels: ModuleWords = {
  en: {
    '/admin/codes': 'Codes',
  },
  ru: {
    '/admin/codes': 'Коды',
  },
  kk: {
    '/admin/codes': 'Кодтар',
  },
}
