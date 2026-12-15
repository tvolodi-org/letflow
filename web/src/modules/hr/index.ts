/** web/src/modules/hr/index.ts — HR slice H1, build row W1 (BP-HR-02), HR slice H2, build row W1 (the order
 *  register and the order screens) and HR slice H3, build row B8 (the hirings list and the hiring screens).
 *  The HR module's ModuleDefinition (registered in web/src/modules/registry.ts).
 *
 *  SPA paths: admin/hr/officers (the Chief HR Officer list of the tenant administrator), admin/hr/orders
 *  (the order register of the Chief HR Officer) and admin/hr/hirings (the hirings list of the Chief HR
 *  Officer). Nav labels are English literals (ModuleNavItem.label is a plain string); the screens themselves
 *  are en/ru/kk. The permission of an entry is the atom the server guards its routes with
 *  (`Letflow.Modules.Hr.Router`): `HrOfficersManage` for the officer list, `HrAccess` for the orders and
 *  the hirings. `depends_on` is empty on purpose: the SPA module imports no other module's code. */
import type { ModuleDefinition } from '@/modules/types'
import { HR_ACCESS, HR_OFFICERS_MANAGE } from './hrPermissions'
import { hrRouteObjects } from './hrRoutes'

export const hrModuleDefinition: ModuleDefinition = {
  id: 'hr',
  depends_on: [],
  routeObjects: hrRouteObjects,
  navItems: [
    { to: '/admin/hr/officers', label: 'HR officers', permission: HR_OFFICERS_MANAGE },
    { to: '/admin/hr/orders', label: 'Orders', permission: HR_ACCESS },
    { to: '/admin/hr/hirings', label: 'Hirings', permission: HR_ACCESS },
  ],
}
