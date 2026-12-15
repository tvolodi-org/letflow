/** web/src/modules/hr/index.ts — HR slice H1, build rows W1 and W2 (BP-HR-02, BP-HR-03) and HR slice H2, build
 *  row W1 (the order register and the order screens, BP-HR-21 to BP-HR-23). The HR module's ModuleDefinition
 *  (registered in web/src/modules/registry.ts): the Chief HR Officer list of the tenant administrator, the
 *  employee cards of the Chief HR Officer, the order register and the month timesheet (slice H6, row H6-4).
 *
 *  SPA paths: admin/hr/officers (the Chief HR Officer list of the tenant administrator), admin/hr/employees (the
 *  employee cards), admin/hr/orders (the order register) and hr/timesheets (the timesheet). Nav labels are English literals (ModuleNavItem.label
 *  is a plain string); the screens themselves are en/ru/kk. The permission of an entry is the atom the server
 *  guards the routes of the screen with (`Letflow.Modules.Hr.Router`): `HrOfficersManage` for the officer list,
 *  `HrAccess` for the employees, the orders and the timesheet. `depends_on` is empty on purpose: the SPA module imports no other
 *  module's code (the backend manifest of the module depends on org). */
import type { ModuleDefinition } from '@/modules/types'
import { HR_ACCESS, HR_OFFICERS_MANAGE } from './hrPermissions'
import { hrRouteObjects } from './hrRoutes'

export const hrModuleDefinition: ModuleDefinition = {
  id: 'hr',
  depends_on: [],
  routeObjects: hrRouteObjects,
  navItems: [
    { to: '/admin/hr/officers', label: 'HR officers', permission: HR_OFFICERS_MANAGE },
    { to: '/admin/hr/employees', label: 'Employees (HR)', permission: HR_ACCESS },
    { to: '/admin/hr/orders', label: 'Orders', permission: HR_ACCESS },
    { to: '/hr/timesheets', label: 'Timesheet', permission: HR_ACCESS },
  ],
}
