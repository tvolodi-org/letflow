/** maintenanceRoutes — GH 4802 / REQ-898. Route objects of the maintenance module; registry.ts wraps them in
 *  ModuleGuard, so a tenant without the module installed gets the not-found page.
 *
 *  The three addresses of the work requests are the panes of ONE screen (the rule 2a of the design system: one
 *  record is read and written in the pane of the list, never on a page of its own): the list, the record that is
 *  open (`requests/:id`) and the form of a new request (`requests/new`) render the same element, so the screen
 *  stays mounted when the address changes (the list, its filter and its rows survive the click on a row). The
 *  same holds for the work orders. */
import type { ReactNode } from 'react'
import type { RouteObject } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import MaintenanceCalendarPage from './MaintenanceCalendarPage'
import MaintenanceClassesPage from './MaintenanceClassesPage'
import MaintenanceOrdersPage from './MaintenanceOrdersPage'
import MaintenancePlanPage from './MaintenancePlanPage'
import MaintenancePlansPage from './MaintenancePlansPage'
import MaintenanceSettingsPage from './MaintenanceSettingsPage'
import MyMaintenanceOrdersPage from './MyMaintenanceOrdersPage'
import MaintenanceRequestsPage from './MaintenanceRequestsPage'
import { MAINTENANCE_ORDER_MANAGE, MAINTENANCE_PLAN_MANAGE, MAINTENANCE_READ, MAINTENANCE_REQUEST_CREATE, TASKS_READ } from './maintenancePermissions'

function guard(page: ReactNode, permission: string) {
  return <RequirePermission permission={permission}>{page}</RequirePermission>
}

export const maintenanceRouteObjects: RouteObject[] = [
  {
    path: 'admin/maintenance',
    children: [
      { path: 'requests', element: guard(<MaintenanceRequestsPage />, MAINTENANCE_READ) },
      // The form of a new request is the pane of the list of the requests (the rule 2a).
      { path: 'requests/new', element: guard(<MaintenanceRequestsPage newRequest />, MAINTENANCE_REQUEST_CREATE) },
      { path: 'requests/:id', element: guard(<MaintenanceRequestsPage />, MAINTENANCE_READ) },
      // REQ-899: the work orders.
      { path: 'orders', element: guard(<MaintenanceOrdersPage />, MAINTENANCE_READ) },
      // The form of a new work order is the pane of the list of the orders (the rule 2a).
      { path: 'orders/new', element: guard(<MaintenanceOrdersPage newOrder />, MAINTENANCE_ORDER_MANAGE) },
      // M-10: the read-only calendar of due work.
      { path: 'calendar', element: guard(<MaintenanceCalendarPage />, MAINTENANCE_READ) },
      // M-9: the next due dates of one equipment card and the move of a date.
      { path: 'plan/:cardId', element: guard(<MaintenancePlanPage />, MAINTENANCE_READ) },
      // M-7 B (REQ-916): the plan of every equipment class and its status actions.
      { path: 'plans', element: guard(<MaintenancePlansPage />, MAINTENANCE_READ) },
      { path: 'orders/:id', element: guard(<MaintenanceOrdersPage />, MAINTENANCE_READ) },
      // M-6: the equipment classes. The record is the pane of the list (the rule 2a), like the orders.
      { path: 'classes', element: guard(<MaintenanceClassesPage />, MAINTENANCE_READ) },
      // The form of a new class is the pane of the list of the classes (the rule 2a). It stands before
      // the record route, so the address of the form is not read as an id of a class.
      { path: 'classes/new', element: guard(<MaintenanceClassesPage newClass />, MAINTENANCE_PLAN_MANAGE) },
      { path: 'classes/:id', element: guard(<MaintenanceClassesPage />, MAINTENANCE_READ) },
      // M-6: the company setting of the module (the combine mode). Read with MaintenanceRead; the write of the
      // setting needs MaintenancePlanManage (the page hides the save for a reader).
      { path: 'settings', element: guard(<MaintenanceSettingsPage />, MAINTENANCE_READ) },
    ],
  },
  // REQ-899: My maintenance orders needs no maintenance permission: it is the task inbox of the signed-in user.
  { path: 'maintenance/my-orders', element: guard(<MyMaintenanceOrdersPage />, TASKS_READ) },
]
