/** hrRoutes — route objects of the HR module (HR slice H1, build row W1); registry.ts wraps them in ModuleGuard.
 *  The Chief HR Officer screen of the tenant administrator: it is the only route of the row, and it is a list
 *  route, so it is in the menu (no entry in docs/design-system/navigation-exceptions.md). The employee and
 *  signer screens of the later rows W2 and W3 add their own routes. */
import type { RouteObject } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import HrOfficersPage from './HrOfficersPage'
import { HR_OFFICERS_MANAGE } from './hrPermissions'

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
    ],
  },
]
