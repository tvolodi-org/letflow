/** catalog-completeness.test.ts — T-1457
 *
 * Checks every flat en/ru/kk message catalog in the SPA:
 *  1. Every key present in `en` is also present in `ru` and `kk`.
 *  2. No value in any locale is an empty string.
 *
 * A failure names the module and key so the gap is found immediately without
 * reading a diff. Structured catalogs (where TypeScript interfaces enforce
 * key presence at compile time) are also checked for empty string values.
 *
 * Sub-catalogs that are spread into a parent (e.g. countsEn into stockMessages,
 * questionMessages into examMessages) are covered through the merged parent; the
 * individual split exports are also checked separately to catch gaps at their source.
 *
 * T-5243: the catalog files are FOUND, not listed. The glob below walks every
 * `*Messages.ts` file under `src/`, so a new `<area>Messages.ts` file the app imports
 * is checked with no edit in this file; a file the app does not import fails the
 * "imported by the app" check below. The named imports at the top of the file are the
 * per-catalog checks with their own names (the kk-is-not-a-copy-of-ru allowlist is
 * keyed by those names); the glob covers every catalog file for the key-presence and
 * the empty-value rules.
 */
import { integrationMappingsMessages } from '@/i18n/integrationMappingsMessages'
import { describe, it, expect } from 'vitest'
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs'
import path from 'node:path'

import { loginMessages } from '@/i18n/loginMessages'
import { publicPagesMessages } from '@/pages/publicPagesMessages'
import { signupMessages } from '@/i18n/signupMessages'
import { entitiesMessages } from '@/i18n/entitiesMessages'
import { solutionOverridesMessages } from '@/i18n/solutionOverridesMessages'
import { importMessages } from '@/i18n/importMessages'
import { printTemplatesMessages } from '@/pages/admin/printTemplatesMessages'
import { companyConfigMessages } from '@/pages/admin/companyConfigMessages'
import { notificationTemplatesMessages } from '@/pages/admin/notificationTemplatesMessages'
import { usersImportMessages } from '@/pages/admin/usersImport/usersImportMessages'
import { moduleRolloutsMessages } from '@/pages/admin/module-rollouts/moduleRolloutsMessages'
import { problemReportsMessages } from '@/pages/admin/problem-reports/problemReportsMessages'
import { processDiagramMessages } from '@/i18n/processDiagramMessages'
import { auditMessages } from '@/i18n/auditMessages'
import { reportProblemMessages } from '@/components/layout/reportProblemMessages'
import { currenciesMessages } from '@/i18n/currenciesMessages'
import { scheduledJobsMessages } from '@/pages/scheduledJobs/scheduledJobsMessages'
import { approvalRulesMessages } from '@/pages/admin/approval-rules/approvalRulesMessages'
import { approvalRoutesMessages } from '@/pages/admin/approval-routes/approvalRoutesMessages'
import { numberSequencesMessages } from '@/pages/admin/number-sequences/numberSequencesMessages'
import { dictionariesMessages } from '@/pages/admin/dictionaries/dictionariesMessages'
import { dictionaryPickerMessages } from '@/components/ui/dictionaryPickerMessages'
import { refPickerMessages } from '@/components/ui/refPickerMessages'
import { printPreviewMessages } from '@/components/ui/printPreviewMessages'
import { printMessages } from '@/i18n/printMessages'
import { timeCodesMessages } from '@/pages/admin/time-codes/timeCodesMessages'
import { tenantsMessages } from '@/pages/admin/tenants/tenantsMessages'
import { ledgerSettingsMessages } from '@/pages/admin/ledger-settings/ledgerSettingsMessages'
import { officialFormsMessages } from '@/pages/admin/official-forms/officialFormsMessages'
import { assetsMessages } from '@/modules/assets/assetsMessages'
import {
  countsEn as assetCountsEn,
  countsKk as assetCountsKk,
  countsRu as assetCountsRu,
} from '@/modules/assets/counts/assetCountsMessages'
import { sheetEn as assetSheetEn, sheetKk as assetSheetKk, sheetRu as assetSheetRu } from '@/modules/assets/counts/assetCountSheetMessages'
import { resultEn as assetResultEn, resultKk as assetResultKk, resultRu as assetResultRu } from '@/modules/assets/counts/assetCountResultMessages'
import { catalogItemsMessages } from '@/modules/catalog_items/catalogItemsMessages'
import { catalogItemsItemsMessages } from '@/modules/catalog_items/catalogItemsItemsMessages'
import { recordCodesMessages } from '@/components/record-codes/recordCodesMessages'
import { codesMessages } from '@/modules/codes/codesMessages'
import { maintenanceMessages } from '@/modules/maintenance/maintenanceMessages'
import { procurementMessages } from '@/modules/procurement/procurementMessages'
import { hrMessages } from '@/modules/hr/hrMessages'
import { hrCalendarMessages } from '@/modules/hr/hrCalendarMessages'
import { hrContractApproveMessages } from '@/modules/hr/hrContractApproveMessages'
import { hrOrderHistoryMessages } from '@/modules/hr/hrOrderHistoryMessages'
import { hrTransferMessages } from '@/modules/hr/hrTransferMessages'
import { examMessages } from '@/modules/exam/examMessages'
import {
  questionMessagesEn,
  questionMessagesRu,
  questionMessagesKk,
} from '@/modules/exam/questionMessages'
import { locationsMessages } from '@/modules/locations/locationsMessages'
import { orgMessages } from '@/modules/org/orgMessages'
import { stockMessages } from '@/modules/stock/stockMessages'
import {
  helpEn as assetsHelpEn,
  helpRu as assetsHelpRu,
  helpKk as assetsHelpKk,
} from '@/modules/assets/help/assetsHelpMessages'
import {
  helpEn as stockHelpEn,
  helpRu as stockHelpRu,
  helpKk as stockHelpKk,
} from '@/modules/stock/help/stockHelpMessages'
import { helpEn as coreHelpEn, helpRu as coreHelpRu, helpKk as coreHelpKk } from '@/pages/help/coreHelpMessages'
import {
  countsEn,
  countsRu,
  countsKk,
} from '@/modules/stock/counts/countsMessages'
import {
  docEn,
  docRu,
  docKk,
} from '@/modules/stock/documents/documentsMessages'
import {
  formEn,
  formRu,
  formKk,
} from '@/modules/stock/forms/officialFormMessages'
import {
  qcEn,
  qcRu,
  qcKk,
} from '@/modules/stock/quickCount/quickCountMessages'
import {
  wbEn,
  wbRu,
  wbKk,
} from '@/modules/stock/workbook/workbookMessages'
import { lowEn, lowRu, lowKk } from '@/modules/stock/lowStock/lowStockMessages'
import { conclEn, conclRu, conclKk } from '@/modules/stock/conclusions/conclusionMessages'
import { linesMessages } from '@/components/ui/lines/linesMessages'
import {
  documentsEn as assetsDocEn,
  documentsRu as assetsDocRu,
  documentsKk as assetsDocKk,
} from '@/modules/assets/documents/documentsMessages'
import {
  registerEn,
  registerRu,
  registerKk,
} from '@/modules/assets/register/registerMessages'
import {
  cardActionsEn,
  cardActionsRu,
  cardActionsKk,
} from '@/modules/assets/cardActionsMessages'
import {
  settingsEn as assetsSettingsEn,
  settingsRu as assetsSettingsRu,
  settingsKk as assetsSettingsKk,
} from '@/modules/assets/settings/assetsSettingsMessages'
import { formMessages } from '@/components/ui/formMessages'
import { layoutMessages } from '@/components/ui/layout/layoutMessages'
import { installHintMessages } from '@/components/layout/installHintMessages'
import { apiConnectivityMessages } from '@/components/layout/apiConnectivityMessages'
import { navMessages } from '@/components/layout/navMessages'
import { uiMessages } from '@/components/ui/uiMessages'
import { rowMenuMessages } from '@/components/ui/rowMenuMessages'
import { mySettingsMessages } from '@/pages/me/mySettingsMessages'
import { myProblemReportsMessages } from '@/pages/me/myProblemReportsMessages'
import { TASK_MESSAGES } from '@/pages/tasks/taskMessages'
import { startEntryMessages } from '@/pages/start/startEntryMessages'
import { dashboardMessages } from '@/pages/dashboard/dashboardMessages'
import { firstStepsMessages } from '@/pages/dashboard/firstStepsMessages'
import { feedbackMessages } from '@/components/ui/feedbackMessages'
import { usersMessages } from '@/pages/admin/usersMessages'
import { passwordResetMessages } from '@/pages/admin/passwordResetMessages'
import { groupsMessages } from '@/pages/admin/groupsMessages'
import { servicesMessages } from '@/pages/admin/services/servicesMessages'
import { onboardingMessages } from '@/pages/admin/onboarding/onboardingMessages'
import { helpMessages } from '@/components/help/helpMessages'
import { entityListBrowserMessages } from '@/pages/entities/entityListBrowserMessages'
import { solutionPackUpdateMessages } from '@/pages/solution-packs/solutionPackUpdateMessages'
import { appearanceSettingsMessages } from '@/pages/admin/appearanceSettingsMessages'
import { webhooksMessages } from '@/pages/dlq/webhooksMessages'
import { tokensMessages } from '@/pages/admin/tokensMessages'
import { customRoleMessages } from '@/pages/admin/customRolesMessages'
import { signInMessages } from '@/pages/admin/signInMessages'
import { roleGrantMessages, roleGrantPermissionLabels } from '@/pages/admin/roleGrantMessages'
import { companySettingsMessages } from '@/pages/admin/companySettingsMessages'
import { conclusionWarningsMessages } from '@/pages/admin/conclusionWarningsMessages'
import { moduleSettingsMessages } from '@/pages/admin/moduleSettingsMessages'
import { instancesMessages } from '@/pages/instances/instancesMessages'
import { instanceDetailMessages } from '@/pages/instances/instanceDetailMessages'
import { instancePanelsMessages } from '@/components/instances/instancePanelsMessages'
import { releaseCheckMessages } from '@/components/canvas/releaseCheckMessages'
import { definitionsMessages } from '@/pages/definitions/definitionsMessages'
import { REFERENCE_MESSAGES } from '@/lib/references/referenceMessages'
import { notificationMessages } from '@/components/layout/notificationMessages'
import { processBindingsMessages } from '@/components/processBindings/processBindingsMessages'

