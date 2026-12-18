/** The words of the module's menu items in en, ru and kk, keyed by the route. The ru and kk words are a machine
 *  draft: docs/design-system/language-switch.md lists them for a native check. */
import type { ModuleWords } from '@/modules/types'

export const catalogItemsNavLabels: ModuleWords = {
  en: {
    '/admin/catalog/items': 'Items',
    '/admin/catalog/lots': 'Lots',
  },
  ru: {
    '/admin/catalog/items': 'Номенклатура',
    '/admin/catalog/lots': 'Партии',
  },
  kk: {
    '/admin/catalog/items': 'Номенклатура',
    '/admin/catalog/lots': 'Партиялар',
  },
}
