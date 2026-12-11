/** web/src/modules/hr/index.ts — HR slice H1, build row W1 (BP-HR-02). The HR module's ModuleDefinition
 *  (registered in web/src/modules/registry.ts): the Chief HR Officer list of the tenant administrator.
 *
 *  SPA path: admin/hr/officers. Nav labels are English literals (ModuleNavItem.label is a plain string); the
 *  screen itself is en/ru/kk. The permission of the entry is the atom the server guards the two routes of the
 *  list with (`Letflow.Modules.Hr.Router`). `depends_on` is empty on purpose: the SPA module imports no other
 *  module's code (the backend manifest of the module depends on org). The employee and signer screens of the
 *  later rows W2 and W3 come with their own entries. */
import type { ModuleDefinition } from '@/modules/types'
import { HR_OFFICERS_MANAGE } from './hrPermissions'
import { hrRouteObjects } from './hrRoutes'

export const hrModuleDefinition: ModuleDefinition = {
  id: 'hr',
  depends_on: [],
  routeObjects: hrRouteObjects,
  navItems: [{ to: '/admin/hr/officers', label: 'HR officers', permission: HR_OFFICERS_MANAGE }],
}
