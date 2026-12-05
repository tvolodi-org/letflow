/** procurementRoutes — BP-PROCUREMENT-14. Route objects of the procurement module; registry.ts wraps them in ModuleGuard. */
import type { RouteObject } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import PurchaseRequestsPage from './PurchaseRequestsPage'

export const PROCUREMENT_REQUEST_READ = 'ProcurementRequestRead'
const page = (
  <RequirePermission permission={PROCUREMENT_REQUEST_READ}>
    <PurchaseRequestsPage />
  </RequirePermission>
)

export const procurementRouteObjects: RouteObject[] = [
  {
    path: 'admin/procurement/requests',
    children: [
      { index: true, element: page },
      { path: ':id', element: page },
    ],
  },
]
