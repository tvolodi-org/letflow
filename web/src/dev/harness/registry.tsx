/** Fixtures registry (task S0d). Every screen task adds one entry here: its name, the fake API routes it reads
 *  and a render function. Keep fixtures to plain data; no secrets, no real tenant names. */
import { firstStepsScreens } from './fixtures/firstSteps'
import { useEffect } from 'react'
import { documentPanelLayoutScreens } from './fixtures/documentPanelLayouts'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import { ToastContainer } from '@/components/ui/Toast'
import LotsPage from '@/modules/catalog_items/LotsPage'
import VerifyCertificatePage from '@/pages/VerifyCertificatePage'
// The harness renders a module's screen directly (it needs the screen's `initial` preset, which the route does
// not carry); the module boundary rule is about modules importing each other, not about this dev-only file.
import CodesPage, { type CodesInitial } from '@/modules/codes/CodesPage'
import { topbarLanguage } from './topbarFixtures'
import { roleLabelsScreens } from './roleLabelsFixtures'
import { roleGrantScreens } from './roleGrantFixtures'
import { customRoleScreens } from './customRoleFixtures'
import { hrNavScreens } from './fixtures/hrNav'
import { groupsT1610Screens } from './fixtures/groupsT1610'
import { webhooksScreens } from './fixtures/webhooks'
import { shellFooterRoleScreens } from './fixtures/shellFooterRole'
import { stockEmptyPickersScreens } from './fixtures/stockEmptyPickers'
import { catalogItemsScreens } from './fixtures/catalogItems'
import { recordCodesScreens } from './fixtures/recordCodes'
import { truncatedListScreens } from './fixtures/truncatedLists'
import { stockWorkbookScreens } from './fixtures/stockWorkbook'
import { stockNegativeBalanceScreens } from './fixtures/stockNegativeBalance'
import { stockVoicePanelScreens, stockVoicePostScreens } from './fixtures/stockVoicePanel'
import { stockPickerScreens, stockPickerFormScreens, stockPickerGridScreens } from './fixtures/stockPicker'
import { quickCountScreens } from './fixtures/quickCountScreens'
import { quickCountDocumentScreens } from './fixtures/quickCountDocumentScreens'
import { workbookImportScreens } from './fixtures/workbookImportScreens'
import { lowStockScreens } from './fixtures/lowStockScreens'
import { conclusionScreens } from './fixtures/conclusionScreens'
import { tokensT2187Screens } from './fixtures/tokensT2187'
import { companyNotFoundScreens } from './fixtures/companyNotFound'
import { locationsScreens, locationsDataRoutes } from './fixtures/locations'
import { listDetailSaveScreens } from './fixtures/listDetailSave'
import { moduleRolloutsScreens } from './fixtures/moduleRollouts'
import { usersImportScreens } from './fixtures/usersImport'
import { userResetScreens } from './fixtures/userReset'
import { userSignInScreens } from './fixtures/userSignIn'
import { usersT5432Screens } from './fixtures/usersT5432'
import { tokensT5433Screens } from './fixtures/tokensT5433'
import { notificationTemplatesT5433Screens } from './fixtures/notificationTemplatesT5433'
import { notificationBellScreens } from './fixtures/notificationBell'
import { emptyErrorStates } from './fixtures/emptyErrorStates'
import { reportsIndexScreens } from './fixtures/reportsIndex'
import { definitionNameScreens } from './fixtures/definitionNames'
import { definitionNameAdminScreens } from './fixtures/definitionNamesAdmin'
import { codesLabelScreens } from './fixtures/codesLabels'
import { codesPagedScreens } from './fixtures/codesPaged'
import { docLayoutScreens } from './fixtures/docLayouts'
import { companySettingsScreens } from './fixtures/companySettings'
import { platformCallPickerScreens } from './fixtures/platformCallPicker'
import { notifyStepPickerScreens } from './fixtures/notifyStepPicker'
import { registerTenantDesignerScreens } from './fixtures/registerTenantDesigner'
import { registerTenantPageScreens } from './fixtures/registerTenantPage'
import { platformOperatorScreens } from './fixtures/platformOperatorScreens'
import { platformOperatorScreens2 } from './fixtures/platformOperatorScreens2'
import { stockInspectionScreens } from './fixtures/stockInspection'
import { registerTenantEntryScreens } from './fixtures/registerTenantEntry'
import { editTenantPageScreens } from './fixtures/editTenantPage'
import { tenantsFirstAdminScreens } from './fixtures/tenantsFirstAdmin'
import { refPickerScreens } from './fixtures/refPicker'
import { layoutBaseScreens } from './fixtures/layoutBase'
import { officialFormsScreens } from './fixtures/officialForms'
import { hrScreens } from './fixtures/hr'
import { stockSheetZ7Screens } from './fixtures/stockSheetZ7'
import { printMenuT2020Screens } from './fixtures/printMenuT2020'
import { printPreviewScreens } from './fixtures/printPreview'
import { printWordOnlyScreens } from './fixtures/printWordOnly'
import { printPdfConverterScreens } from './fixtures/printPdfConverter'
import { stockBalancesPickerScreens } from './fixtures/stockBalancesPicker'
import { docsShellT2020Screens } from './fixtures/docsShellT2020'
import { assetsScreens } from './fixtures/assets'
import { moduleNotInstalledScreens } from './fixtures/moduleNotInstalled'
import { stockR7Screens } from './fixtures/stockR7'
import { envBannerScreens } from './fixtures/envBanner'
import { installHintScreens } from './fixtures/installHint'
import { homePageScreens } from './fixtures/homePage'
import { reportProblemScreens } from './fixtures/reportProblem'
import { sessionNoticeScreens } from './fixtures/sessionNotice'
import { leftoversR15Screens, leftoversR15ShellScreens } from './fixtures/leftoversR15'
import { assetsDocumentsScreens } from './fixtures/assetsDocuments'
import { assetsIssueRefusedScreens } from './fixtures/assetsDocumentsIssueRefused'
import { assetsCardActionsScreens } from './fixtures/assetsCardActions'
import { maintenanceScreens } from './fixtures/maintenance'
import { maintenanceOrdersScreens } from './fixtures/maintenanceOrders'
import { maintenancePlanScreens } from './fixtures/maintenancePlan'
import { maintenanceCalendarScreens } from './fixtures/maintenanceCalendar'
import { maintenanceClassesScreens } from './fixtures/maintenanceClasses'
import { maintenancePlansScreens } from './fixtures/maintenancePlans'
import { maintenanceSettingsScreens } from './fixtures/maintenanceSettings'
import { procurementScreens } from './fixtures/procurement'
import { assetsKindChangeScreens } from './fixtures/assetsDocumentsKindChange'
import { assetsOpeningScreens } from './fixtures/assetsDocumentsOpening'
import { assetsPrintButtonsScreens } from './fixtures/assetsPrintButtons'
import { assetsCountsScreens } from './fixtures/assetsCounts'
import { responsibleProposalScreens } from './fixtures/responsibleProposal'
import { stockScreens } from './fixtures/stock'
import { fourEyesTaskScreens } from './fixtures/fourEyesTask'
import { taskCompletedFormScreens } from './fixtures/taskCompletedForm'
import { stockBalanceHistoryScreens } from './fixtures/stockBalanceHistory'
import { stockBusyScreens } from './fixtures/stockBusy'
import { voiceModeScreens } from './fixtures/voiceModes'
import { fieldMicScreens } from './fixtures/fieldMics'
import { companyConfigScreens } from './fixtures/companyConfig'
import { assetsSettingsScreens } from './fixtures/assetsSettings'
import { examAssignmentsScreens } from './fixtures/examAssignments'
import { scheduledJobsScreens } from './fixtures/scheduledJobs'
import { stockBalancesLayoutScreens } from './fixtures/stockBalancesLayout'
import { stockBalancesShellScreens } from './fixtures/stockBalancesShell'
import { sideMenuDataScreens } from './fixtures/sideMenuData'
import { stockJournalScreens } from './fixtures/stockJournal'
import { stockJournalLayoutScreens } from './fixtures/stockJournalLayout'
import { stockDocumentsScreens } from './fixtures/stockDocuments'
import { stockDocumentsEditScreens } from './fixtures/stockDocumentsEdit'
import { stockDocumentsKeyReuseScreens } from './fixtures/stockDocumentsKeyReuse'
import { linesEditorScreens } from './fixtures/linesEditor'
import { stockDocumentsLayoutScreens } from './fixtures/stockDocumentsLayout'
import { stockPrintButtonsScreens } from './fixtures/stockPrintButtons'
import { stockTwoSidesScreens } from './fixtures/stockTwoSides'
import { stockOpeningScreens } from './fixtures/stockOpening'
import { stockCountScreens } from './fixtures/stockCounts'
import { stockCountDiffScreens } from './fixtures/stockCountsDiff'
import { helpScreens } from './fixtures/helpScreens'
import { stockCountPostingScreens } from './fixtures/stockCountsPosting'
import { queryStatesScreens } from './fixtures/queryStates'
import { metricsScreens } from './fixtures/metrics'
import { auditLogScreens } from './fixtures/auditLog'
import { taskInboxScreens } from './fixtures/taskInbox'
import { taskInboxAssetsScreens } from './fixtures/taskInboxAssets'
import { taskInboxHandoverScreens } from './fixtures/taskInboxHandover'
import { taskUpgradeScreens } from './fixtures/taskUpgrade'
import { taskRefusalScreens } from './fixtures/taskRefusals'
import { instancesBoardScreens } from './fixtures/instancesBoard'
import { processDiagramScreens } from './fixtures/processDiagram'
import { processDesignerEditScreens } from './fixtures/processDesignerEdit'
import { diagramEditorFixScreens } from './fixtures/diagramEditorFix'
import { processDiscoveryScreens } from './fixtures/processDiscovery'
import { tenantSwitchScreens } from './fixtures/tenantSwitch'
import { nodeDescriptionScreens } from './fixtures/nodeDescriptions'
import { processDesignerVersionsScreens } from './fixtures/processDesignerVersions'
import { definitionListScreens } from './fixtures/definitionList'
import { definitionListFilterScreens } from './fixtures/definitionListFilter'
import { instanceReplayScreens } from './fixtures/instanceReplay'
import { instanceDetailScreens } from './fixtures/instanceDetail'
import { dateFieldScreens } from './fixtures/dateFields'
import { helpComponentScreens } from './fixtures/helpComponents'
import { examBuilderScreens } from './fixtures/examBuilder'
import { waitingSinceScreens } from './fixtures/waitingSince'
import { orgEmployees, orgEmployeesNoMatch, orgEmployeesSearch, orgLegal, orgListScreens, orgPositions, orgQueryRoutes, orgSites, orgUnits, orgUnitsNewChild, orgUnitsMissingRefs, orgUnitsRefsUnpicked, orgUnitsCreate404, orgCreateScreens } from './orgFixtures'
import { listDetailNarrowScreens } from './fixtures/listDetailNarrow'
import { listDetailSlice2Screens } from './fixtures/listDetailSlice2'
import { listDetailSlice3Screens } from './fixtures/listDetailSlice3'
import { listDetailSlice4Screens } from './fixtures/listDetailSlice4'
import { listDetailSlice6Screens } from './fixtures/listDetailSlice6'
import { listDetailSlice7Screens } from './fixtures/listDetailSlice7'
import { listDetailSlice5Screens, slice5TaskRoutes, slice5RolloutRoutes } from './fixtures/listDetailSlice5'
import type { EntityRecord } from '@/types/api'
import type { FixtureRoute, HarnessLang, HarnessScreen } from './types'
import { masterDataImport, masterDataImportResult } from './importFixtures'
import { importReportScreens } from './importReportFixtures'
import { navRoleScreens } from './navRoleFixtures'
import { a11yDialogScreens } from './fixtures/a11yDialogs'
import { currenciesScreens } from './fixtures/currencies'
import { approvalRulesScreens } from './fixtures/approvalRules'
import { approvalRoutesScreens } from './fixtures/approvalRoutes'
import { processBindingScreens } from './fixtures/processBindings'
import { integrationMappingsScreens } from './fixtures/integrationMappings'
import { officialFormTemplatesScreens } from './fixtures/officialFormTemplates'
import { problemReportsScreens } from './fixtures/problemReports'
import { printTemplatesScreens } from './fixtures/printTemplates'
import { notificationTemplatesScreens } from './fixtures/notificationTemplates'
import { processMetricsScreens } from './fixtures/processMetrics'
import { pageHeaderNewMenuScreens } from './fixtures/pageHeaderNewMenu'
import { myProblemReportsScreens } from './fixtures/myProblemReports'
import { assetCardPhotosScreens } from './fixtures/assetCardPhotos'
import { ledgerSettingsScreens } from './fixtures/ledgerSettings'
import { numberSequencesScreens } from './fixtures/numberSequences'
import { quickCountFormatScreens } from './fixtures/quickCountFormats'
import { canvasPropertyPanelScreens } from './fixtures/canvasPropertyPanel'
import { signupScreens } from './fixtures/signupScreens'
import { subProcessPickerScreens } from './fixtures/subProcessPicker'
import { starterAssigneeScreens } from './fixtures/starterAssignee'
import { startFormScreens } from './fixtures/startForm'
import { taskStarterCancelScreens } from './fixtures/taskStarterCancel'
import { taskTenantDataHintsScreens } from './fixtures/taskTenantDataHints'
import { hrEmployeeScreens } from './fixtures/hrEmployees'
import { hrCardDocumentScreens } from './fixtures/hrCardDocuments'
import { hrOrdersScreens } from './fixtures/hrOrders'
import { hrRegistersScreens } from './fixtures/hrRegisters'
import { hrHiringsScreens } from './fixtures/hrHirings'
import { hrOpenProcessesScreens } from './fixtures/hrOpenProcesses'
import { hrSeriesScreens } from './fixtures/hrSeries'
import { timeCodesScreens } from './fixtures/timeCodes'
import { dictionariesScreens } from './fixtures/dictionaries'
import { tenantsPageScreens } from './fixtures/tenantsPage'
import { moduleInstallScreens } from './fixtures/moduleInstall'
import { hrTimesheetScreens } from './fixtures/hrTimesheet'
import { hrLeaveScreens } from './fixtures/hrLeave'
import { hrContractScreens } from './fixtures/hrContract'
import { hrCalendarScreens } from './fixtures/hrCalendar'
import { maintenanceMetersScreens } from './fixtures/maintenanceMeters'
import { pageTypeColumnScreens } from './fixtures/pageTypeColumns'
import { corePageTypeScreens } from './fixtures/corePageTypes'
import { examPageTypeScreens } from './fixtures/examPageTypes'
import { assetsPrintFallbackNoticeScreens } from './fixtures/assetsPrintFallbackNotice'
import { orgEmptyPickerScreens, orgMissingHintScreens } from './orgFixtures'
import { entityListAndSolutionPackScreens } from './fixtures/entityListAndSolutionPacks'
import { publicPagesScreens } from './fixtures/publicPages'
import { formRequiredScreens } from './fixtures/formRequired'
import { rowMenuScreens } from './fixtures/rowMenu'
import { framedDateScreens, shownDatesScreens } from './fixtures/shownDates'

