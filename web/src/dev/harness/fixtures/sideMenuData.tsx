/** Harness fixtures of the side menu as data (task T-4630). Invented data only.
 *  `side-menu-data`: stock installed, GET /me/menu answers the stock records.
 *  `side-menu-data-failed`: the same, but GET /me/menu fails, so the shell draws the module's own list. */
import type { FixtureRoute, HarnessScreen } from '../types'
import { makeRoutes } from './layoutBase'
import { layoutRoutes } from './stockBalancesLayout'
import { inShell } from './stockBalancesShell'

const item = (path: string, en: string, ru: string, kk: string, permission = 'StockRead') => ({
  key: `stock.${path}`, module: 'stock', order: 10, route: `/admin/stock/${path}`, permission, label: { en, ru, kk },
})

const items = [
  item('documents', 'Stock documents', 'Складские документы', 'Қойма құжаттары'),
  item('balances', 'Balances', 'Остатки', 'Қалдықтар'),
  item('movements', 'Movements', 'Движения', 'Қозғалыстар'),
  item('counts', 'Counts', 'Инвентаризации', 'Түгендеулер'),
  item('low-stock', 'Low stock', 'Ниже минимума', 'Минимумнан төмен'),
  item('conclusions', 'Conclusions', 'Заключения', 'Қорытындылар'),
]

function routes(menuStatus: number): FixtureRoute[] {
  return [
    {
      match: (path) => path === '/api/v1/me/modules',
      reply: () => ({ status: 200, body: { installed_modules: [{ module_id: 'stock', version: '0.30.0' }] } }),
    },
    {
      match: (path) => path === '/api/v1/me/menu',
      reply: () => ({ status: menuStatus, body: menuStatus === 200 ? { modules: ['stock'], items } : {} }),
    },
    ...makeRoutes(null),
    ...layoutRoutes,
  ]
}

export const sideMenuDataScreens: HarnessScreen[] = [
  { name: 'side-menu-data', routes: routes(200), initialPath: '/balances', render: () => inShell(false) },
  { name: 'side-menu-data-failed', routes: routes(500), initialPath: '/balances', render: () => inShell(false) },
]
