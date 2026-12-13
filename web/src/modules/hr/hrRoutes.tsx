/** hrRoutes — route objects of the HR module (HR slice H1, build row W1; registry.ts wraps them in ModuleGuard).
 *  The Chief HR Officer screen of the tenant administrator (`admin/hr/officers`) is a list route of the
 *  tenant administrator, so it is in the menu (no entry in docs/design-system/navigation-exceptions.md).
 *  The month timesheet of the officer (`hr/timesheets`, HR slice H6, row H6-4) is a screen of the
 *  officer himself: it is in the menu of the officer who holds the HR permission. The employee and
 *  signer screens of the later rows W2 and W3 add their own routes. */
import type { RouteObject } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import HrOfficersPage from './HrOfficersPage'
import TimesheetPage from './TimesheetPage'
import { HR_OFFICERS_MANAGE, HR_TIMESHEET_ACCESS } from './hrPermissions'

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
        path: 'timesheets',
        element: (
          <RequirePermission permission={HR_TIMESHEET_ACCESS}>
            <TimesheetPage />
          </RequirePermission>
        ),
      },
    ],
  },
]