const verifyCertificate: HarnessScreen = {
  name: 'verify-certificate',
  initialPath: '/verify/demo-handle',
  routePattern: '/verify/:handle',
  routes: [
    {
      match: path => path.startsWith('/api/public/certificate/'),
      // empty: the server answers not found, the page shows its single "not valid" result.
      reply: state =>
        state === 'empty'
          ? { status: 404, body: { title: 'Not found', status: 404 } }
          : {
              status: 200,
              body: {
                candidate_name: 'Aigerim Sarsenova',
                exam_title: 'Warehouse operations, level 2',
                score_pct: 87,
                issued_on: '2026-10-30',
              },
            },
    },
  ],
  frame: 'none',
  render: () => <VerifyCertificatePage />,
}

/** Codes screen (task S4): invented codes and targets, served through the generic query route. */
type Rec = { record_id: string; entity_type: string; field_values: Record<string, unknown>; deleted: boolean; entity_def_version: string; last_event_global_seq: number }
const rec = (id: string, type: string, fields: Record<string, unknown>): Rec => ({
  record_id: id,
  entity_type: type,
  field_values: { active: true, ...fields },
  deleted: false,
  entity_def_version: '1',
  last_event_global_seq: 1,
})
const CODE_DATA: Record<string, Rec[]> = {
  code_tag: [
    rec('c1', 'code_tag', { value: 'E280116061B9D57E00000001', kind: 'epc', status: 'assigned' }),
    rec('c2', 'code_tag', { value: 'E2801160200074A1B2C30001', kind: 'tid', status: 'not_assigned' }),
    rec('c3', 'code_tag', { value: 'GATEA-BC-0001', kind: 'barcode', status: 'assigned' }),
    rec('c4', 'code_tag', { value: 'GATEA-BC-0002', kind: 'barcode', status: 'not_assigned' }),
    rec('c5', 'code_tag', { value: 'GATEA-QR-0001', kind: 'qr', status: 'assigned' }),
    rec('c6', 'code_tag', { value: 'GATEA-BC-0003', kind: 'barcode', status: 'retired' }),
  ],
  location_node: [
    rec('l1', 'location_node', { code: 'WHGATEA-A-01', name: 'Rack 01' }),
    rec('l2', 'location_node', { code: 'WHGATEA-A-02', name: 'Rack 02' }),
  ],
  catalog_item: [rec('i1', 'catalog_item', { code: 'ITM-0042', name: 'Laptop Dell Latitude 5440' })],
  catalog_lot: [rec('t1', 'catalog_lot', { code: 'GATEA-M-2611', name: 'Milk 2.5% 1 l' })],
  code_assignment: [
    rec('a1', 'code_assignment', { code_id: 'c1', target_type: 'catalog_item', target_id: 'i1', assigned_at: '2026-11-03T10:42:00Z' }),
    rec('a2', 'code_assignment', { code_id: 'c3', target_type: 'catalog_lot', target_id: 't1', assigned_at: '2026-11-02T15:58:00Z' }),
    rec('a3', 'code_assignment', { code_id: 'c5', target_type: 'location_node', target_id: 'l1', assigned_at: '2026-11-02T15:57:00Z' }),
    rec('a4', 'code_assignment', {
      code_id: 'c1', target_type: 'location_node', target_id: 'l2',
      assigned_at: '2026-10-20T09:00:00Z', released_at: '2026-11-03T10:30:00Z',
    }),
  ],
}

