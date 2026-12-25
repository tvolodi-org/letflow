/** hrRoutes — route objects of the HR module (HR slice H1, build rows W1 and W2; HR slice H2, build row W1;
 *  HR slice H3, build row B8; HR slice H6, build row H6-4; BP-HR-03, BP-HR-21 to BP-HR-24, BP-HR-31, BP-PLATFORM-60);
 *  registry.ts wraps them in ModuleGuard. The Chief HR Officer screen of the
 *  tenant administrator is GONE (T-4555, owner D-276 point 1: the HR access is a role permission now, not a list
 *  of people), so the module has no officers route and no officers nav item. The employee screens of the Chief HR
 *  Officer (build row W2) are the list of the cards and the two routes that open a card or a new employee in its
 *  detail pane (the rule 2a of the design system: one record is read and written in the pane of the list). The
 *  order register of slice H2 (build row W1) is the other route of the HR module that is in the menu; the order
 *  and the new order are actions of the register and live in docs/design-system/navigation-exceptions.md.
 *
 *  The month timesheet of the officer (`hr/timesheets`, slice H6, row H6-4) is a grid, not a list of records
 *  with a card, so it has no detail pane. It carries `RequirePermission` like every other route of this
 *  module: the HR access is a ROLE grant and the access list of the SPA carries it (the paragraph below).
 *
 *  The three employee routes render ONE element (`HrEmployeesRoute`): the list, the create form and the card
 *  are the panes of one screen, and the screen stays mounted when the address changes (the rule 2a of the
 *  design system: one record is read and written in the pane of the list). The two hiring routes render ONE
 *  element as well (`HrHiringsRoute`): the list of the hirings and the hiring that is open are the two panes
 *  of one screen (the owner rule of 15 Dec 2026: no separate page for a hiring). The two register routes of
 *  build row B10 render the same screen with another tab: a register is a TABLE of rows (it is not a record
 *  that is written), so it opens no pane of its own -- the address says which register is open.
 *
 *  The two working-calendar routes (HR slice H9, build row H9-3, BP-HR-91) render ONE element
 *  (`HrCalendarPage`): the list of the days of one year and the day that is open are the two panes of one
 *  screen (the rule 2a of the design system), and the address names the day that is open
 *  (`admin/hr/calendar` and `admin/hr/calendar/day/:id`).
 *
 *  The employee routes, the hiring routes and the timesheet route carry `RequirePermission` like the order routes (T-4555, owner D-276 point 1). Under the
 *  rule of this change the HR access is a ROLE grant, and the access list of the SPA (`GET /me/access`) DOES
 *  carry it: the request edge loads the tenant's grant overlay (`Letflow.Api.TenantGrants.load_for/2`) and
 *  `Letflow.Routers.Me` answers the effective permissions of the caller from it. So a caller whose role carries
 *  the HR access sees the HR screens and the HR menu entries, and a caller without it is refused by the SPA
 *  before the screen asks the server (the server refuses it too: 403 on the list, the same 404 as for an unknown
 *  card on a card, INV-5). The header of this file said the opposite before this change; that was the rule of the
 *  per-user officer list, which is gone. */
import type { ReactElement } from 'react'
import type { RouteObject } from 'react-router-dom'
import { useLocation, useParams } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import HrEmployeesPage from './HrEmployeesPage'
import HrHiringsPage from './HrHiringsPage'
import HrOrdersPage from './HrOrdersPage'
import HrCalendarPage from './HrCalendarPage'
import HrSeriesPage from './HrSeriesPage'
import TimesheetPage from './TimesheetPage'
import HrRegistersPage from './HrRegistersPage'
import { DISMISSAL_TYPES } from './hrDismissal.api'
import { HR_ACCESS, HR_ORDERS_SIGN_READ } from './hrPermissions'

/** The tabs of the employee card that the address may name (T-4750; REQ-941 part 4, SR-21: the tab
 *  `contract` names the labour contract form of the card). */
const CARD_TABS = ['card', 'history', 'documents', 'leave', 'dismissal', 'contract'] as const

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
  // The address may name the TAB of the card that opens and the type of the dismissal (T-4750: the
  // "New order" menu of the register opens the Leave or the Dismissal tab of the chosen card).
  const params = new URLSearchParams(location.search)
  const tab = params.get('tab')
  const type = params.get('type')
  return (
    <HrEmployeesPage
      employeeId={isNew ? undefined : id}
      newEmployee={isNew}
      initialTab={CARD_TABS.find((value) => value === tab)}
      initialDismissalType={DISMISSAL_TYPES.find((value) => value === type)}
    />
  )
}

export const hrRouteObjects: RouteObject[] = [
  {
    path: 'admin/hr',
    children: [
      {
        path: 'employees',
        element: (
          <RequirePermission permission={HR_ACCESS}>
            <HrEmployeesRoute />
          </RequirePermission>
        ),
      },
      {
        path: 'employees/new',
        element: (
          <RequirePermission permission={HR_ACCESS}>
            <HrEmployeesRoute />
          </RequirePermission>
        ),
      },
      {
        path: 'employees/:id',
        element: (
          <RequirePermission permission={HR_ACCESS}>
            <HrEmployeesRoute />
          </RequirePermission>
        ),
      },
      {
        path: 'orders',
        element: (
          <RequirePermission permission={HR_ACCESS} orPermission={HR_ORDERS_SIGN_READ}>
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
        path: 'series',
        element: (
          <RequirePermission permission={HR_ACCESS}>
            <HrSeriesPage />
          </RequirePermission>
        ),
      },
      {
        // The working calendar of a year (HR slice H9, build row H9-3, BP-HR-91): the list of the days of the
        // year and the day that is open are ONE screen (the rule 2a of the design system), and the page reads
        // the day that is open from the address itself.
        path: 'calendar',
        element: (
          <RequirePermission permission={HR_ACCESS}>
            <HrCalendarPage />
          </RequirePermission>
        ),
      },
      {
        path: 'calendar/day/:id',
        element: (
          <RequirePermission permission={HR_ACCESS}>
            <HrCalendarPage />
          </RequirePermission>
        ),
      },
      {
        path: 'orders/:id',
        element: (
          <RequirePermission permission={HR_ACCESS} orPermission={HR_ORDERS_SIGN_READ}>
            <HrOrderRoute />
          </RequirePermission>
        ),
      },
      {
        path: 'hirings',
        element: (
          <RequirePermission permission={HR_ACCESS}>
            <HrHiringsRoute />
          </RequirePermission>
        ),
      },
      {
        path: 'hirings/:id',
        element: (
          <RequirePermission permission={HR_ACCESS}>
            <HrHiringsRoute />
          </RequirePermission>
        ),
      },
      {
        path: 'registers/contracts',
        element: (
          <RequirePermission permission={HR_ACCESS}>
            <HrRegistersPage tab="contracts" />
          </RequirePermission>
        ),
      },
      {
        path: 'registers/assignments',
        element: (
          <RequirePermission permission={HR_ACCESS}>
            <HrRegistersPage tab="assignments" />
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
          <RequirePermission permission={HR_ACCESS}>
            <TimesheetPage />
          </RequirePermission>
        ),
      },
    ],
  },
]
