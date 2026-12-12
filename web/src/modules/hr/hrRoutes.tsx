/** hrRoutes — route objects of the HR module (HR slice H1, build rows W1 and W3); registry.ts wraps them in ModuleGuard.
 *  The Chief HR Officer screen of the tenant administrator (`admin/hr/officers`) and the Company signer
 *  screen of the officer (`hr/signers`). Both are list routes, so both are in the menu (no entry in
 *  docs/design-system/navigation-exceptions.md). The employee screens of row W2 add their own routes. */
import type { RouteObject } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import HrOfficersPage from './HrOfficersPage'
import HrSignersPage from './HrSignersPage'
import { HR_ACCESS, HR_OFFICERS_MANAGE } from './hrPermissions'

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