type Clause = { field: string; op: string; value?: unknown }
function queryCodes(state: string, body: unknown) {
  const b = (body ?? {}) as { entity_type?: string; filters?: Clause[] }
  if (state === 'empty') return { status: 200, body: { items: [], next_cursor: null } }
  const items = (CODE_DATA[b.entity_type ?? ''] ?? []).filter((r) =>
    (b.filters ?? []).every((f) => {
      if (f.field === 'released_at' && f.op === 'is_null') return r.field_values['released_at'] === undefined
      if (f.op === 'eq' && f.field !== 'deleted') return r.field_values[f.field] === f.value
      return true
    }),
  )
  return { status: 200, body: { items, next_cursor: null } }
}

/** Lots screen (module catalog_items, T-1174). Invented data; the entity query route answers per entity_type. */
function fixtureRecord(id: string, type: string, fields: Record<string, unknown>): EntityRecord {
  return {
    record_id: id,
    entity_type: type,
    field_values: { active: true, ...fields },
    deleted: false,
    entity_def_version: '1',
    last_event_global_seq: 1,
  }
}
const LOT_ITEMS = [
  fixtureRecord('i1', 'catalog_item', { code: 'GATEA-M-2611', name: 'Milk 2.5% 1 l' }),
  fixtureRecord('i2', 'catalog_item', { code: 'GATEA-B-0042', name: 'Wheat bread, sliced' }),
  fixtureRecord('i3', 'catalog_item', { code: 'GATEA-S-0007', name: 'Sunflower oil 5 l' }),
]
const LOT_ROWS = [
  fixtureRecord('l1', 'catalog_lot', { code: 'LOT-2611-A', item_id: 'i1', producer: 'Dala Dairy', mark: 'KZ-M-0001', expiry_date: '2026-11-20' }),
  fixtureRecord('l2', 'catalog_lot', { code: 'LOT-2611-B', item_id: 'i1', producer: 'Dala Dairy', mark: '', expiry_date: '2026-12-02' }),
  fixtureRecord('l3', 'catalog_lot', { code: 'LOT-0042-A', item_id: 'i2', producer: 'Steppe Bakery', mark: 'KZ-B-0310', expiry_date: '2026-11-08' }),
  fixtureRecord('l4', 'catalog_lot', { code: 'LOT-0007-A', item_id: 'i3', producer: '', mark: '', expiry_date: '' }),
  fixtureRecord('l5', 'catalog_lot', { code: 'LOT-0007-OLD', item_id: 'i3', producer: 'Altyn Oil', mark: '', expiry_date: '2026-08-01', active: false }),
]
const HARNESS_AUTH = {
  session: { token: 'harness', tenant_id: 'harness-tenant' },
  isAuthenticated: true,
} as unknown as AuthContextValue

