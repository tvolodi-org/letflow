/** hrRoutes — route objects of the HR module (HR slice H1, build rows W1 and W2; HR slice H2, build row W1;
 *  BP-HR-02, BP-HR-03, BP-HR-21 to BP-HR-23); registry.ts wraps them in ModuleGuard. The Chief HR Officer
 *  screen of the tenant administrator is a list route, so it is in the menu (no entry in
 *  docs/design-system/navigation-exceptions.md). The employee screens of the Chief HR Officer (build row W2)
 *  are the list of the cards and the two routes that open a card or a new employee in its detail pane (the
 *  rule 2a of the design system: one record is read and written in the pane of the list). The order register
 *  of slice H2 (build row W1) is the only
 *  other route of the HR module that is in the menu; the order and the new order are actions of the register
 *  and live in docs/design-system/navigation-exceptions.md.
 *
 *  The employee routes carry no `RequirePermission`: the HR permission of the Chief HR Officer is granted per
 *  user at the request edge (`Letflow.Api.HrOfficers`), and the access list of the SPA (`GET /me/access`) does
 *  not carry that per-user grant — the server refuses the calls of a caller without it (403 on the list, the
 *  same 404 as for an unknown card on a card, INV-5), and the screen shows that answer. */
import type { ReactElement } from 'react'
import type { RouteObject } from 'react-router-dom'
import { useParams } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import HrEmployeesPage from './HrEmployeesPage'
import HrOfficersPage from './HrOfficersPage'
import HrOrdersPage from './HrOrdersPage'
import { HR_ACCESS, HR_OFFICERS_MANAGE } from './hrPermissions'

/** The order of the route: its id is the record id of the order. The register opens it in its detail pane. */
function HrOrderRoute(): ReactElement {
  const { id } = useParams()
  return <HrOrdersPage orderId={id} />
}

/** The card of the route: its id is the record id of the card. The list of the cards opens it in its detail
 *  pane (the rule 2a of the design system), so the id of the record stays in the address. */
function HrEmployeeRoute(): ReactElement {
  const { id } = useParams()
  return <HrEmployeesPage employeeId={id} />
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
      { path: 'employees', element: <HrEmployeesPage /> },
      { path: 'employees/new', element: <HrEmployeesPage newEmployee /> },
      { path: 'employees/:id', element: <HrEmployeeRoute /> },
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
