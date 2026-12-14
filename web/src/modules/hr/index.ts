/** web/src/modules/hr/index.ts — HR slice H2, build row W1 (the order register and the order screens). The HR
 *  module's ModuleDefinition (registered in web/src/modules/registry.ts).
 *
 *  SPA path: admin/hr/orders (the order register of the Chief HR Officer). Nav labels are English literals
 *  (ModuleNavItem.label is a plain string); the screens themselves are en/ru/kk. The permission of an entry is
 *  the atom the server guards its routes with (`Letflow.Modules.Hr.Router`): `HrAccess` for the orders.
 *  T-4555 (owner D-276 point 1, 14 Dec 2026): the Chief HR Officer list of the tenant administrator is GONE --
 *  the HR access is a role permission now (`Letflow.Api.TenantGrants`), not a parallel list of people, so the
 *  module has no officers route and no officers nav item.
 *  `depends_on` is empty on purpose: the SPA module imports no other module's code (the backend manifest of the
 *  module depends on org). */
import type { ModuleDefinition } from '@/modules/types'
import { HR_ACCESS } from './hrPermissions'
import { hrRouteObjects } from './hrRoutes'

export const hrModuleDefinition: ModuleDefinition = {
  id: 'hr',
  depends_on: [],
  routeObjects: hrRouteObjects,
  navItems: [{ to: '/admin/hr/orders', label: 'Orders', permission: HR_ACCESS }],
}