/** Answers the entity query route from the invented rows: by entity_type, honouring the active and item filters. */
function lotQueryReply(state: string, _path: string, body?: unknown) {
  const req = (body ?? {}) as { entity_type?: string; filters?: { field: string; value?: unknown }[] }
  const filters = req.filters ?? []
  const rows = req.entity_type === 'catalog_item' ? LOT_ITEMS : state === 'empty' ? [] : LOT_ROWS
  const items = rows.filter(r =>
    filters.every(f => f.field === 'deleted' || r.field_values[f.field] === f.value),
  )
  return { status: 200, body: { items, next_cursor: null } }
}

const codesRoutes: FixtureRoute[] = [{ match: (path: string) => path === '/api/v1/entities/query', reply: (state: Parameters<FixtureRoute['reply']>[0], _path: string, body?: unknown) => queryCodes(state, body) }]
/** A signed-in stand-in: the harness has no login. Only `session.tenant_id` (a cache key part) is read. */
const harnessAuth = {
  session: { tenant_id: 'harness-tenant' },
  isAuthenticated: true,
  isLoading: false,
  loginSource: null,
  login: async () => undefined,
  logout: () => undefined,
  setSession: () => undefined,
  switchTenant: async () => 'ok',
  switchingToTenantSlug: null,
} as unknown as AuthContextValue
const withWrite: AccessState = { status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['CodesWrite'] } }

