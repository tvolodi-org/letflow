/** hrRoutes — route objects of the HR module (HR slice H1, build rows W1 and W2); registry.ts wraps them in
 *  ModuleGuard. The Chief HR Officer screen of the tenant administrator is a list route, so it is in the menu
 *  (no entry in docs/design-system/navigation-exceptions.md). The employee screens of the Chief HR Officer
 *  (build row W2) are a list route and two routes reached from it.
 *
 *  The employee routes carry no `RequirePermission`: the HR permission of the Chief HR Officer is granted per
 *  user at the request edge (`Letflow.Api.HrOfficers`), and the access list of the SPA (`GET /me/access`) does
 *  not carry that per-user grant — the server refuses the calls of a caller without it (403 on the list, the
 *  same 404 as for an unknown card on a card, INV-5), and the screen shows that answer. */
import type { RouteObject } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import HrEmployeeCardPage from './HrEmployeeCardPage'
import HrEmployeeCreatePage from './HrEmployeeCreatePage'
import HrEmployeesPage from './HrEmployeesPage'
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
      { path: 'employees', element: <HrEmployeesPage /> },
      { path: 'employees/new', element: <HrEmployeeCreatePage /> },
      { path: 'employees/:id', element: <HrEmployeeCardPage /> },
    ],
  },
]
