/** Harness fixtures of the side menu as data (task T-4630). Invented data only.
 *  `side-menu-data`: stock installed, GET /me/menu answers the stock records.
 *  `side-menu-data-failed`: the same, but GET /me/menu fails, so the shell draws the module's own list.
 *  T-4631 (the groups): `side-menu-tree` presses Warehouse and Reports, so both are open and Operations is closed (the
 *  drawer is opened under 900 px); `side-menu-tree-closed` presses nothing; `side-menu-tree-one` answers
 *  one item only, drawn without its group; `side-menu-tree-rail` is the collapsed icon rail, without groups. */
import { useEffect } from 'react'
import type { FixtureRoute, HarnessScreen } from '../types'
import { makeRoutes, OpenDrawer } from './layoutBase'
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

const group = (name: string, order: number, en: string, ru: string, kk: string, parent?: string) => ({
  key: `stock.${name}`, module: 'stock', parent, order, label: { en, ru, kk },
})

const groups = [
  group('warehouse', 10, 'Warehouse', 'Склад', 'Қойма'),
  group('operations', 10, 'Operations', 'Операции', 'Операциялар', 'stock.warehouse'),
  group('reports', 20, 'Reports', 'Отчёты', 'Есептер', 'stock.warehouse'),
]

const REPORTS = ['balances', 'movements', 'low-stock']
const inTree = items.map((i, n) => {
  const path = i.key.slice('stock.'.length)
  return { ...i, order: (n + 1) * 10, parent: REPORTS.includes(path) ? 'stock.reports' : 'stock.operations' }
})

function routes(menuStatus: number, body: object = { modules: ['stock'], items }, seed: object | null = null): FixtureRoute[] {
  return [
    {
      match: (path) => path === '/api/v1/me/modules',
      reply: () => ({ status: 200, body: { installed_modules: [{ module_id: 'stock', version: '0.30.0' }] } }),
    },
    {
      match: (path) => path === '/api/v1/me/menu',
      reply: () => ({ status: menuStatus, body: menuStatus === 200 ? body : {} }),
    },
    ...makeRoutes(seed),
    ...layoutRoutes,
  ]
}

const TREE = { modules: ['stock'], groups, items: inTree }
const withDrawer = () => inShell(false, <OpenDrawer />)

/** Presses the group buttons once they are on the page, each one once (the harness location matches no menu address). */
function PressGroups({ keys }: { keys: string[] }): null {
  useEffect(() => {
    const left = [...keys]
    // The headless shot is taken right after load: without this the chevrons are caught in the middle of their turn.
    const style = document.createElement('style')
    style.textContent = '.lf-sidenav__branch, .lf-sidenav__branch .lf-icon { transition: none !important; }'
    document.head.appendChild(style)
    const id = window.setInterval(() => {
      const b = document.querySelector<HTMLButtonElement>(`[data-testid="nav-branch-${left[0]}"]`)
      if (b == null) return
      if (b.getAttribute('aria-expanded') !== 'true') b.click()
      left.shift()
      if (left.length === 0) window.clearInterval(id)
    }, 20)
    return () => {
      window.clearInterval(id)
      style.remove()
    }
  }, [keys])
  return null
}
const OPEN = ['stock.warehouse', 'stock.reports']
const withOpenGroups = () => inShell(false, <><OpenDrawer /><PressGroups keys={OPEN} /></>)

export const sideMenuDataScreens: HarnessScreen[] = [
  { name: 'side-menu-tree', routes: routes(200, TREE), initialPath: '/balances', render: withOpenGroups },
  { name: 'side-menu-tree-closed', routes: routes(200, TREE), initialPath: '/balances', render: withDrawer },
  { name: 'side-menu-tree-one', routes: routes(200, { ...TREE, items: inTree.slice(3, 4) }), initialPath: '/balances', render: withDrawer },
  { name: 'side-menu-tree-rail', routes: routes(200, TREE, { v: 1, shell: { sidenav: { collapsed: true } }, screens: {} }), initialPath: '/balances', render: () => inShell(false) },
  { name: 'side-menu-data', routes: routes(200), initialPath: '/balances', render: () => inShell(false) },
  { name: 'side-menu-data-failed', routes: routes(500), initialPath: '/balances', render: () => inShell(false) },
]
