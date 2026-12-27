/** web/src/modules/org/index.ts — GH 3609 / REQ-669
 *
 *  The org module's ModuleDefinition (registered in web/src/modules/registry.ts). Screens of the
 *  organisation structure: legal companies, sites, department tree, positions and employees (REQ-670).
 *
 *  SPA paths: admin/org/legal-entities, admin/org/sites, admin/org/units, admin/org/positions, admin/org/employees.
 *  The module declares no menu entry in the web (T-4711): its entries are the `:menu` of its manifest, answered by `GET /api/v1/me/menu`; the screens are en/ru/kk.
 */
import type { ModuleDefinition } from '@/modules/types'
import { orgMessages } from './orgMessages'
import { orgRouteObjects } from './orgRoutes'
import { ORG_EMPLOYEES_WRITE, ORG_STRUCTURE_WRITE } from './orgPermissions'
import { orgNavLabels } from './orgNavLabels'

function importLabels(entityType: string) {
  const id = `import.type.${entityType}`
  return { en: orgMessages.en[id], ru: orgMessages.ru[id], kk: orgMessages.kk[id] }
}

export const orgModuleDefinition: ModuleDefinition = {
  id: 'org',
  depends_on: [],
  routeObjects: orgRouteObjects,
  importTypes: [
    { entityType: 'org_unit', labels: importLabels('org_unit'), permission: ORG_STRUCTURE_WRITE },
    { entityType: 'org_position', labels: importLabels('org_position'), permission: ORG_EMPLOYEES_WRITE },
    { entityType: 'org_employee', labels: importLabels('org_employee'), permission: ORG_EMPLOYEES_WRITE },
  ],
  navLabels: orgNavLabels,
}
