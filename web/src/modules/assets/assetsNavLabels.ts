/** The words of the module's menu items in en, ru and kk, keyed by the route. The ru and kk words are a machine
 *  draft: docs/design-system/language-switch.md lists them for a native check. */
import type { ModuleWords } from '@/modules/types'

export const assetsNavLabels: ModuleWords = {
  en: {
    '/admin/assets/cards': 'Asset cards',
    '/admin/assets/documents': 'Asset documents',
    '/admin/assets/balances': 'Asset balances',
    '/admin/assets/movements': 'Asset movements',
    '/admin/assets/counts': 'Asset counts',
    '/admin/assets/settings': 'Asset settings',
  },
  ru: {
    '/admin/assets/cards': 'Карточки активов',
    '/admin/assets/documents': 'Документы по активам',
    '/admin/assets/balances': 'Остатки активов',
    '/admin/assets/movements': 'Движения активов',
    '/admin/assets/counts': 'Инвентаризация активов',
    '/admin/assets/settings': 'Настройки активов',
  },
  kk: {
    '/admin/assets/cards': 'Актив карточкалары',
    '/admin/assets/documents': 'Активтер құжаттары',
    '/admin/assets/balances': 'Активтер қалдығы',
    '/admin/assets/movements': 'Активтер қозғалысы',
    '/admin/assets/counts': 'Активтерді түгендеу',
    '/admin/assets/settings': 'Активтер баптаулары',
  },
}
