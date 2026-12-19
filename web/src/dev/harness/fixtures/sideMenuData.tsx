/** Harness fixtures of the side menu as data (task T-4630). Invented data only.
 *  `side-menu-data`: stock installed, GET /me/menu answers the stock records.
 *  `side-menu-data-failed`: the same, but GET /me/menu fails, so the shell draws no module item (the web has no list of its own since T-4711) and shows the shared Banner with Retry.
 *  T-4631 (the groups): `side-menu-tree` presses Warehouse and Reports, so both are open and Operations is closed (the
 *  drawer is opened under 900 px); `side-menu-tree-closed` presses nothing; `side-menu-tree-one` answers
 *  one item only, drawn without its group; `side-menu-tree-rail` is the collapsed icon rail, without groups.
 *  T-4632 (the search): `side-menu-search` types a text that matches into the menu's field, `side-menu-search-none` one
 *  that does not (the drawer is opened under 900 px); `side-menu-search-long` is the company administrator's whole menu
 *  with the stock groups, for the browser check of the pinned header. */
import { lazy, Suspense, useEffect } from 'react'
import { useUiLocale, type UiLocale } from '@/i18n/uiLocaleStore'
import type { FixtureRoute, HarnessScreen } from '../types'
import { ALL_MODULE_IDS } from '../navRoleAccess'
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

const Shell = lazy(() => import('../navRoleShell'))

const MATCH: Record<UiLocale, string> = { en: 'bal', ru: 'остат', kk: 'қалд' }
const NO_MATCH: Record<UiLocale, string> = { en: 'payroll', ru: 'зарплата', kk: 'жалақы' }

/** Types into the menu's search field once it is on the page, through the native setter so React sees the change. */
function TypeInMenu({ texts }: { texts: Record<UiLocale, string> }): null {
  const text = texts[useUiLocale()]
  useEffect(() => {
    const id = window.setInterval(() => {
      const field = document.querySelector<HTMLInputElement>('[data-testid="nav-search-input"]')
      if (field == null || document.querySelector('[data-testid^="nav-branch-"]') == null) return
      window.clearInterval(id)
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(field, text)
      field.dispatchEvent(new Event('input', { bubbles: true }))
    }, 20)
    return () => window.clearInterval(id)
  }, [text])
  return null
}
const withSearch = (texts: Record<UiLocale, string>) => () => inShell(false, <><OpenDrawer /><TypeInMenu texts={texts} /></>)

export const sideMenuDataScreens: HarnessScreen[] = [
  { name: 'side-menu-tree', routes: routes(200, TREE), initialPath: '/balances', render: withOpenGroups },
  { name: 'side-menu-tree-closed', routes: routes(200, TREE), initialPath: '/balances', render: withDrawer },
  { name: 'side-menu-tree-one', routes: routes(200, { ...TREE, items: inTree.slice(3, 4) }), initialPath: '/balances', render: withDrawer },
  { name: 'side-menu-tree-rail', routes: routes(200, TREE, { v: 1, shell: { sidenav: { collapsed: true } }, screens: {} }), initialPath: '/balances', render: () => inShell(false) },
  { name: 'side-menu-search', routes: routes(200, TREE), initialPath: '/balances', render: withSearch(MATCH) },
  { name: 'side-menu-search-none', routes: routes(200, TREE), initialPath: '/balances', render: withSearch(NO_MATCH) },
  {
    name: 'side-menu-search-long',
    routes: [
      ...routes(200, TREE).slice(1, 2),
      { match: (path) => path === '/api/v1/me/modules', reply: () => ({ status: 200, body: { installed_modules: ALL_MODULE_IDS.map((m) => ({ module_id: m, version: '1' })) } }) },
      { match: (path) => path.startsWith('/api/'), reply: () => ({ status: 200, body: { items: [], rows: [], next_cursor: null, count: 0 } }) },
    ],
    render: ({ state }) => <Suspense fallback={null}><Shell screen="side-menu-search-long" role="admin" state={state} at="/instances" drawer="none" /></Suspense>,
  },
  { name: 'side-menu-data', routes: routes(200), initialPath: '/balances', render: () => inShell(false) },
  { name: 'side-menu-data-failed', routes: routes(500), initialPath: '/balances', render: () => inShell(false) },
]
