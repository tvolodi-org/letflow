/** web/src/modules/hr/index.ts — HR slice H1, build row W1 (BP-HR-02) and HR slice H6, row H6-4
 *  (BP-PLATFORM-60). The HR module's ModuleDefinition (registered in web/src/modules/registry.ts): the
 *  Chief HR Officer list of the tenant administrator and the month timesheet of the officer.
 *
 *  SPA paths: admin/hr/officers (the tenant administrator) and hr/timesheets (the officer). Nav labels
 *  are English literals (ModuleNavItem.label is a plain string); the screens themselves are en/ru/kk.
 *  The permission of the entry is the atom the server guards the routes of the screen with
 *  (`Letflow.Modules.Hr.Router`): `HrOfficersManage` for the list, the core atom `HrAccess` for the
 *  timesheet — no built-in role holds it, so the entry shows only to an officer the tenant
 *  administrator granted it to (D-276). `depends_on` is empty on purpose: the SPA module imports no
 *  other module's code (the backend manifest of the module depends on org). */
import type { ModuleDefinition } from '@/modules/types'
import { HR_OFFICERS_MANAGE, HR_TIMESHEET_ACCESS } from './hrPermissions'
import { hrRouteObjects } from './hrRoutes'

export const hrModuleDefinition: ModuleDefinition = {
  id: 'hr',
  depends_on: [],
  routeObjects: hrRouteObjects,
  navItems: [
    { to: '/admin/hr/officers', label: 'HR officers', permission: HR_OFFICERS_MANAGE },
    { to: '/hr/timesheets', label: 'Timesheet', permission: HR_TIMESHEET_ACCESS },
  ],
}
