/** procurementRoutes — BP-PROCUREMENT-14 (the list and the record) and BP-PROCUREMENT-15 (the form a requester raises a
 *  request with). Route objects of the procurement module; registry.ts wraps them in ModuleGuard. */
import type { RouteObject } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import PurchaseRequestForm from './PurchaseRequestForm'
import { PROCUREMENT_REQUEST_READ, PROCUREMENT_REQUEST_WRITE } from './procurementPermissions'
import PurchaseRequestsPage from './PurchaseRequestsPage'

const page = (
  <RequirePermission permission={PROCUREMENT_REQUEST_READ}>
    <PurchaseRequestsPage />
  </RequirePermission>
)
const form = (
  <RequirePermission permission={PROCUREMENT_REQUEST_WRITE}>
    <PurchaseRequestForm />
  </RequirePermission>
)

export const procurementRouteObjects: RouteObject[] = [
  {
    path: 'admin/procurement/requests',
    children: [
      { index: true, element: page },
      { path: 'new', element: form },
      { path: ':id', element: page },
    ],
  },
]
