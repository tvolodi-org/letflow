/** stockRoutes — GH 3767 / REQ-724. Route objects of the stock module; registry.ts wraps them in ModuleGuard. */
import type { RouteObject } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import BalancesPage from './register/BalancesPage'
import MovementsPage from './register/MovementsPage'
import DocumentsPage from './documents/DocumentsPage'
import DocumentPage from './documents/DocumentPage'
import DocumentNewPage from './documents/DocumentNewPage'
import CountsPage from './counts/CountsPage'
import StockHelpPage from './help/StockHelpPage'
import QuickCountPage from './quickCount/QuickCountPage'
import { STOCK_QUICK_COUNT, STOCK_READ, STOCK_WORKBOOK_APPLY } from './stockPermissions'
import WorkbookImportPage from './workbook/WorkbookImportPage'
import LowStockPage from './lowStock/LowStockPage'
import ConclusionsPage from './conclusions/ConclusionsPage'

export const stockRouteObjects: RouteObject[] = [
  {
    path: 'admin/stock/documents',
    element: (
      <RequirePermission permission={STOCK_READ}>
        <DocumentsPage />
      </RequirePermission>
    ),
  },
  {
    path: 'admin/stock/documents/new',
    element: (
      <RequirePermission permission={STOCK_READ}>
        <DocumentNewPage />
      </RequirePermission>
    ),
  },
  {
    path: 'admin/stock/documents/:id',
    element: (
      <RequirePermission permission={STOCK_READ}>
        <DocumentPage />
      </RequirePermission>
    ),
  },
  {
    path: 'admin/stock/balances',
    element: (
      <RequirePermission permission={STOCK_READ}>
        <BalancesPage />
      </RequirePermission>
    ),
  },
  {
    path: 'admin/stock/movements',
    element: (
      <RequirePermission permission={STOCK_READ}>
        <MovementsPage />
      </RequirePermission>
    ),
  },
  ...['admin/stock/counts', 'admin/stock/counts/:id'].map((path) => ({
    path,
    element: (
      <RequirePermission permission={STOCK_READ}>
        <CountsPage />
      </RequirePermission>
    ),
  })),
  ...['admin/stock/conclusions', 'admin/stock/conclusions/:id'].map((path) => ({
    path,
    element: (
      <RequirePermission permission={STOCK_READ}>
        <ConclusionsPage />
      </RequirePermission>
    ),
  })),
  { path: 'admin/stock/help/:topic', element: <StockHelpPage /> },
  {
    path: 'admin/stock/quick-count',
    element: (
      <RequirePermission permission={STOCK_QUICK_COUNT}>
        <QuickCountPage />
      </RequirePermission>
    ),
  },
  {
    path: 'admin/stock/workbook-import',
    element: (
      <RequirePermission permission={STOCK_WORKBOOK_APPLY}>
        <WorkbookImportPage />
      </RequirePermission>
    ),
  },
  {
    path: 'admin/stock/low-stock',
    element: (
      <RequirePermission permission={STOCK_READ}>
        <LowStockPage />
      </RequirePermission>
    ),
  },
]
