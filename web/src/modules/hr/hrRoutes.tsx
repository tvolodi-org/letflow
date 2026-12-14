/** hrRoutes — route objects of the HR module (HR slice H1, build rows W1 and W3; HR slice H2, build row W1;
 *  BP-HR-21 to BP-HR-23); registry.ts wraps them in ModuleGuard.
 *  The Chief HR Officer screen of the tenant administrator (`admin/hr/officers`), the Company signer screen
 *  of the officer (`hr/signers`) and the order screens of slice H2 (`admin/hr/orders`). The register and the
 *  Company signer are list routes, so both are in the menu (no entry in
 *  docs/design-system/navigation-exceptions.md); the order and the new order are actions of the register and
 *  live in docs/design-system/navigation-exceptions.md. */
import type { ReactElement } from 'react'
import type { RouteObject } from 'react-router-dom'
import { useParams } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import HrOfficersPage from './HrOfficersPage'
import HrOrdersPage from './HrOrdersPage'
import HrSignersPage from './HrSignersPage'
import { HR_ACCESS, HR_OFFICERS_MANAGE } from './hrPermissions'

/** The order of the route: its id is the record id of the order. The register opens it in its detail pane. */
function HrOrderRoute(): ReactElement {
  const { id } = useParams()
  return <HrOrdersPage orderId={id} />
}

export const hrRouteObjects: RouteObject[] = [
  {
    path: 'admin/hr',
    children: [
      {
        path: 'officers',
        element: (
          <RequirePermission permission={HR_OFFICERS_MANAGE}>
            <HrOfficersPage />
          </RequirePermission>
        ),
      },
      {
        path: 'orders',
        element: (
          <RequirePermission permission={HR_ACCESS}>
            <HrOrdersPage />
          </RequirePermission>
        ),
      },
      {
        path: 'orders/new',
        element: (
          <RequirePermission permission={HR_ACCESS}>
            <HrOrdersPage newOrder />
          </RequirePermission>
        ),
      },
      {
        path: 'orders/:id',
        element: (
          <RequirePermission permission={HR_ACCESS}>
            <HrOrderRoute />
          </RequirePermission>
        ),
      },
    ],
  },
  {
    path: 'hr',
    children: [
      {
        path: 'signers',
        element: (
          <RequirePermission permission={HR_ACCESS}>
            <HrSignersPage />
          </RequirePermission>
        ),
      },
    ],
  },
]
