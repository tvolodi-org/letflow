/** The screens of the core area of the harness (T-5440). One file per module: a new screen of this
 *  area is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes.
 *  They belong to no installed module: the processes, the tasks, the instances, the definitions, the
 *  reports, the users, the navigation and the shared layouts.
 */
import { publicPagesScreens } from '../fixtures/publicPages'
import { topbarLanguage } from '../topbarFixtures'
import { listDetailSaveScreens } from '../fixtures/listDetailSave'
import { truncatedListScreens } from '../fixtures/truncatedLists'
import { moduleRolloutsScreens } from '../fixtures/moduleRollouts'
import { usersImportScreens } from '../fixtures/usersImport'
import { userResetScreens } from '../fixtures/userReset'
import { userSignInScreens } from '../fixtures/userSignIn'
import { notificationBellScreens } from '../fixtures/notificationBell'
import { emptyErrorStates } from '../fixtures/emptyErrorStates'
import { reportsIndexScreens } from '../fixtures/reportsIndex'
import { definitionNameScreens } from '../fixtures/definitionNames'
import { processDiagramScreens } from '../fixtures/processDiagram'
import { processDesignerEditScreens } from '../fixtures/processDesignerEdit'
import { diagramEditorFixScreens } from '../fixtures/diagramEditorFix'
import { processDiscoveryScreens } from '../fixtures/processDiscovery'
import { processDesignerVersionsScreens } from '../fixtures/processDesignerVersions'
import { definitionListScreens } from '../fixtures/definitionList'
import { instanceReplayScreens } from '../fixtures/instanceReplay'
import { instanceDetailScreens } from '../fixtures/instanceDetail'
import { waitingSinceScreens } from '../fixtures/waitingSince'
import { definitionNameAdminScreens } from '../fixtures/definitionNamesAdmin'
import { docLayoutScreens } from '../fixtures/docLayouts'
import { documentPanelLayoutScreens } from '../fixtures/documentPanelLayouts'
import { layoutBaseScreens } from '../fixtures/layoutBase'
import { printMenuT2020Screens } from '../fixtures/printMenuT2020'
import { docsShellT2020Screens } from '../fixtures/docsShellT2020'
import { responsibleProposalScreens } from '../fixtures/responsibleProposal'
import { envBannerScreens } from '../fixtures/envBanner'
import { installHintScreens } from '../fixtures/installHint'
import { homePageScreens } from '../fixtures/homePage'
import { reportProblemScreens } from '../fixtures/reportProblem'
import { sessionNoticeScreens } from '../fixtures/sessionNotice'
import { leftoversR15Screens, leftoversR15ShellScreens } from '../fixtures/leftoversR15'
import { sideMenuDataScreens } from '../fixtures/sideMenuData'
import { helpScreens } from '../fixtures/helpScreens'
import { queryStatesScreens } from '../fixtures/queryStates'
import { metricsScreens } from '../fixtures/metrics'
import { auditLogScreens } from '../fixtures/auditLog'
import { roleLabelsScreens } from '../roleLabelsFixtures'
import { roleGrantScreens } from '../roleGrantFixtures'
import { groupsT1610Screens } from '../fixtures/groupsT1610'
import { taskInboxScreens } from '../fixtures/taskInbox'
import { taskInboxAssetsScreens } from '../fixtures/taskInboxAssets'
import { taskInboxHandoverScreens } from '../fixtures/taskInboxHandover'
import { taskUpgradeScreens } from '../fixtures/taskUpgrade'
import { navRoleScreens } from '../navRoleFixtures'
import { a11yDialogScreens } from '../fixtures/a11yDialogs'
import { instancesBoardScreens } from '../fixtures/instancesBoard'
import { masterDataImport, masterDataImportResult } from '../importFixtures'
import { importReportScreens } from '../importReportFixtures'
import { listDetailNarrowScreens } from '../fixtures/listDetailNarrow'
import { listDetailSlice2Screens } from '../fixtures/listDetailSlice2'
import { listDetailSlice3Screens } from '../fixtures/listDetailSlice3'
import { codesRoutes } from '../fixtures/codes'
import { lotsRoutes } from '../fixtures/catalogLots'
import { listDetailSlice4Screens } from '../fixtures/listDetailSlice4'
import { locationsDataRoutes } from '../fixtures/locations'
import { orgQueryRoutes } from '../orgFixtures'
import { currenciesScreens } from '../fixtures/currencies'
import { approvalRulesScreens } from '../fixtures/approvalRules'
import { officialFormTemplatesScreens } from '../fixtures/officialFormTemplates'
import { problemReportsScreens } from '../fixtures/problemReports'
import { listDetailSlice5Screens, slice5TaskRoutes, slice5RolloutRoutes } from '../fixtures/listDetailSlice5'
import { fourEyesTaskScreens } from '../fixtures/fourEyesTask'
import { taskCompletedFormScreens } from '../fixtures/taskCompletedForm'
import { listDetailSlice6Screens } from '../fixtures/listDetailSlice6'
import { listDetailSlice7Screens } from '../fixtures/listDetailSlice7'
import { pageHeaderNewMenuScreens } from '../fixtures/pageHeaderNewMenu'
import { myProblemReportsScreens } from '../fixtures/myProblemReports'
import { printTemplatesScreens } from '../fixtures/printTemplates'
import { ledgerSettingsScreens } from '../fixtures/ledgerSettings'
import { tokensT2187Screens } from '../fixtures/tokensT2187'
import { companyNotFoundScreens } from '../fixtures/companyNotFound'
import { taskRefusalScreens } from '../fixtures/taskRefusals'
import { companySettingsScreens } from '../fixtures/companySettings'
import { notifyStepPickerScreens } from '../fixtures/notifyStepPicker'
import { canvasPropertyPanelScreens } from '../fixtures/canvasPropertyPanel'
import { subProcessPickerScreens } from '../fixtures/subProcessPicker'
import { definitionListFilterScreens } from '../fixtures/definitionListFilter'
import { starterAssigneeScreens } from '../fixtures/starterAssignee'
import { startFormScreens } from '../fixtures/startForm'
import { taskStarterCancelScreens } from '../fixtures/taskStarterCancel'
import { nodeDescriptionScreens } from '../fixtures/nodeDescriptions'
import { voiceModeScreens } from '../fixtures/voiceModes'
import { fieldMicScreens } from '../fixtures/fieldMics'
import { numberSequencesScreens } from '../fixtures/numberSequences'
import { integrationMappingsScreens } from '../fixtures/integrationMappings'
import { companyConfigScreens } from '../fixtures/companyConfig'
import { notificationTemplatesScreens } from '../fixtures/notificationTemplates'
import { processMetricsScreens } from '../fixtures/processMetrics'
import { taskTenantDataHintsScreens } from '../fixtures/taskTenantDataHints'
import { approvalRoutesScreens } from '../fixtures/approvalRoutes'
import { timeCodesScreens } from '../fixtures/timeCodes'
import { dictionariesScreens } from '../fixtures/dictionaries'
import { customRoleScreens } from '../customRoleFixtures'
import { processBindingScreens } from '../fixtures/processBindings'
import { printPreviewScreens } from '../fixtures/printPreview'
import { pageTypeColumnScreens } from '../fixtures/pageTypeColumns'
import { corePageTypeScreens } from '../fixtures/corePageTypes'
import { shellFooterRoleScreens } from '../fixtures/shellFooterRole'
import { firstStepsScreens } from '../fixtures/firstSteps'
import { entityListAndSolutionPackScreens } from '../fixtures/entityListAndSolutionPacks'
import { dateFieldScreens } from '../fixtures/dateFields'
import { helpComponentScreens } from '../fixtures/helpComponents'
import { formRequiredScreens } from '../fixtures/formRequired'
import { printWordOnlyScreens } from '../fixtures/printWordOnly'
import { printPdfConverterScreens } from '../fixtures/printPdfConverter'
import { refPickerScreens } from '../fixtures/refPicker'
import { rowMenuScreens } from '../fixtures/rowMenu'
import { framedDateScreens, shownDatesScreens } from '../fixtures/shownDates'
import { instancePanelsScreens } from '../fixtures/instancePanels'
import { tokensT5433Screens } from '../fixtures/tokensT5433'
import { notificationTemplatesT5433Screens } from '../fixtures/notificationTemplatesT5433'
import { reportBuilderRedactedScreens } from '../fixtures/reportBuilderRedacted'
import { none, own } from './frame'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...publicPagesScreens,
  { ...topbarLanguage, frame: 'none' as const },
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
  ...docLayoutScreens,
  ...own(documentPanelLayoutScreens, (n) => /-(row|tabs|no-lines)$/.test(n)),
  ...own(layoutBaseScreens),
  ...printMenuT2020Screens,
  ...own(docsShellT2020Screens),
  ...responsibleProposalScreens,
  ...envBannerScreens,
  ...installHintScreens,
  ...own(reportProblemScreens, (n) => /^report-problem-(shell|open|ready|error|received)$/.test(n)),
  ...sessionNoticeScreens,
  ...own(leftoversR15Screens, (n) => n === 'r15-denied'),
  ...own(leftoversR15ShellScreens, (n) => n === 'r15-storekeeper'),
  ...own(sideMenuDataScreens, (n) => n.startsWith('side-menu')),
  ...helpScreens,
  ...queryStatesScreens,
  ...metricsScreens,
  ...auditLogScreens,
  ...roleLabelsScreens,
  ...roleGrantScreens,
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
  ...tokensT2187Screens,
  ...none(companyNotFoundScreens),
  ...taskRefusalScreens,
  ...companySettingsScreens,
  ...notifyStepPickerScreens,
  ...canvasPropertyPanelScreens,
  ...subProcessPickerScreens,
  ...definitionListFilterScreens,
  ...starterAssigneeScreens,
  ...startFormScreens,
  ...taskStarterCancelScreens,
  ...nodeDescriptionScreens,
  ...voiceModeScreens,
  ...fieldMicScreens,
  ...numberSequencesScreens,
  ...integrationMappingsScreens,
  ...companyConfigScreens,
  ...notificationTemplatesScreens,
  ...processMetricsScreens,
  ...taskTenantDataHintsScreens,
  ...approvalRoutesScreens,
  ...own(timeCodesScreens, (n) => n === 'time-codes-shell'),
  ...own(dictionariesScreens, (n) => n === 'dictionaries-nav'),
  ...customRoleScreens,
  ...processBindingScreens,
  ...printPreviewScreens,
  ...own(pageTypeColumnScreens),
  ...corePageTypeScreens,
  ...own(shellFooterRoleScreens),
  ...firstStepsScreens,
  ...own(entityListAndSolutionPackScreens),
  ...dateFieldScreens,
  ...helpComponentScreens,
  ...formRequiredScreens,
  ...printWordOnlyScreens,
  ...refPickerScreens,
  ...own(homePageScreens),
  ...rowMenuScreens,
  // the group of T-5425: the shown dates and the same screens of several modules inside the real frame (the
  // capture of a wide screen). They are frames of the screens of other modules, so they belong to no module
  // of their own and the core file holds them.
  ...shownDatesScreens,
  ...framedDateScreens(),
  // the print screens of the PDF converter (the trunk registered them last, next to the print family above)
  ...printPdfConverterScreens,
  ...tokensT5433Screens,
  ...notificationTemplatesT5433Screens,
  // the dialogs of the page of a running process (T-5459)
  ...instancePanelsScreens,
  // the report builder with a field the caller may not read in the run panel (L-15 S8)
  ...reportBuilderRedactedScreens,
]