function codesScreen(name: string, initial?: CodesInitial): HarnessScreen {
  return {
    name,
    routes: codesRoutes,
    render: ({ lang }) => (
      <AuthContext.Provider value={harnessAuth}>
        <AccessStateProvider state={withWrite}>
          <>
            <CodesPage locale={lang} initial={initial} />
          </>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  }
}

/** Opens the panel the way a user does: clicks the create button or the first row's edit button once they exist. */
function CatalogItemsLotsHarness({ lang, open }: { lang: HarnessLang; open?: 'create' | 'edit' }) {
  useEffect(() => {
    if (!open) return
    const testid = open === 'create' ? 'create-lot' : 'edit-LOT-2611-A'
    let tries = 0
    const timer = window.setInterval(() => {
      const el = document.querySelector<HTMLElement>(`[data-testid="${testid}"]`)
      tries += 1
      if (el) el.click()
      if (el || tries > 60) window.clearInterval(timer)
    }, 50)
    return () => window.clearInterval(timer)
  }, [open])
  return (
    <AuthContext.Provider value={HARNESS_AUTH}>
      <AccessStateProvider
        state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['CatalogLotsWrite'] } }}
      >
        <>
          <LotsPage locale={lang} />
        </>
        <ToastContainer />
      </AccessStateProvider>
    </AuthContext.Provider>
  )
}

