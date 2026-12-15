/** web/src/modules/hr/index.ts — HR slice H1, build rows W1 and W2 (BP-HR-02, BP-HR-03) and HR
 *  slice H2, build row W1 (the order register and the order screens, BP-HR-21 to BP-HR-23). The HR module's
 *  ModuleDefinition (registered in web/src/modules/registry.ts): the Chief HR Officer list of the tenant
 *  administrator, the employee cards of the Chief HR Officer and the order register of the Chief HR Officer.
 *
 *  SPA paths: admin/hr/officers (the Chief HR Officer list of the tenant administrator), admin/hr/employees (the
 *  employee cards) and admin/hr/orders (the order register). The label of an entry is the English fallback
 *  (ModuleNavItem.label is a plain string); the shell shows the translated label of the path
 *  (web/src/components/layout/navMessages.ts holds en/ru/kk for every path of this module); the screens
 *  themselves are en/ru/kk. The permission of an entry is the atom the server guards the routes of the
 *  screen with (`Letflow.Modules.Hr.Router`): `HrOfficersManage` for the officer list, `HrAccess` for the
 *  employees and the orders. `depends_on` is empty on purpose: the SPA module imports no other module's code
 *  (the backend manifest of the module depends on org).
 *
 *  The Company signer (build row W3, BP-HR-04) has NO entry of the menu and no route of its own (owner rule
 *  of 15 Dec 2026): it is a setting of the company, so it is the tab `Signers` of the legal-entity record of
 *  the org module (`web/src/modules/hr/recordPanels.tsx`). */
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
  ],
}
