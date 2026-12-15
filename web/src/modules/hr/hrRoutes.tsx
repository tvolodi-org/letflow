/** hrRoutes — route objects of the HR module (HR slice H1, build row W1; registry.ts wraps them in ModuleGuard).
 *  The Chief HR Officer screen of the tenant administrator, the order screens of slice H2 (build row
 *  W1; BP-HR-21 to BP-HR-23) and the hiring screens of slice H3 (build row B8; BP-HR-31). The register and
 *  the hirings list are the routes of the HR module that are in the menu; the order, the new order and the
 *  hiring are actions of them and live in docs/design-system/navigation-exceptions.md. */
import type { ReactElement } from 'react'
import type { RouteObject } from 'react-router-dom'
import { useParams } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import HrHiringsPage from './HrHiringsPage'
import HrOfficersPage from './HrOfficersPage'
import HrOrdersPage from './HrOrdersPage'
import { HR_ACCESS, HR_OFFICERS_MANAGE } from './hrPermissions'

/** The order of the route: its id is the record id of the order. The register opens it in its detail pane. */
function HrOrderRoute(): ReactElement {
  const { id } = useParams()
  return <HrOrdersPage orderId={id} />
}

/** The hiring of the route: its id is the id of the hiring process. The list opens it in its detail pane. */
function HrHiringRoute(): ReactElement {
  const { id } = useParams()
  return <HrHiringsPage hiringId={id} />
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
      {
        path: 'hirings',
        element: (
          <RequirePermission permission={HR_ACCESS}>
            <HrHiringsPage />
          </RequirePermission>
        ),
      },
      {
        path: 'hirings/:id',
        element: (
          <RequirePermission permission={HR_ACCESS}>
            <HrHiringRoute />
          </RequirePermission>
        ),
      },
    ],
  },
]
