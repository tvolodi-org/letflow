/** web/src/modules/registry.ts — ISS-0844 / REQ-406
 *
 *  The ONE sanctioned importer of module code (0039 D3). Holds ONE list of
 *  registered module definitions and derives both route objects and nav items
 *  from it. Registry wraps each module's routeObjects in a ModuleGuard so
 *  module code itself never imports the guard (0039 D3).
 */
import { createElement } from 'react'
import type { InstalledModule, ModuleDefinition, ModuleImportType, ModulePrintForms, ModuleReportGroup, ModuleWords } from './types'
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
import { mesCoreModuleDefinition } from './mes_core/index'
import { hrRecordPanels } from './hr/recordPanels'
import HrOpenProcessesPanel from './hr/hrOpenProcessesPanel'
import { HR_ACCESS } from './hr/hrPermissions'
import { ModuleGuard } from '@/components/routing/ModuleGuard'
import { RecordPanelsProvider } from '@/components/routing/RecordPanelsProvider'
import type { RecordPanelContribution } from './types'
import type { RouteObject } from 'react-router-dom'
import type { ComponentType } from 'react'

/** A panel a module puts on the home page of the tenant (BP-HR-73): it shows when the module is installed and
 *  the caller holds `permission`. The page imports the list through the registry, never the module. */
export interface HomePanelContribution {
  moduleId: string
  permission: string
  panel: ComponentType
}

export const HOME_PANELS: HomePanelContribution[] = [
  { moduleId: 'hr', permission: HR_ACCESS, panel: HrOpenProcessesPanel },
]

export function getHomePanels(
  installedModules: InstalledModule[],
  can: (permission: string) => boolean,
  panels: HomePanelContribution[] = HOME_PANELS,
): HomePanelContribution[] {
  const installedIds = new Set(installedModules.map((module) => module.module_id))
  return panels.filter((p) => installedIds.has(p.moduleId) && can(p.permission))
}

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
  mesCoreModuleDefinition,
]

/** The panels that one module contributes to the record of another module (T-4411, the owner rule of
 *  15 Dec 2026). The Company signer is a SETTING of the company, so its dated table is the tab `Signers`
 *  of the legal-entity record and not a screen of its own.
 *
 *  The list travels to the screens through the provider below, NOT through an import: the registry imports
 *  every module, so a module that imports the registry back closes a cycle and the registry's own body
 *  then reads a module definition that is not built yet (every module route answers "no route matched").
 *  A module reads the list with `useRecordPanels()` (`@/components/routing/RecordPanelsProvider`) and
 *  never imports the contributing module: the org module shows a tab of the HR panel without importing a
 *  line of the HR module. */
export const RECORD_PANELS: RecordPanelContribution[] = [...hrRecordPanels]

/** All registered module RouteObjects wrapped in ModuleGuard, for inclusion
 *  in the static router. Router.tsx spreads this array into the authenticated
 *  route's children. Each entry's guard checks installed_modules at render
 *  time; a module path for an uninstalled tenant renders NotFoundPage.
 *  The provider of the panels of a record (T-4411) sits around the guard, so the screens of every module
 *  can show the tabs that other modules contribute to their records. */
export const REGISTERED_MODULE_ROUTE_OBJECTS: RouteObject[] =
  REGISTERED_MODULES.map((mod) => ({
    element: createElement(RecordPanelsProvider, {
      panels: RECORD_PANELS,
      children: createElement(ModuleGuard, { moduleId: mod.id }),
    }),
    children: mod.routeObjects,
  }))

/** The links the bell rows of the module kinds open, merged from the modules that declare them (T-5755).
 *  A core screen names no module: the module declares the route of its own kind and the core reads the
 *  merged map. */
export const MODULE_NOTIFICATION_LINKS: Record<string, string> = Object.fromEntries(
  REGISTERED_MODULES.flatMap((definition) => Object.entries(definition.notificationLinks ?? {})),
)

/** One catalogue per UI language from the words the modules declare under `field` (menu words, permission words).
 *  Core screens read module words through this and never name a module. */
export function mergeModuleWords(
  definitions: readonly ModuleDefinition[],
  field: 'navLabels' | 'permissionLabels' | 'permissionNotes',
): ModuleWords {
  const merged: ModuleWords = { en: {}, ru: {}, kk: {} }
  for (const definition of definitions) {
    const words = definition[field]
    if (!words) continue
    for (const locale of ['en', 'ru', 'kk'] as const) Object.assign(merged[locale], words[locale])
  }
  return merged
}

/** The modules that ship official print forms, in the order of their groups on the Official forms screen. */
export function getModulesWithPrintForms(
  definitions: readonly ModuleDefinition[] = REGISTERED_MODULES,
): (ModuleDefinition & { printForms: ModulePrintForms })[] {
  return definitions
    .filter((d): d is ModuleDefinition & { printForms: ModulePrintForms } => d.printForms != null)
    .sort((a, b) => a.printForms.order - b.printForms.order)
}

export function getInstalledModuleDefinitions(
  installedModules: InstalledModule[],
  definitions: ModuleDefinition[] = REGISTERED_MODULES,
): ModuleDefinition[] {
  const installedIds = new Set(installedModules.map((module) => module.module_id))
  return definitions.filter((definition) => installedIds.has(definition.id))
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
