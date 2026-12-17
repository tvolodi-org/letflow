/** The words of the module's menu items in en, ru and kk, keyed by the route. The ru and kk words are a machine
 *  draft: docs/design-system/language-switch.md lists them for a native check. */
import type { ModuleWords } from '@/modules/types'

export const stockNavLabels: ModuleWords = {
  en: {
    '/admin/stock/documents': 'Stock documents',
    '/admin/stock/balances': 'Balances',
    '/admin/stock/movements': 'Movements',
    '/admin/stock/counts': 'Counts',
    '/admin/stock/low-stock': 'Low stock',
    '/admin/stock/conclusions': 'Conclusions',
    '/admin/stock/quick-count': 'Quick count',
  },
  ru: {
    '/admin/stock/documents': 'Складские документы',
    '/admin/stock/balances': 'Остатки',
    '/admin/stock/movements': 'Движения',
    '/admin/stock/counts': 'Инвентаризации',
    '/admin/stock/low-stock': 'Ниже минимума',
    '/admin/stock/conclusions': 'Заключения',
    '/admin/stock/quick-count': 'Быстрый пересчёт',
  },
  kk: {
    '/admin/stock/documents': 'Қойма құжаттары',
    '/admin/stock/balances': 'Қалдықтар',
    '/admin/stock/movements': 'Қозғалыстар',
    '/admin/stock/counts': 'Түгендеулер',
    '/admin/stock/low-stock': 'Минимумнан төмен',
    '/admin/stock/conclusions': 'Қорытындылар',
    '/admin/stock/quick-count': 'Жылдам санақ',
  },
}