const LOCALES = ['en', 'ru', 'kk'] as const
type Locale = (typeof LOCALES)[number]

/** Recursively flattens a nested object to `[dotpath, stringValue]` pairs.
 *  Only string leaves are emitted; non-string leaves (numbers, etc.) are skipped. */
function flattenStrings(obj: unknown, prefix = ''): Array<[string, string]> {
  if (typeof obj === 'string') return [[prefix, obj]]
  if (typeof obj !== 'object' || obj === null) return []
  return Object.entries(obj as Record<string, unknown>).flatMap(([k, v]) =>
    flattenStrings(v, prefix ? `${prefix}.${k}` : k),
  )
}

/**
 * Checks a flat `Record<Locale, Record<string, string>>` catalog.
 *  - Every key in `en` is present in `ru` and `kk`.
 *  - No value in any locale is the empty string (after trimming whitespace).
 *
 * On any violation the assertion message names both the module and the key.
 */
function checkFlatCatalog(
  module: string,
  catalog: Record<Locale, Record<string, string>>,
): void {
  const enKeys = Object.keys(catalog.en)
  expect(enKeys.length, `${module}: catalog is empty`).toBeGreaterThan(0)

  for (const key of enKeys) {
    expect(key in catalog.ru, `${module}: key '${key}' missing in ru`).toBe(true)
    expect(key in catalog.kk, `${module}: key '${key}' missing in kk`).toBe(true)
  }

  for (const locale of LOCALES) {
    for (const [key, value] of Object.entries(catalog[locale])) {
      expect(
        value.trim(),
        `${module}: ${locale}.${key} is empty`,
      ).not.toBe('')
    }
  }
}

/**
 * Checks a structured catalog whose value type may be a nested object.
 * TypeScript interfaces enforce key presence at compile time, so only
 * empty-string values are checked here (recursively through the structure).
 */
