/** hrRoutes — route objects of the HR module (HR slice H1, build rows W1 and W2; HR slice H2, build row W1;
 *  HR slice H3, build row B8; BP-HR-02, BP-HR-03, BP-HR-21 to BP-HR-23, BP-HR-31); registry.ts wraps them in
 *  ModuleGuard. The Chief HR Officer screen of the tenant administrator (`admin/hr/officers`), the employee
 *  screens of the Chief HR Officer (`admin/hr/employees`, build row W2), the order screens of slice H2
 *  (`admin/hr/orders`) and the hirings of slice H3 (`admin/hr/hirings`) are the routes of the module. The
 *  officer list, the employee list, the order register and the hirings are list routes, so all of them are in
 *  the menu (no entry in docs/design-system/navigation-exceptions.md); the order, the new order and the
 *  hiring are actions of a register and live in docs/design-system/navigation-exceptions.md.
 *
 *  The Company signer has NO route of its own (owner rule of 15 Dec 2026, build row W3): it is a setting
 *  of the company, so its dated table is the tab `Signers` of the legal-entity record of the org module
 *  (`web/src/modules/hr/recordPanels.tsx`, the contribution the registry hands to the host screen).
 *
 *  The month timesheet of the officer (`hr/timesheets`, slice H6, row H6-4) is a grid, not a list of records
 *  with a card, so it has no detail pane. It carries no `RequirePermission` for the same reason as the employee
 *  routes: the screen shows the server's 403 as the refusal page.
 *
 *  The three employee routes render ONE element (`HrEmployeesRoute`): the list, the create form and the card
 *  are the panes of one screen, and the screen stays mounted when the address changes (the rule 2a of the
 *  design system: one record is read and written in the pane of the list). The two hiring routes render ONE
 *  element as well (`HrHiringsRoute`): the list of the hirings and the hiring that is open are the two panes
 *  of one screen (the owner rule of 15 Dec 2026: no separate page for a hiring).
 *
 *  The employee routes and the hiring routes carry no `RequirePermission`: the HR permission of the Chief HR
 *  Officer is granted per user at the request edge (`Letflow.Api.HrOfficers`), and the access list of the SPA
 *  (`GET /me/access`) does not carry that per-user grant — the server refuses the calls of a caller without it
 *  (403 on the list, the same 404 as for an unknown card on a card, INV-5), and the screen shows that answer.
 *  A client-side guard would refuse the screen to the very person the process names (the Chief HR Officer of
 *  the list of the tenant administrator, BP-HR-02). The officer list and the order routes DO carry it: they
 *  are the screens of a tenant-wide role and of a register of the company. */
import type { ReactElement } from 'react'
import type { RouteObject } from 'react-router-dom'
import { useLocation, useParams } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import HrEmployeesPage from './HrEmployeesPage'
import HrHiringsPage from './HrHiringsPage'
import HrOfficersPage from './HrOfficersPage'
import HrOrdersPage from './HrOrdersPage'
import TimesheetPage from './TimesheetPage'
import { HR_ACCESS, HR_OFFICERS_MANAGE } from './hrPermissions'

/** The order of the route: its id is the record id of the order. The register opens it in its detail pane. */
function HrOrderRoute(): ReactElement {
  const { id } = useParams()
  return <HrOrdersPage orderId={id} />
}

/** The hirings of the Chief HR Officer: the list and the hiring that is open are ONE screen (the rule 2a of
 *  the design system: one record is read and written in the pane of the list, never on a page of its own).
 *  Both routes render THIS element, so the screen stays mounted when the address changes: the list, its
 *  columns and its loaded rows survive a click on a row, and the panel of the hiring is the pane of the list
 *  (the employee routes of build row W2 do the same). */
function HrHiringsRoute(): ReactElement {
  const { id } = useParams()
  return <HrHiringsPage hiringId={id} />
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
      {
        path: 'hirings',
        element: <HrHiringsRoute />,
      },
      {
        path: 'hirings/:id',
        element: <HrHiringsRoute />,
      },
    ],
  },
  {
    path: 'hr',
    children: [{ path: 'timesheets', element: <TimesheetPage /> }],
  },
]
