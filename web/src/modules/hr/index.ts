/** web/src/modules/hr/index.ts — HR slice H1, build rows W1 and W3 (BP-HR-02, BP-HR-04) and HR slice H2,
 *  build row W1 (the order register and the order screens). The HR module's ModuleDefinition (registered in
 *  web/src/modules/registry.ts): the Chief HR Officer list of the tenant administrator, the Company signer of
 *  the officer and the order register of the Chief HR Officer.
 *
 *  SPA paths: admin/hr/officers, hr/signers and admin/hr/orders. The label of an entry is the English
 *  fallback (ModuleNavItem.label is a plain string); the shell shows the translated label of the path
 *  (web/src/components/layout/navMessages.ts holds en/ru/kk for every path of this module); the screens
 *  themselves are en/ru/kk. The permission of an entry
 *  is the atom the server guards the routes of the screen with (`Letflow.Modules.Hr.Router`):
 *  `HrOfficersManage` for the officer list, `HrAccess` for the Company signer and for the orders.
 *  `depends_on` is empty on purpose: the SPA module imports no other module's code (the backend manifest of
 *  the module depends on org). The employee screens of the row W2 come with their own entries. */
import type { ModuleDefinition } from '@/modules/types'
import { HR_ACCESS, HR_OFFICERS_MANAGE } from './hrPermissions'
import { hrRouteObjects } from './hrRoutes'

export const hrModuleDefinition: ModuleDefinition = {
  id: 'hr',
  depends_on: [],
  routeObjects: hrRouteObjects,
  navItems: [
    { to: '/admin/hr/officers', label: 'HR officers', permission: HR_OFFICERS_MANAGE },
    { to: '/hr/signers', label: 'Company signer', permission: HR_ACCESS },
    { to: '/admin/hr/orders', label: 'Orders', permission: HR_ACCESS },
  ],
}