function checkStructuredCatalog(
  module: string,
  catalog: Record<Locale, unknown>,
): void {
  for (const locale of LOCALES) {
    const pairs = flattenStrings(catalog[locale])
    expect(pairs.length, `${module}: ${locale} catalog is empty`).toBeGreaterThan(0)
    for (const [path, value] of pairs) {
      expect(value.trim(), `${module}: ${locale}.${path} is empty`).not.toBe('')
    }
  }
}

/** Normalises three separate locale exports into a single Record<Locale, Record<string,string>>. */
function fromSplit(
  en: Record<string, string>,
  ru: Record<string, string>,
  kk: Record<string, string>,
): Record<Locale, Record<string, string>> {
  return { en, ru, kk }
}

/** Files named `*Messages.ts` that are not catalogs (REQ-781). */
const NOT_A_CATALOG = [
  { file: 'i18n/useMergedEntitiesMessages.ts', reason: 'a hook, not a catalog' },
  {
    file: 'i18n/designerErrorMessages.ts',
    reason: 'a table of triples merged into processDiagramMessages, which is checked here; own test covers languages',
  },
]

/** Repo-relative (to src/) posix paths of every `*Messages.ts` file outside `__tests__`. */
function findMessageCatalogFiles(dir: string, root = dir): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    if (e.isDirectory()) {
      return e.name === '__tests__' ? [] : findMessageCatalogFiles(path.join(dir, e.name), root)
    }
    return e.name.endsWith('Messages.ts')
      ? [path.relative(root, path.join(dir, e.name)).split(path.sep).join('/')]
      : []
  })
}

/** Files that the given test source neither imports (by full `@/` path) nor exempts. */
function unimportedCatalogs(
  files: string[],
  source: string,
  exempt: Array<{ file: string }>,
): string[] {
  const importLines = source.split('\n').filter((l) => /^\s*(import\b|\}?\s*from\s)/.test(l))
  const text = importLines.join('\n')
  return files.filter(
    (f) => !exempt.some((x) => x.file === f) && !text.includes(`'@/${f.replace(/\.ts$/, '')}'`),
  )
}

// --- T-5243: the catalog files are found, not listed ---

/**
 * Every `*Messages.ts` file under `src/`, found by glob (Vite/vitest).
 *
 * The discovery is the glob, not a hand list of files: a new `<area>Messages.ts` file
 * the app imports is picked up by the checks below with no edit in this file. The keys
 * are the paths Vite gives: `/src/i18n/loginMessages.ts`.
 */
const CATALOG_FILES = import.meta.glob<Record<string, unknown>>('/src/**/*Messages.ts')

/** src-relative posix paths of the catalog files (the shape the helpers above use). */
function globbedCatalogFiles(): string[] {
  return Object.keys(CATALOG_FILES)
    .filter((p) => !p.split('/').includes('__tests__'))
    .map((p) => p.replace(/^\/src\//, ''))
}

/** The app's own source files under `src/` (outside `__tests__`), src-relative posix paths. */
function appSourceFiles(): string[] {
  const root = path.resolve(__dirname, '..')
  const walk = (dir: string): string[] =>
    readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
      if (e.isDirectory()) return e.name === '__tests__' ? [] : walk(path.join(dir, e.name))
      return /\.tsx?$/.test(e.name)
        ? [path.relative(root, path.join(dir, e.name)).split(path.sep).join('/')]
        : []
    })
  return walk(root)
}

/** Resolves an import specifier to the src-relative path of the file it names. */
function resolveImport(spec: string, fromFile: string): string | null {
  const root = path.resolve(__dirname, '..')
  let base: string
  if (spec.startsWith('@/')) base = path.join(root, spec.slice(2))
  else if (spec.startsWith('.')) base = path.resolve(path.dirname(path.join(root, fromFile)), spec)
  else return null // a package of node_modules, not a file of the app
  for (const candidate of [
    base,
    `${base}.ts`,
    `${base}.tsx`,
    path.join(base, 'index.ts'),
    path.join(base, 'index.tsx'),
  ]) {
    if (!candidate.startsWith(root)) continue
    if (existsSync(candidate) && statSync(candidate).isFile()) {
      return path.relative(root, candidate).split(path.sep).join('/')
    }
  }
  return null
}

/**
 * The files the app reaches from its entry point (`src/main.tsx`): the app's own code,
 * outside `__tests__`, and everything it imports, transitively.
 */
