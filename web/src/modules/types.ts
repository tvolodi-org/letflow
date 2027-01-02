import type { ComponentType } from 'react'
import type { RouteObject } from 'react-router-dom'
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface InstalledModule {
  module_id: string
  version: string
}

export interface ModuleNavItem {
  to: string
  label: string
  /** A permission atom the server reports in /me/access. A plain string: module permissions are
   *  not in the core permission set. */
  permission: string
  platformOnly?: boolean
}

/** An entity type the module can import from an Excel file (REQ-675); the label per locale comes from
 *  the module's own message file. Core code lists these without naming a module (0039 D3). */
export interface ModuleImportType {
  entityType: string
  /** The module permission the server needs for this type besides EntitiesRecordsImport (a plain string,
   *  like ModuleNavItem.permission). The menu and the type picker show the type only to a holder. */
  permission: string
  labels: Record<'en' | 'ru' | 'kk', string>
}

export type ModuleReportGroup = NonNullable<ModuleDefinition['reportGroup']> & { moduleId: string }

/** Words per UI language, keyed by an id the field names (a route, a permission atom). */
export type ModuleWords = Record<UiLocale, Record<string, string>>

/** A shipped print form of a module (a folder of `priv/print_forms`), as the Official forms screen lists it. */
export interface ModulePrintForm {
  id: string
  /** The short code and the name of the form on the screen, per UI language. */
  code: Record<UiLocale, string>
  name: Record<UiLocale, string>
  /** The platform prints the form itself (a grid whose columns are data): the screen offers no company template. */
  platformRendered?: boolean
}

/** The print forms of a module: one group of rows on the Official forms screen. */
export interface ModulePrintForms {
  /** Place of the module's group on the screen, lowest first. */
  order: number
  /** The word for the module in the Module column, per UI language. */
  label: Record<UiLocale, string>
  forms: readonly ModulePrintForm[]
}

/** A module's static definition. Each module's `web/src/modules/<id>/index.ts`
 *  exports exactly one of these. `registry.ts` is the only file that imports
 *  module code (0039 D3); it wraps `routeObjects` in a `ModuleGuard` when
 *  building the router's module route list. */
export interface ModuleDefinition {
  id: string
  depends_on?: string[]
  /** Plain route objects — no guard wrapper. Registry wraps them. */
  routeObjects: RouteObject[]
  /** The words of the module's menu items in en, ru and kk, keyed by the route (`to`). Core code merges them
   *  into the menu's catalogue (`navMessages`); an entry with no word keeps its own English label. */
  navLabels?: ModuleWords
  /** The route a bell row of one of the module's kinds opens, keyed by the kind (T-5755). The core bell names
   *  no module, so the module declares its own route here and the core merges the map into the bell. A route
   *  may hold the token `{ref}`: the bell replaces it with the reference of the row (T-5756). */
  notificationLinks?: Record<string, string>
  /** The plain-word names of the module's permissions a company may give to a role (the groups page), keyed by atom. */
  permissionLabels?: ModuleWords
  /** The plain line under the box of a permission on the groups page, keyed by atom. */
  permissionNotes?: ModuleWords
  /** The module's official print forms (the Official forms admin screen). */
  printForms?: ModulePrintForms
  /** Importable entity types, parents first (REQ-675). */
  importTypes?: ModuleImportType[]
  /** T-1874: the Reports page groups saved reports by module; saved views carry no module field, so the module
   *  claims every entity type whose name starts with `entityTypePrefix` (the backend prefixes a module's types). */
  reportGroup?: { entityTypePrefix: string; labels: Record<'en' | 'ru' | 'kk', string> }
}

/** A panel that one module contributes to the record of another module (T-4411, the owner rule of
 *  15 Dec 2026: the Company signer is a SETTING of the legal company, so its dated table is a tab of
 *  the legal-entity record and not a screen of its own).
 *
 *  `registry.ts` holds the list of them: it is the only file that imports module code (0039 D3), so
 *  the host module (org) reads the registry and never the panel of the contributing module (hr). */
export interface RecordPanelContribution {
  /** The module that contributes the panel: the tab shows only when that module is installed. */
  moduleId: string
  /** The type of the host record (`org_legal_entity`). */
  hostType: string
  /** The id of the tab in the strip of the host screen. */
  tabId: string
  /** The permission the caller must hold: the tab shows only to a holder. */
  permission: string
  /** The word of the tab, per language: the contributing module owns it (its own catalogue). */
  label: (locale: UiLocale) => string
  /** The panel itself. It brings its own message catalogue with it. */
  panel: ComponentType<{ recordId: string }>
}
