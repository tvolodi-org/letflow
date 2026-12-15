/** hrRoutes — route objects of the HR module (HR slice H1, build rows W1, W2 and W3; HR slice H2, build
 *  row W1; BP-HR-02, BP-HR-03, BP-HR-04, BP-HR-21 to BP-HR-23); registry.ts wraps them in ModuleGuard.
 *  The Chief HR Officer screen of the tenant administrator (`admin/hr/officers`), the employee screens of
 *  the Chief HR Officer (`admin/hr/employees`, build row W2), the Company signer screen of the officer
 *  (`hr/signers`, build row W3) and the order screens of slice H2 (`admin/hr/orders`). The officer list, the
 *  employee list, the order register and the Company signer are list routes, so all of them are in the menu
 *  (no entry in docs/design-system/navigation-exceptions.md); the order and the new order are actions of the
 *  register and live in docs/design-system/navigation-exceptions.md.
 *
 *  The three employee routes render ONE element (`HrEmployeesRoute`): the list, the create form and the card
 *  are the panes of one screen, and the screen stays mounted when the address changes (the rule 2a of the
 *  design system: one record is read and written in the pane of the list).
 *
 *  The employee routes carry no `RequirePermission`: the server refuses the calls of a caller without the HR
 *  permission (403 on the list, the same 404 as for an unknown card on a card, INV-5), and the screen shows
 *  that answer. The Company signer and the order routes DO carry it: the SPA reads the per-user grant of the
 *  Chief HR Officer from `GET /me/access` (T-4411, row W3), so the gate knows a named officer. */
import type { ReactElement } from 'react'
import type { RouteObject } from 'react-router-dom'
import { useLocation, useParams } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import HrEmployeesPage from './HrEmployeesPage'
import HrOfficersPage from './HrOfficersPage'
import HrOrdersPage from './HrOrdersPage'
import HrSignersPage from './HrSignersPage'
import { HR_ACCESS, HR_OFFICERS_MANAGE } from './hrPermissions'

/** The order of the route: its id is the record id of the order. The register opens it in its detail pane. */
function HrOrderRoute(): ReactElement {
  const { id } = useParams()
  return <HrOrdersPage orderId={id} />
}

/** The employee screens of the Chief HR Officer: the list, the card and the create form are ONE screen (the
 *  rule 2a of the design system: one record is read and written in the pane of the list). All three routes
 *  render THIS element, so the screen stays mounted when the address changes: the search, the filter and the
 *  loaded pages of the list survive a click on a row, and a close does not reopen the first card (the panel
 *  of the platform remembers that its default was used).
 *
 *  The route names what the pane of the detail holds: the list alone, the create form or the card of that id,
 *  so a link and a reload keep the record open. */
function HrEmployeesRoute(): ReactElement {
  const { id } = useParams()
  const location = useLocation()
  // The route of a new employee is a static segment, so the params of the route carry no id there: the path
  // of the address names what the pane holds.
  const isNew = location.pathname.endsWith('/new')
  return <HrEmployeesPage employeeId={isNew ? undefined : id} newEmployee={isNew} />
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
      { path: 'employees', element: <HrEmployeesRoute /> },
      { path: 'employees/new', element: <HrEmployeesRoute /> },
      { path: 'employees/:id', element: <HrEmployeesRoute /> },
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