function appReachableFiles(): Set<string> {
  const root = path.resolve(__dirname, '..')
  const files = appSourceFiles()
  const reachable = new Set<string>()
  const stack = files.includes('main.tsx') ? ['main.tsx'] : files
  while (stack.length) {
    const file = stack.pop() as string
    if (reachable.has(file)) continue
    reachable.add(file)
    const source = readFileSync(path.join(root, file), 'utf8')
    for (const match of source.matchAll(/(?:from\s*|import\s*\(\s*|import\s+)['"]([^'"]+)['"]/g)) {
      const target = resolveImport(match[1], file)
      if (target && !reachable.has(target)) stack.push(target)
    }
  }
  return reachable
}

/**
 * The catalog files the app does not import. The app's own code reaches them from its
 * entry point; the reachable files are written as a source text of `@/`-paths, the
 * shape `unimportedCatalogs` reads.
 */
function catalogsMissingFromTheApp(files: string[], reachable: Set<string>): string[] {
  const catalogSet = new Set(files)
  const source = [...reachable]
    .filter((f) => catalogSet.has(f))
    .map((f) => `import { catalog } from '@/${f.replace(/\.ts$/, '')}'`)
    .join('\n')
  return unimportedCatalogs(files, source, NOT_A_CATALOG)
}

/**
 * The locale catalogs a catalog module exports: the `{ en, ru, kk }` objects and the
 * `xEn`/`xRu`/`xKk` triples of a split catalog.
 */
function localeCatalogs(mod: Record<string, unknown>): Array<[string, Record<string, unknown>]> {
  const isObject = (value: unknown): boolean => typeof value === 'object' && value !== null
  const found: Array<[string, Record<string, unknown>]> = []
  for (const [name, value] of Object.entries(mod)) {
    if (isObject(value) && !Array.isArray(value)) {
      const record = value as Record<string, unknown>
      if (isObject(record.en) && isObject(record.ru) && isObject(record.kk)) {
        found.push([name, record])
        continue
      }
    }
    if (!name.endsWith('En') || !isObject(value)) continue
    const base = name.slice(0, -'En'.length)
    const ru = mod[`${base}Ru`]
    const kk = mod[`${base}Kk`]
    if (isObject(ru) && isObject(kk)) found.push([base, { en: value, ru, kk }])
  }
  return found
}

/**
 * Checks a locale catalog the glob found: every key of `en` is present in `ru` and
 * `kk`, and no value in any locale is an empty string.
 */
function checkGlobCatalog(file: string, name: string, catalog: Record<string, unknown>): void {
  const label = `${file}:${name}`
  const en = catalog.en as Record<string, unknown>
  const ru = catalog.ru as Record<string, unknown>
  const kk = catalog.kk as Record<string, unknown>
  expect(Object.keys(en).length, `${label}: catalog is empty`).toBeGreaterThan(0)
  for (const key of Object.keys(en)) {
    expect(key in ru, `${label}: key '${key}' missing in ru`).toBe(true)
    expect(key in kk, `${label}: key '${key}' missing in kk`).toBe(true)
  }
  for (const locale of LOCALES) {
    for (const [key, value] of flattenStrings(catalog[locale])) {
      expect(value.trim(), `${label}: ${locale}.${key} is empty`).not.toBe('')
    }
  }
}

/**
 * kk values that equal the ru value on purpose (T-1357): accepted Kazakh loanwords
 * written the same in Cyrillic, or proper nouns. Key = `<catalog>:<dotpath>`, value = reason.
 * Every other kk value that is a copy of ru (and differs from en) is Russian text on a
 * Kazakh screen and fails `kkRussianCopies`. All kk texts here are machine drafts
 * until the owner's native check (docs/assets/i18n-gaps.md).
 */
const KK_SAME_AS_RU_OK: Record<string, string> = {
  'instances:definition': 'loanword, same spelling in Kazakh (a process is called процесс in Kazakh too)',
  // T-5459: the words of the panels of the page of a running process.
  'instancePanels:instances.pins.kind.module':
    'loanword, same spelling in Kazakh (the module is called модуль in Kazakh too)',
  'instancePanels:instances.attachments.file':
    'loanword, same spelling in Kazakh (the file is called файл in Kazakh too)',
  // T-5459: the fact the server's sentence carries, named under the row of the event.
  'instancePanels:instances.timeline.detail.file':
    'loanword, same spelling in Kazakh (the file is called файл in Kazakh too)',
  'instancePanels:instances.timeline.detail.timer':
    'loanword, same spelling in Kazakh (the timer is called таймер in Kazakh too)',
  'instancePanels:instances.timeline.detail.process':
    'loanword, same spelling in Kazakh (a process is called процесс in Kazakh too)',
  // T-5435: the label of the task detail names the process (the word of the list of the running
  // processes, which is bless above): the Kazakh word for a process is the Russian one, written the same.
  'reference:instanceLabel': 'loanword, same spelling in Kazakh (a process is called процесс in Kazakh too)',
  'nav:items./hr/timesheets': 'loanword, same spelling in Kazakh (the timesheet is called табель)',
  'hr:hr.timesheet.eyebrow': 'loanword, same spelling in Kazakh (the timesheet is called табель)',
  'hr:hr.timesheet.title': 'loanword, same spelling in Kazakh (the timesheet is called табель)',
  'hr:hr.timesheet.tab.sheet': 'loanword, same spelling in Kazakh (the timesheet is called табель)',
  'hr:hr.card.group.bank': 'loanword, same spelling in Kazakh (a bank is called банк in Kazakh too)',
  'hr:hr.employees.card.tab': 'loanword, same spelling in Kazakh (the HR card is called карточка in Kazakh too)',
  'hr:hr.sign.field.org_name': 'loanword, same spelling in Kazakh (a company is called компания in Kazakh too)',
  'hr:hr.series.column.letters':
    'loanword, same spelling in Kazakh (a numbering series is called серия in Kazakh too)',
  'hr:hr.series.column.series':
    'loanword, same spelling in Kazakh (a numbering series is called серия in Kazakh too)',
  'hr:hr.series.set.subtitle':
    'loanword, same spelling in Kazakh (a numbering series is called серия in Kazakh too)',
  'reportProblem:factScreen': 'loanword, same spelling in Kazakh',
  'officialForms:officialForms.col.module': 'loanword, same spelling in Kazakh',
  'officialForms:officialForms.place.paragraph': 'loanword, same spelling in Kazakh',
  'reportProblem:addCompany': 'loanword, same spelling in Kazakh',
  'lines:c.lot': 'lot: Kazakh screens already write Партия/Партиялар',
  'assets:assets.cause.reversal':
    'accounting term, used unchanged in Kazakh books and forms',
  'assets:assets.field.currency': 'loanword, same spelling in Kazakh',
  'assets:assets.journal.export': 'loanword, same spelling in Kazakh',
  'assets:assets.journal.operation': 'loanword, same spelling in Kazakh',
  'assets:assets.journal.status.reversal':
    'accounting term, used unchanged in Kazakh books and forms',
  'assets:assets.reg.col.asset': 'loanword, same spelling in Kazakh',
  'assets:assets.reg.filter.asset': 'loanword, same spelling in Kazakh',
  'assets:assets.tabs.photos': 'photo: loanword, the Kazakh screens already write Фото (T-2042)',
  'assets:assets.photos.title': 'photo: loanword, the Kazakh screens already write Фото (T-2042)',
  'assets:assets.photos.unnamed': 'photo: loanword, the Kazakh screens already write Фото (T-2042)',
  'catalog_items:catalog_items.col.item':
    'item: Kazakh screens already write позиция in running text',
  'catalog_items:catalog_items.create.item':
    'item: Kazakh screens already write позиция in running text',
  'catalog_items:catalog_items.edit.item':
    'item: Kazakh screens already write позиция in running text',
  'catalog_items:catalog_items.eyebrow': 'loanword, same spelling in Kazakh',
  'catalog_items:catalog_items.items.cause.reversal':
    'accounting term, used unchanged in Kazakh books and forms',
  'catalog_items:catalog_items.items.eyebrow':
    'loanword, same spelling in Kazakh',
  'catalog_items:catalog_items.items.kind.material':
    'loanword, same spelling in Kazakh',
  'catalog_items:catalog_items.items.listTitle':
    'loanword, same spelling in Kazakh',
  'catalog_items:catalog_items.items.rel.lot':
    'lot: Kazakh screens already write Партия/Партиялар',
  'catalog_items:catalog_items.items.title':
    'loanword, same spelling in Kazakh',
  'catalog_items:catalog_items.items.tracking.lot':
    'lot: Kazakh screens already write Партия/Партиялар',
  'catalog_items:import.type.catalog_item': 'loanword, same spelling in Kazakh',
  'codes:codes.kind.barcode': 'loanword, same spelling in Kazakh',
  'codes:codes.kind.qr': 'loanword, same spelling in Kazakh',
  'codes:codes.target.catalog_item':
    'item: Kazakh screens already write позиция in running text',
  'codes:codes.target.catalog_lot':
    'lot: Kazakh screens already write Партия/Партиялар',
  'entities:entities.field.tag_id': 'loanword, same spelling in Kazakh',
  'entities:entities.reports.aggregate.fn': 'loanword, same spelling in Kazakh',
  'exam:exam.builder.field.mode': 'loanword, same spelling in Kazakh',
  'exam:exam.grading.answer.scoreLabel': 'loanword, same spelling in Kazakh',
  'import:import.steps.file': 'loanword, same spelling in Kazakh',
  'import:import.steps.import': 'loanword, same spelling in Kazakh',
  'usersImport:usersImport.steps.file': 'loanword, same spelling in Kazakh',
  'usersImport:usersImport.steps.import': 'loanword, same spelling in Kazakh',
  'lines:f.lot': 'lot: Kazakh screens already write Партия/Партиялар',
  'locations:locations.common.code': 'loanword, same spelling in Kazakh',
  'locations:locations.common.segment': 'loanword, same spelling in Kazakh',
  'locations:locations.type.quarantine': 'loanword, same spelling in Kazakh',
  'nav:groups.platform': 'loanword, same spelling in Kazakh',
  'nav:items./admin/audit': 'loanword, same spelling in Kazakh',
  'nav:items./admin/catalog/items': 'loanword, same spelling in Kazakh',
  'org:org.common.code': 'loanword, same spelling in Kazakh',
  'processDiagram:processDiagram.details.script': 'loanword, same spelling in Kazakh',
  'processDiagram:processDiagram.type.TIMER': 'loanword, same spelling in Kazakh',
  'processDiagram:processDiagram.edit.notify.channel.file':
    'loanword, same spelling in Kazakh',
  'processDiagram:processDiagram.edit.platform.function':
    'loanword, same spelling in Kazakh',
  'reference:docType.stock_reversal':
    'accounting term, used unchanged in Kazakh books and forms',
  'stock:counts.col.item':
    'item: Kazakh screens already write позиция in running text',
  'stock:counts.col.lot': 'lot: Kazakh screens already write Партия/Партиялар',
  'stock:counts.scan.title': 'loanword, same spelling in Kazakh',
  'stock:counts.surplus.item':
    'item: Kazakh screens already write позиция in running text',
  'stock:counts.surplus.lot':
    'lot: Kazakh screens already write Партия/Партиялар',
  'stock:stock.col.item':
    'item: Kazakh screens already write позиция in running text',
  'stock:stock.col.lot': 'lot: Kazakh screens already write Партия/Партиялар',
  'stock:stock.qc.lot': 'lot: Kazakh screens already write Партия/Партиялар',
  'stock:stock.qc.item': 'item: Kazakh screens already write позиция in running text',
  'stock:stock.qc.result.lot': 'lot: Kazakh screens already write Партия/Партиялар',
  'stock:stock.qc.result.item': 'item: Kazakh screens already write позиция in running text',
  'stock.qc:stock.qc.lot': 'lot: Kazakh screens already write Партия/Партиялар',
  'stock.qc:stock.qc.item': 'item: Казах screens already write позиция in running text',
  'stock.qc:stock.qc.result.lot': 'lot: Kazakh screens already write Партия/Партиялар',
  'stock.qc:stock.qc.result.item': 'item: Kazakh screens already write позиция in running text',
  'stock:stock.concl.docs.col.name': 'файл: loanword, same spelling in Kazakh',
  'stock.concl:stock.concl.docs.col.name': 'файл: loanword, same spelling in Kazakh',
  'stock:stock.wb.col.article': 'артикул: loanword, same spelling in Kazakh',
  'stock:stock.wb.col.file': 'файл: loanword, same spelling in Kazakh',
  'stock:stock.wb.loads.col.file': 'файл: loanword, same spelling in Kazakh',
  'stock.wb:stock.wb.col.article': 'артикул: loanword, same spelling in Kazakh',
  'stock.wb:stock.wb.col.file': 'файл: loanword, same spelling in Kazakh',
  'stock.wb:stock.wb.loads.col.file': 'файл: loanword, same spelling in Kazakh',
  'stock:stock.doc.field.counterparty': 'loanword, same spelling in Kazakh',
  'stock:stock.filter.lot':
    'lot: Kazakh screens already write Партия/Партиялар',
  'stock:stock.filter.sku':
    'item: Kazakh screens already write позиция in running text',
  'stock:stock.journal.reversalOf':
    'accounting term, used unchanged in Kazakh books and forms',
  'stock:stock.journal.status.reversal':
    'accounting term, used unchanged in Kazakh books and forms',
  'stock:stock.movements.export': 'loanword, same spelling in Kazakh',
  'tasks:colItem': 'loanword, same spelling in Kazakh',
  'tasks:colLot': 'lot: Kazakh screens already write Партия/Партиялар',
  'tasks:definition': 'loanword, same spelling in Kazakh',
  'currencies:currencies.col.code': 'loanword, same spelling in Kazakh',
  'dictionaries:dictionaries.col.code': 'loanword, same spelling in Kazakh',
  'dictionaries:dictionaries.field.code': 'loanword, same spelling in Kazakh',
  'maintenance:maintenance.calendar.wd2': 'the Kazakh abbreviation of Сәрсенбі is written the same as the Russian one',
  'maintenance:maintenance.calendar.wd5': 'the Kazakh abbreviation of Сенбі is written the same as the Russian one',
  'maintenance:maintenance.common.dash': 'dash: the same typographic dash in Russian and Kazakh',
  'procurement:procurement.dash': 'dash: the same typographic dash in Russian and Kazakh',
  'tenants:tenants.col.slug': 'loanword, same spelling in Kazakh',
  'tenants:tenants.badge.test': 'the Kazakh word for a test is written the same as the Russian one',
};

/** Lists `<catalog>:<key> = value` for every kk value that is the ru value (not en) and not allowlisted. */
function kkRussianCopies(
  name: string,
  catalog: Record<Locale, unknown>,
  allowed: Record<string, string> = KK_SAME_AS_RU_OK,
): string[] {
  const ru = new Map(flattenStrings(catalog.ru))
  const en = new Map(flattenStrings(catalog.en))
  return flattenStrings(catalog.kk)
    .filter(([key, kk]) => kk === ru.get(key) && kk !== en.get(key))
    .map(([key, kk]) => [`${name}:${key}`, kk])
    .filter(([id]) => !(id in allowed))
    .map(([id, kk]) => `${id} = '${kk}'`)
}

describe('catalog-completeness — T-1457: every en/ru/kk key present and non-empty', () => {
  // --- flat catalogs (Record<Locale, Record<string, string>>) ---

  it('loginMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('login', loginMessages)
  })

  it('publicPagesMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('publicPages', publicPagesMessages)
  })

  it('signupMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('signup', signupMessages)
  })

  it('entitiesMessages (includes solutionOverrides): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('entities', entitiesMessages)
  })

  it('solutionOverridesMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('solutionOverrides', solutionOverridesMessages)
  })

  it('notificationTemplatesMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('notificationTemplates', notificationTemplatesMessages)
  })

  it('printTemplatesMessages: all en keys in ru/kk, no empty values', () => {
    // T-5109: the catalog of the Print templates screen grew a typed interface (the texts of the
    // screen, the editor and the preview), so it is checked as a structured catalog.
    checkStructuredCatalog('printTemplates', printTemplatesMessages)
  })

  it('companyConfigMessages: all en keys in ru/kk, no empty values', () => {
    checkStructuredCatalog('companyConfig', companyConfigMessages)
  })

  it('importMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('import', importMessages)
  })

  it('passwordResetMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('passwordReset', passwordResetMessages)
  })

  it('problemReportsMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('problemReports', problemReportsMessages)
  })

  it('moduleRolloutsMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('moduleRollouts', moduleRolloutsMessages)
  })

  it('usersImportMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('usersImport', usersImportMessages)
  })

  it('auditMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('audit', auditMessages)
  })

  it('reportProblemMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('reportProblem', reportProblemMessages)
  })

  it('currenciesMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('currencies', currenciesMessages)
  })

  it('integrationMappingsMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('integrationMappings', integrationMappingsMessages)
  })

  it('scheduledJobsMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('scheduledJobs', scheduledJobsMessages)
  })

  it('approvalRulesMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('approvalRules', approvalRulesMessages)
  })

  it('approvalRoutesMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('approvalRoutes', approvalRoutesMessages)
  })

  it('ledgerSettingsMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('ledgerSettings', ledgerSettingsMessages)
  })

  it('numberSequencesMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('numberSequences', numberSequencesMessages)
  })

  it('dictionariesMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('dictionaries', dictionariesMessages)
    checkFlatCatalog('dictionaryPicker', dictionaryPickerMessages)
    checkFlatCatalog('printPreview', printPreviewMessages)
  })

  it('printMessages (the shared print catalogue, REQ-943): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('print', printMessages)
  })

  it('timeCodesMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('timeCodes', timeCodesMessages)
  })

  it('tenantsMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('tenants', tenantsMessages)
  })

  it('officialFormsMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('officialForms', officialFormsMessages)
  })

  it('processDiagramMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('processDiagram', processDiagramMessages)
  })

  it('assetsMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('assets', assetsMessages)
  })

  it('assetsSettingsMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('assetsSettings', { en: assetsSettingsEn, ru: assetsSettingsRu, kk: assetsSettingsKk })
  })

  it('assetCountsMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('assetCounts', { en: assetCountsEn, ru: assetCountsRu, kk: assetCountsKk })
  })

  it('assetCountSheetMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('assetCountSheet', { en: assetSheetEn, ru: assetSheetRu, kk: assetSheetKk })
  })

  it('assetCountResultMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('assetCountResult', { en: assetResultEn, ru: assetResultRu, kk: assetResultKk })
  })

  it('catalogItemsMessages (includes catalogItemsItems): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('catalog_items', catalogItemsMessages)
  })

  it('catalogItemsItemsMessages (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog(
      'catalog_items.items',
      catalogItemsItemsMessages as Record<Locale, Record<string, string>>,
    )
  })

  it('codesMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('codes', codesMessages)
    checkFlatCatalog('recordCodes', recordCodesMessages)
  })

  it('maintenanceMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('maintenance', maintenanceMessages)
  })
  it('procurementMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('procurement', procurementMessages)
  })
  it('hrMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('hr', hrMessages)
  })

  it('hrCalendarMessages (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('hr.calendar', hrCalendarMessages)
  })

  it('hrOrderHistoryMessages (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog(
      'hr.orderHistory',
      hrOrderHistoryMessages as Record<Locale, Record<string, string>>,
    )
  })

  it('hrTransferMessages (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog(
      'hr.transfer',
      hrTransferMessages as Record<Locale, Record<string, string>>,
    )
  })

  it('hrContractApproveMessages (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog(
      'hr.contract.approve',
      hrContractApproveMessages as Record<Locale, Record<string, string>>,
    )
  })

  it('examMessages (includes questionMessages): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('exam', examMessages)
  })

  it('questionMessages (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('exam.question', fromSplit(questionMessagesEn, questionMessagesRu, questionMessagesKk))
  })

  it('locationsMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('locations', locationsMessages)
  })

  it('orgMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('org', orgMessages)
  })

  it('stockMessages (includes counts/documents/forms): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('stock', stockMessages)
  })

  it('assets help (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('assets.help', fromSplit(assetsHelpEn, assetsHelpRu, assetsHelpKk))
  })

  it('stock help (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('stock.help', fromSplit(stockHelpEn, stockHelpRu, stockHelpKk))
  })

  it('core help (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('core.help', fromSplit(coreHelpEn, coreHelpRu, coreHelpKk))
  })

  it('countsMessages (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('stock.counts', fromSplit(countsEn, countsRu, countsKk))
  })

  it('documentsMessages (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('stock.documents', fromSplit(docEn, docRu, docKk))
  })

  it('officialFormMessages (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('stock.forms', fromSplit(formEn, formRu, formKk))
  })

  it('quickCountMessages (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('stock.qc', fromSplit(qcEn, qcRu, qcKk))
  })

  it('conclusionMessages (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('stock.concl', fromSplit(conclEn, conclRu, conclKk))
  })
  it('lowStockMessages (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('stock.low', fromSplit(lowEn, lowRu, lowKk))
  })

  it('workbookMessages (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('stock.wb', fromSplit(wbEn, wbRu, wbKk))
  })

  // --- structured catalogs (TypeScript interface guarantees key presence; check empty values) ---

  it('formMessages (structured): no empty values in any locale', () => {
    checkStructuredCatalog('formMessages', formMessages)
  })

  it('layoutMessages (structured): no empty values in any locale', () => {
    checkStructuredCatalog('layoutMessages', layoutMessages)
  })

  it('apiConnectivityMessages (structured): no empty values in any locale', () => {
    checkStructuredCatalog('apiConnectivity', apiConnectivityMessages)
  })

  it('installHintMessages (structured): no empty values in any locale', () => {
    checkStructuredCatalog('installHint', installHintMessages)
  })

  it('notificationMessages (structured): no empty values in any locale', () => {
    checkStructuredCatalog('notifications', notificationMessages)
  })

  it('navMessages (structured): no empty values in any locale', () => {
    checkStructuredCatalog('nav', navMessages)
  })

  it('uiMessages (structured): no empty values in any locale', () => {
    checkStructuredCatalog('ui', uiMessages)
  })

  it('rowMenuMessages (structured): no empty values in any locale', () => {
    checkStructuredCatalog('rowMenu', rowMenuMessages)
  })

  it('mySettingsMessages (structured): no empty values in any locale', () => {
    checkStructuredCatalog('mySettings', mySettingsMessages)
  })

  it('myProblemReportsMessages (structured): no empty values in any locale', () => {
    checkStructuredCatalog('myProblemReports', myProblemReportsMessages)
  })

  it('startEntryMessages (structured, T-3298): no empty values in any locale', () => {
    checkStructuredCatalog('startEntry', startEntryMessages)
  })

  it('dashboardMessages (structured): no empty values in any locale', () => {
    checkStructuredCatalog('dashboard', dashboardMessages)
  })

  it('firstStepsMessages (structured): no empty values in any locale', () => {
    checkStructuredCatalog('firstSteps', firstStepsMessages)
  })

  it.each([
    ['feedback', feedbackMessages],
    ['users', usersMessages],
    ['signIn', signInMessages],
    ['groups', groupsMessages],
    ['services', servicesMessages],
    ['onboarding', onboardingMessages],
    ['help', helpMessages],
    ['entityListBrowser', entityListBrowserMessages],
    ['solutionPackUpdate', solutionPackUpdateMessages],
    ['appearanceSettings', appearanceSettingsMessages],
    ['webhooks', webhooksMessages],
    ['tokens', tokensMessages],
    ['customRoles', customRoleMessages],
    ['roleGrant', roleGrantMessages],
    ['companySettings', companySettingsMessages],
    ['conclusionWarnings', conclusionWarningsMessages],
    ['moduleSettings', moduleSettingsMessages],
    ['instances', instancesMessages],
    ['instanceDetail', instanceDetailMessages],
    ['definitions', definitionsMessages],
  ] as const)('%sMessages (structured, T-1553): no empty values in any locale', (name, catalog) => {
    checkStructuredCatalog(name, catalog)
  })

  it('TASK_MESSAGES (structured): no empty values in any locale', () => {
    checkStructuredCatalog('tasks', TASK_MESSAGES)
  })

  it('REFERENCE_MESSAGES (structured): no empty values in any locale', () => {
    checkStructuredCatalog('reference', REFERENCE_MESSAGES)
  })

  // --- REQ-781: lines editor, asset sub-catalogs, and the left-out-file scan ---

  it('processBindingsMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('processBindings', processBindingsMessages as unknown as Record<Locale, Record<string, string>>)
  })

  it('linesMessages: all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('lines', linesMessages as Record<Locale, Record<string, string>>)
  })

  it('assets documents (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('assets.documents', fromSplit(assetsDocEn, assetsDocRu, assetsDocKk))
  })

  it('assets register (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('assets.register', fromSplit(registerEn, registerRu, registerKk))
  })

  it('assets card actions (sub-catalog): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('assets.cardActions', fromSplit(cardActionsEn, cardActionsRu, cardActionsKk))
  })

  it('roleGrantPermissionLabels (the plain words of the grantable permissions): all en keys in ru/kk, no empty values', () => {
    checkFlatCatalog('roleGrantPermissionLabels', roleGrantPermissionLabels)
  })

  it('kk is not a copy of ru (T-1357): every catalog', () => {
    const flat: Array<[string, Record<Locale, unknown>]> = [
      ['login', loginMessages],
      ['publicPages', publicPagesMessages],
      ['signup', signupMessages],
      ['entities', entitiesMessages],
      ['solutionOverrides', solutionOverridesMessages],
      ['import', importMessages],
      ['printTemplates', printTemplatesMessages],
      ['companyConfig', companyConfigMessages],
      ['usersImport', usersImportMessages],
      ['processDiagram', processDiagramMessages],
      ['audit', auditMessages],
      ['reportProblem', reportProblemMessages],
      ['currencies', currenciesMessages],
      ['dictionaries', dictionariesMessages],
      ['dictionaryPicker', dictionaryPickerMessages],
      ['refPicker', refPickerMessages],
      ['printPreview', printPreviewMessages],
      ['print', printMessages],
      ['integrationMappings', integrationMappingsMessages],
      ['approvalRules', approvalRulesMessages],
      ['approvalRoutes', approvalRoutesMessages],
      ['scheduledJobs', scheduledJobsMessages],
      ['ledgerSettings', ledgerSettingsMessages],
      ['numberSequences', numberSequencesMessages],
      ['officialForms', officialFormsMessages],
      ['assets', assetsMessages],
      ['catalog_items', catalogItemsMessages],
      ['recordCodes', recordCodesMessages],
      ['codes', codesMessages],
      ['maintenance', maintenanceMessages],
      ['procurement', procurementMessages],
      ['hr', hrMessages],
      ['exam', examMessages],
      ['locations', locationsMessages],
      ['org', orgMessages],
      ['stock', stockMessages],
      ['lines', linesMessages as Record<Locale, Record<string, string>>],
      // assets.register and stock.documents are merged into assets and stock above
      ['assets.documents', fromSplit(assetsDocEn, assetsDocRu, assetsDocKk)],
      ['stock.forms', fromSplit(formEn, formRu, formKk)],
      ['stock.qc', fromSplit(qcEn, qcRu, qcKk)],
      ['stock.wb', fromSplit(wbEn, wbRu, wbKk)],
      ['stock.low', fromSplit(lowEn, lowRu, lowKk)],
      ['stock.concl', fromSplit(conclEn, conclRu, conclKk)],
      ['formMessages', formMessages],
      ['layoutMessages', layoutMessages],
      ['nav', navMessages],
      ['ui', uiMessages],
      ['rowMenu', rowMenuMessages],
      ['mySettings', mySettingsMessages],
      ['myProblemReports', myProblemReportsMessages],
      ['tasks', TASK_MESSAGES],
      ['reference', REFERENCE_MESSAGES],
      ['feedback', feedbackMessages],
      ['users', usersMessages],
      ['signIn', signInMessages],
      ['groups', groupsMessages],
      ['services', servicesMessages],
      ['onboarding', onboardingMessages],
      ['help', helpMessages],
        ['entityListBrowser', entityListBrowserMessages],
      ['solutionPackUpdate', solutionPackUpdateMessages],
      ['webhooks', webhooksMessages],
      ['tokens', tokensMessages],
      ['customRoles', customRoleMessages],
      ['roleGrant', roleGrantMessages],
      ['roleGrantPermissionLabels', roleGrantPermissionLabels],
      ['companySettings', companySettingsMessages],
      ['conclusionWarnings', conclusionWarningsMessages],
      ['moduleSettings', moduleSettingsMessages],
      ['instances', instancesMessages],
      ['instanceDetail', instanceDetailMessages],
      ['instancePanels', instancePanelsMessages],
      ['releaseCheck', releaseCheckMessages],
      ['definitions', definitionsMessages],
      ['startEntry', startEntryMessages],
      ['tenants', tenantsMessages],
    ]
    const copies = flat.flatMap(([name, cat]) => kkRussianCopies(name, cat))
    expect(
      copies,
      'kk is a copy of ru: write Kazakh or allowlist with a reason',
    ).toEqual([])

    // T-5364: an allowlist entry names a key the catalogue holds with that copy; a stale one
    // would silently allow the next Russian copy written under its name.
    const real = new Set(
      flat.flatMap(([name, cat]) => kkRussianCopies(name, cat, {}))
        .map((line) => line.slice(0, line.indexOf(' = '))),
    )
    const stale = Object.keys(KK_SAME_AS_RU_OK).filter(
      (id) => id.startsWith('hr:') && !real.has(id),
    )
    expect(stale, 'allowlisted keys that are no copy').toEqual([])
  })

  it('kkRussianCopies flags a Russian copy (seeded fixture)', () => {
    const bad = { en: { a: 'Lot' }, ru: { a: 'Партия' }, kk: { a: 'Партия' } }
    expect(kkRussianCopies('fx', bad)).toEqual(["fx:a = 'Партия'"])
    expect(kkRussianCopies('fx', { ...bad, kk: { a: 'Топтама' } })).toEqual([])
  })

  it('every *Messages.ts catalog file is imported by the app (T-5243)', () => {
    const files = globbedCatalogFiles()
    expect(files).toContain('components/ui/lines/linesMessages.ts')
    const missing = catalogsMissingFromTheApp(files, appReachableFiles())
    expect(
      missing,
      `catalog files the app does not import: ${missing.join(', ')}`,
    ).toEqual([])
  })

  it('every *Messages.ts catalog file: en keys present in ru/kk, no empty values (T-5243)', async () => {
    for (const file of globbedCatalogFiles()) {
      if (NOT_A_CATALOG.some((x) => x.file === file)) continue
      const mod = await CATALOG_FILES[`/src/${file}`]()
      for (const [name, catalog] of localeCatalogs(mod)) {
        checkGlobCatalog(file, name, catalog)
      }
    }
  })

  it('the glob finds the same catalog files as the walk of the tree (T-5243)', () => {
    expect(globbedCatalogFiles().sort()).toEqual(
      findMessageCatalogFiles(path.resolve(__dirname, '..')).sort(),
    )
  })

  it('catalogsMissingFromTheApp flags a file no app file reaches (seeded fixture)', () => {
    const files = ['i18n/loginMessages.ts', 'i18n/orphanMessages.ts']
    const reachable = new Set(['i18n/loginMessages.ts'])
    expect(catalogsMissingFromTheApp(files, reachable)).toEqual(['i18n/orphanMessages.ts'])
  })

  it('unimportedCatalogs flags a left-out file (seeded fixture)', () => {
    const source = "import { x } from '@/modules/assets/assetsMessages'\n"
    const files = [
      'components/ui/lines/linesMessages.ts',
      'modules/assets/assetsMessages.ts',
      'i18n/useMergedEntitiesMessages.ts',
    ]
    expect(unimportedCatalogs(files, source, NOT_A_CATALOG)).toEqual([
      'components/ui/lines/linesMessages.ts',
    ])
  })
})
