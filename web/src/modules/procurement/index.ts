/** web/src/modules/procurement/index.ts — BP-PROCUREMENT-14 and BP-PROCUREMENT-15. The procurement module's
 *  ModuleDefinition (registered in web/src/modules/registry.ts): the read screen of the purchase requests (list, record
 *  in the detail pane) and the form a requester raises one with. SPA paths: admin/procurement/requests,
 *  admin/procurement/requests/:id and admin/procurement/requests/new. No dependency on another module. */
import type { ModuleDefinition } from '@/modules/types'
import { PROCUREMENT_REQUEST_READ } from './procurementPermissions'
import { procurementRouteObjects } from './procurementRoutes'
import { procurementNavLabels } from './procurementNavLabels'

export const procurementModuleDefinition: ModuleDefinition = {
  id: 'procurement',
  depends_on: [],
  routeObjects: procurementRouteObjects,
  navLabels: procurementNavLabels,
  navItems: [{ to: '/admin/procurement/requests', label: 'Purchase requests', permission: PROCUREMENT_REQUEST_READ }],
}
