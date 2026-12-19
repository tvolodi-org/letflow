/** web/src/modules/hr/index.ts — HR slice H1, build rows W1 and W2 (BP-HR-02, BP-HR-03) and HR slice H2, build
 *  row W1 (the order register and the order screens, BP-HR-21 to BP-HR-23) and slice H3, build row B8 (the hirings, BP-HR-31)
 *  and slice H6, build row H6-4 (the month timesheet, BP-PLATFORM-60). The HR module's ModuleDefinition
 *  (registered in web/src/modules/registry.ts): the employee cards of the Chief HR Officer and the order register.
 *
 *  SPA paths: admin/hr/employees (the employee cards) and admin/hr/orders (the order register) and admin/hr/hirings (the hirings)
 *  and hr/timesheets (the month timesheet). Nav labels are
 *  English literals (ModuleNavItem.label is a plain string); the screens themselves are en/ru/kk. The permission of
 *  an entry is the atom the server guards its routes with (`Letflow.Modules.Hr.Router`): `HrAccess` for the
 *  employees, the orders, the hirings and the timesheet.
 *  T-4555 (owner D-276 point 1, 14 Dec 2026): the Chief HR Officer list of the tenant administrator is GONE --
 *  the HR access is a role permission now (`Letflow.Api.TenantGrants`), not a parallel list of people, so the
 *  module has no officers route and no officers nav item. All entries below are gated on the HR access, so a
 *  caller whose ROLE carries it sees all of them and a caller without it sees neither.
 *  `depends_on` is empty on purpose: the SPA module imports no other module's code (the backend manifest of the
 *  module depends on org).
 *
 *  The Company signer (build row W3, BP-HR-04) has no route and no menu entry of its own (owner rule of 15 Dec
 *  2026): it is the tab `Signers` of the legal-entity record of the org module
 *  (`web/src/modules/hr/recordPanels.tsx`), gated on the same HR access. */
import type { ModuleDefinition } from '@/modules/types'
import { HR_ACCESS } from './hrPermissions'
import { hrRouteObjects } from './hrRoutes'
import { hrNavLabels } from './hrNavLabels'
import { hrPermissionLabels, hrPermissionNotes } from './hrPermissionWords'
import { hrPrintForms } from './hrPrintForms'

export const hrModuleDefinition: ModuleDefinition = {
  id: 'hr',
  depends_on: [],
  routeObjects: hrRouteObjects,
  permissionLabels: hrPermissionLabels,
  permissionNotes: hrPermissionNotes,
  printForms: hrPrintForms,
  navLabels: hrNavLabels,
  navItems: [
    { to: '/admin/hr/employees', label: 'Employees (HR)', permission: HR_ACCESS },
    { to: '/admin/hr/orders', label: 'Orders', permission: HR_ACCESS },
    { to: '/admin/hr/series', label: 'Order numbering', permission: HR_ACCESS },
    { to: '/hr/timesheets', label: 'Timesheet', permission: HR_ACCESS },
    { to: '/admin/hr/hirings', label: 'Hirings', permission: HR_ACCESS },
    { to: '/admin/hr/registers/contracts', label: 'Registers (HR)', permission: HR_ACCESS },
  ],
}
