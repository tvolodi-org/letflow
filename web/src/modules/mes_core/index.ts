/** web/src/modules/mes_core/index.ts — the ModuleDefinition of the MES module (T-5077, REQ-934 part 1,
 *  BP-MES-19): the module ships the print form of the batch report (the printable document of the
 *  executed batch record), so the Official forms screen lists it as the group `MES`.
 *
 *  The module has no screen of its own yet (the web screens of the MES plan are separate tasks), so
 *  it declares `routeObjects: []` and no menu words: its entries are the `:menu` of its manifest
 *  (`lib/letflow/modules/mes_core/mes_core.ex`), answered by `GET /api/v1/me/menu`.
 *  `depends_on` is empty on purpose: the SPA module imports no other module's code (the backend
 *  manifest of the module depends on org, stock, catalog_items and locations). */
import type { ModuleDefinition } from '@/modules/types'
import { mesCorePrintForms } from './mesCorePrintForms'

export const mesCoreModuleDefinition: ModuleDefinition = {
  id: 'mes_core',
  depends_on: [],
  routeObjects: [],
  printForms: mesCorePrintForms,
}
