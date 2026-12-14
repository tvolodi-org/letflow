/** hrRoutes — route objects of the HR module (HR slice H2, build row W1); registry.ts wraps them in ModuleGuard.
 *  The order register and the order screens. The Chief HR Officer screen of the tenant administrator is gone
 *  (T-4555, owner D-276 point 1: the HR access is a role permission now, not a list of people), so the module
 *  has no route of its own for the officers. The register is the only route of the HR module that is in the
 *  menu; the order and the new order are actions of the register and live in
 *  docs/design-system/navigation-exceptions.md. */
import type { ReactElement } from 'react'
import type { RouteObject } from 'react-router-dom'
import { useParams } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import HrOrdersPage from './HrOrdersPage'
import { HR_ACCESS } from './hrPermissions'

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
]
