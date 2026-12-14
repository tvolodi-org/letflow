/** web/src/modules/hr/index.ts — HR slice H1, build row W1 (BP-HR-02). The HR module's ModuleDefinition
 *  (registered in web/src/modules/registry.ts).
 *
 *  T-4555 (owner D-276 point 1, 14 Dec 2026): the Chief HR Officer list of the tenant administrator is GONE --
 *  the HR access is a role permission now (`Letflow.Api.TenantGrants`), not a parallel list of people. The module
 *  therefore has no screen and no menu entry yet; the employee and signer screens of the later rows W2 and W3 add
 *  their own routes and their own nav item, which the server gates with `:HrAccess`.
 *  `depends_on` is empty on purpose: the SPA module imports no other module's code (the backend manifest of the
 *  module depends on org). */
import type { ModuleDefinition } from '@/modules/types'
import { hrRouteObjects } from './hrRoutes'

export const hrModuleDefinition: ModuleDefinition = {
  id: 'hr',
  depends_on: [],
  routeObjects: hrRouteObjects,
  navItems: [],
}
