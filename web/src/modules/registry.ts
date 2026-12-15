/** web/src/modules/registry.ts — ISS-0844 / REQ-406
 *
 *  The ONE sanctioned importer of module code (0039 D3). Holds ONE list of
 *  registered module definitions and derives both route objects and nav items
 *  from it. Registry wraps each module's routeObjects in a ModuleGuard so
 *  module code itself never imports the guard (0039 D3).
 */
import { createElement } from 'react'
import type { InstalledModule, ModuleDefinition, ModuleImportType, ModuleNavItem, ModuleReportGroup } from './types'
import { examModuleDefinition } from './exam/index'
import { orgModuleDefinition } from './org/index'
import { locationsModuleDefinition } from './locations/index'
import { codesModuleDefinition } from './codes/index'
import { catalogItemsModuleDefinition } from './catalog_items/index'
import { stockModuleDefinition } from './stock/index'
import { assetsModuleDefinition } from './assets/index'
import { maintenanceModuleDefinition } from './maintenance/index'
import { procurementModuleDefinition } from './procurement/index'
import { hrModuleDefinition } from './hr/index'
import { hrRecordPanels } from './hr/recordPanels'
import { ModuleGuard } from '@/components/routing/ModuleGuard'
import type { RecordPanelContribution } from './types'
import type { RouteObject } from 'react-router-dom'

export const REGISTERED_MODULES: ModuleDefinition[] = [
  examModuleDefinition,
  orgModuleDefinition,
  locationsModuleDefinition,
  codesModuleDefinition,
  catalogItemsModuleDefinition,
  stockModuleDefinition,
  assetsModuleDefinition,
  maintenanceModuleDefinition,
  procurementModuleDefinition,
  hrModuleDefinition,
]

/** All registered module RouteObjects wrapped in ModuleGuard, for inclusion
 *  in the static router. Router.tsx spreads this array into the authenticated
 *  route's children. Each entry's guard checks installed_modules at render
 *  time; a module path for an uninstalled tenant renders NotFoundPage. */
export const REGISTERED_MODULE_ROUTE_OBJECTS: RouteObject[] =
  REGISTERED_MODULES.map((mod) => ({
    element: createElement(ModuleGuard, { moduleId: mod.id }),
    children: mod.routeObjects,
  }))

/** The panels that one module contributes to the record of another module (T-4411, the owner rule of
 *  15 Dec 2026). The host screen reads this list and shows a tab per panel whose module is installed
 *  and whose permission the caller holds; it never imports the contributing module itself. */
export const RECORD_PANELS: RecordPanelContribution[] = [...hrRecordPanels]

export function getInstalledModuleDefinitions(
  installedModules: InstalledModule[],
  definitions: ModuleDefinition[] = REGISTERED_MODULES,
): ModuleDefinition[] {
  const installedIds = new Set(installedModules.map((module) => module.module_id))
  return definitions.filter((definition) => installedIds.has(definition.id))
}

export function getInstalledModuleNavItems(
  installedModules: InstalledModule[],
  definitions: ModuleDefinition[] = REGISTERED_MODULES,
): ModuleNavItem[] {
  return getInstalledModuleDefinitions(installedModules, definitions).flatMap((definition) => definition.navItems)
}

/** The import types a user may import: installed types whose module permission `can` holds (the server
 *  refuses the others, e.g. a storekeeper may import only stock_opening_line). Presentation only. */
export function getImportTypesFor(
  installedModules: InstalledModule[],
  can: (permission: string) => boolean,
  definitions: ModuleDefinition[] = REGISTERED_MODULES,
): ModuleImportType[] {
  return getInstalledImportTypes(installedModules, definitions).filter((t) => can(t.permission))
}

/** REQ-675: importable entity types of the installed modules, in REGISTERED_MODULES order and then list order. */
export function getInstalledImportTypes(
  installedModules: InstalledModule[],
  definitions: ModuleDefinition[] = REGISTERED_MODULES,
): ModuleImportType[] {
  return getInstalledModuleDefinitions(installedModules, definitions).flatMap((definition) => definition.importTypes ?? [])
}

/** T-1874: the report group of the installed module that claims `entityType` by prefix, or null (the "Other reports" group). */
export function getReportGroupFor(
  installedModules: InstalledModule[],
  entityType: string,
  definitions: ModuleDefinition[] = REGISTERED_MODULES,
): ModuleReportGroup | null {
  for (const definition of getInstalledModuleDefinitions(installedModules, definitions)) {
    const group = definition.reportGroup
    if (group && entityType.startsWith(group.entityTypePrefix)) return { ...group, moduleId: definition.id }
  }
  return null
}