const lotsRoutes = [{ match: (path: string, method: string) => method === 'POST' && path === '/api/v1/entities/query', reply: lotQueryReply }]
const catalogItemsLots: HarnessScreen = {
  name: 'catalog-items-lots',
  routes: lotsRoutes,
  render: ({ lang }) => <CatalogItemsLotsHarness lang={lang} />,
}
const catalogItemsLotsEdit: HarnessScreen = {
  name: 'catalog-items-lots-edit',
  routes: lotsRoutes,
  render: ({ lang }) => <CatalogItemsLotsHarness lang={lang} open="edit" />,
}
const catalogItemsLotsCreate: HarnessScreen = {
  name: 'catalog-items-lots-create',
  routes: lotsRoutes,
  render: ({ lang }) => <CatalogItemsLotsHarness lang={lang} open="create" />,
}

/** T-5426: marks the screens that mount AppShell themselves, so HarnessPage draws no second frame around them. */
const own = (screens: HarnessScreen[], mountsShell: (name: string) => boolean = () => true): HarnessScreen[] =>
  screens.map((s) => (mountsShell(s.name) ? { ...s, frame: 'own' } : s))

export const HARNESS_SCREENS: Record<string, HarnessScreen> = Object.fromEntries(
  [
    verifyCertificate,
    { ...topbarLanguage, frame: 'none' as const },
    orgLegal,
    orgSites,
    orgUnits,
    orgUnitsNewChild,
    orgUnitsMissingRefs,
    orgUnitsRefsUnpicked,
    orgUnitsCreate404,
    orgPositions,
    orgEmployees,
    ...orgListScreens,
    catalogItemsLots,
    catalogItemsLotsEdit,
    catalogItemsLotsCreate,
    codesScreen('codes'),
    codesScreen('codes-detail', { selectedId: 'c1' }),
    codesScreen('codes-assign', { assignId: 'c2' }),
    codesScreen('codes-receive', { receive: true }),
    ...catalogItemsScreens,
    ...locationsScreens,
    ...recordCodesScreens,
    ...listDetailSaveScreens,
    ...truncatedListScreens,
    ...own(moduleRolloutsScreens, (n) => n === 'module-rollouts' || n === 'module-rollouts-halted'),
    ...usersImportScreens,
    ...userResetScreens,
    ...userSignInScreens,
    ...notificationBellScreens,
    ...emptyErrorStates,
    ...reportsIndexScreens,
    ...definitionNameScreens,
    ...processDiagramScreens,
    ...processDesignerEditScreens,
    ...diagramEditorFixScreens,
    ...own(processDiscoveryScreens),
    ...processDesignerVersionsScreens,
    ...definitionListScreens,
    ...instanceReplayScreens,
    ...instanceDetailScreens,
    ...waitingSinceScreens,
    ...definitionNameAdminScreens,
    ...codesLabelScreens,
    ...codesPagedScreens,
    ...docLayoutScreens,
    ...own(documentPanelLayoutScreens, (n) => /-(row|tabs|no-lines)$/.test(n)),
    ...own(layoutBaseScreens),
    ...officialFormsScreens,
    ...stockSheetZ7Screens,
    ...printMenuT2020Screens,
    ...own(docsShellT2020Screens),
    ...assetsScreens,
    ...assetsDocumentsScreens,
    ...assetsIssueRefusedScreens,
    ...assetsCardActionsScreens,
    ...maintenanceScreens,
    ...maintenanceOrdersScreens,
    ...maintenancePlanScreens,
    ...maintenanceCalendarScreens,
    ...maintenanceClassesScreens,
    ...maintenancePlansScreens,
    ...responsibleProposalScreens,
    ...assetsKindChangeScreens,
    ...assetsOpeningScreens,
    ...assetsPrintButtonsScreens,
    ...assetsCountsScreens,
    // T-5426: the banner-and-menu showcase draws its own top bar, so no frame around it.
    ...stockR7Screens.map((s): HarnessScreen => (s.name === 'stock-r7-banner-menu' ? { ...s, frame: 'none' } : s)),
    ...envBannerScreens,
    ...installHintScreens,
    ...own(reportProblemScreens, (n) => /^report-problem-(shell|open|ready|error|received)$/.test(n)),
    ...sessionNoticeScreens,
    ...own(leftoversR15Screens, (n) => n === 'r15-denied'),
    ...own(leftoversR15ShellScreens, (n) => n === 'r15-storekeeper'),
    ...stockScreens,
    ...stockBalanceHistoryScreens,
    ...stockBalancesLayoutScreens,
    ...own(stockBalancesShellScreens),
    ...own(sideMenuDataScreens, (n) => n.startsWith('side-menu')),
    ...stockJournalScreens,
    ...own(stockJournalLayoutScreens),
    ...stockDocumentsScreens,
    ...stockDocumentsEditScreens,
    ...stockDocumentsKeyReuseScreens,
    ...linesEditorScreens,
    ...own(stockDocumentsLayoutScreens, (n) => n === 'stock-docs-shell'),
    ...stockPrintButtonsScreens,
    ...stockTwoSidesScreens,
    ...stockOpeningScreens,
    ...stockCountScreens,
    ...stockCountDiffScreens,
    ...helpScreens,
    ...stockCountPostingScreens,
    ...queryStatesScreens,
    ...metricsScreens,
    ...auditLogScreens,
    ...roleLabelsScreens,
    ...roleGrantScreens,
    ...own(hrNavScreens),
    ...groupsT1610Screens,
    ...own(taskInboxScreens, (n) => n === 'tasks-inbox' || n === 'tasks-inbox-post'),
    ...taskInboxAssetsScreens,
    ...taskInboxHandoverScreens,
    ...taskUpgradeScreens,
    ...own(navRoleScreens),
    ...a11yDialogScreens,
    ...instancesBoardScreens,
    masterDataImport,
    masterDataImportResult,
    ...importReportScreens,
    ...listDetailNarrowScreens,
    ...own(listDetailSlice2Screens),
    ...own(listDetailSlice3Screens(codesRoutes, lotsRoutes)),
    ...own(listDetailSlice4Screens(locationsDataRoutes, orgQueryRoutes)),
    ...currenciesScreens,
    ...approvalRulesScreens,
    ...officialFormTemplatesScreens,
    ...own(problemReportsScreens, (n) => n !== 'problem-reports-dialog-error' && n !== 'problem-reports-forbidden'),
    ...own(listDetailSlice5Screens(slice5TaskRoutes, slice5RolloutRoutes)),
    ...own(fourEyesTaskScreens),
    ...own(taskCompletedFormScreens),
    ...own(listDetailSlice6Screens),
    ...own(listDetailSlice7Screens),
    ...pageHeaderNewMenuScreens,
    ...own(myProblemReportsScreens),
    ...own(printTemplatesScreens),
    ...ledgerSettingsScreens,
    ...stockWorkbookScreens,
    ...assetCardPhotosScreens,
    ...stockNegativeBalanceScreens,
    ...quickCountScreens,
    ...workbookImportScreens,
    ...tokensT2187Screens,
    ...quickCountDocumentScreens,
    ...companyNotFoundScreens.map((s): HarnessScreen => ({ ...s, frame: 'none' })),
    ...taskRefusalScreens,
    ...quickCountFormatScreens,
    ...companySettingsScreens,
    ...platformCallPickerScreens,
    ...notifyStepPickerScreens,
    ...registerTenantDesignerScreens,
    ...canvasPropertyPanelScreens,
    ...registerTenantPageScreens,
    ...signupScreens.map((s): HarnessScreen => ({ ...s, frame: 'none' })),
    ...editTenantPageScreens,
    ...subProcessPickerScreens,
    ...definitionListFilterScreens,
    ...starterAssigneeScreens,
    ...startFormScreens,
    ...taskStarterCancelScreens,
    ...own(registerTenantEntryScreens),
    ...own(tenantSwitchScreens),
    ...nodeDescriptionScreens,
    ...stockBusyScreens,
    ...stockVoicePanelScreens,
    ...stockPickerScreens,
    ...stockPickerFormScreens,
    ...stockPickerGridScreens,
    ...voiceModeScreens,
    ...fieldMicScreens,
    ...numberSequencesScreens,
    ...integrationMappingsScreens,
    ...companyConfigScreens,
    ...scheduledJobsScreens,
    ...procurementScreens,
    ...notificationTemplatesScreens,
    ...examAssignmentsScreens,
    ...stockVoicePostScreens,
    ...processMetricsScreens,
    ...assetsSettingsScreens,
    ...taskTenantDataHintsScreens,
    ...approvalRoutesScreens,
    ...lowStockScreens,
    ...hrEmployeeScreens,
    ...hrCardDocumentScreens,
    ...own(timeCodesScreens, (n) => n === 'time-codes-shell'),
    ...hrOrdersScreens,
    ...hrHiringsScreens,
    ...hrRegistersScreens,
    ...tenantsPageScreens,
    ...own(moduleInstallScreens),
    ...tenantsFirstAdminScreens,
    ...hrSeriesScreens,
    ...moduleNotInstalledScreens([...orgListScreens, orgUnits, catalogItemsLotsCreate, ...assetsScreens, ...locationsScreens]),
    ...hrTimesheetScreens,
    ...hrLeaveScreens,
    ...hrContractScreens,
    ...conclusionScreens,
    ...hrScreens,
    ...own(dictionariesScreens, (n) => n === 'dictionaries-nav'),
    ...customRoleScreens,
    ...processBindingScreens,
    ...hrCalendarScreens,
    ...hrOpenProcessesScreens,
    ...maintenanceSettingsScreens,
    ...maintenanceMetersScreens,
    ...printPreviewScreens,
    ...own(pageTypeColumnScreens),
    ...corePageTypeScreens,
    ...examPageTypeScreens,
    orgEmployeesSearch,
    orgEmployeesNoMatch,
    ...webhooksScreens,
    ...own(shellFooterRoleScreens),
    ...orgEmptyPickerScreens,
    ...orgMissingHintScreens,
    ...stockEmptyPickersScreens,
    ...assetsPrintFallbackNoticeScreens,
    ...firstStepsScreens,
    ...own(entityListAndSolutionPackScreens),
    ...dateFieldScreens,
    ...publicPagesScreens,
    ...orgCreateScreens,
    ...examBuilderScreens,
    ...helpComponentScreens,
    ...platformOperatorScreens,
    ...platformOperatorScreens2,
    ...formRequiredScreens,
    ...printWordOnlyScreens,
    ...stockInspectionScreens,
    ...refPickerScreens,
    ...own(homePageScreens),
    ...rowMenuScreens,
    ...shownDatesScreens,
    ...framedDateScreens(),
    ...usersT5432Screens,
    ...printPdfConverterScreens,
    ...stockBalancesPickerScreens,
    ...tokensT5433Screens,
    ...notificationTemplatesT5433Screens,
  ].map(s => [s.name, s]),
)
