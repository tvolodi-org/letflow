/** The screens of the core area of the harness (T-5440). One file per module: a new screen of this
 *  module is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes. The screens of the platform itself: the processes, the tasks, the instances, the definitions,
 *  the reports, the users, the navigation and the shared layouts. No installed module owns them.
 */
import { a11yDialogScreens } from '../fixtures/a11yDialogs'
import { approvalRoutesScreens } from '../fixtures/approvalRoutes'
import { approvalRulesScreens } from '../fixtures/approvalRules'
import { auditLogScreens } from '../fixtures/auditLog'
import { canvasPropertyPanelScreens } from '../fixtures/canvasPropertyPanel'
import { companyConfigScreens } from '../fixtures/companyConfig'
import { companyNotFoundScreens } from '../fixtures/companyNotFound'
import { companySettingsScreens } from '../fixtures/companySettings'
import { corePageTypeScreens } from '../fixtures/corePageTypes'
import { currenciesScreens } from '../fixtures/currencies'
import { dateFieldScreens } from '../fixtures/dateFields'
import { definitionListScreens } from '../fixtures/definitionList'
import { definitionListFilterScreens } from '../fixtures/definitionListFilter'
import { definitionNameScreens } from '../fixtures/definitionNames'
import { definitionNameAdminScreens } from '../fixtures/definitionNamesAdmin'
import { diagramEditorFixScreens } from '../fixtures/diagramEditorFix'
import { dictionariesScreens } from '../fixtures/dictionaries'
import { docLayoutScreens } from '../fixtures/docLayouts'
import { documentPanelLayoutScreens } from '../fixtures/documentPanelLayouts'
import { emptyErrorStates } from '../fixtures/emptyErrorStates'
import { entityListAndSolutionPackScreens } from '../fixtures/entityListAndSolutionPacks'
import { envBannerScreens } from '../fixtures/envBanner'
import { fieldMicScreens } from '../fixtures/fieldMics'
import { firstStepsScreens } from '../fixtures/firstSteps'
import { formRequiredScreens } from '../fixtures/formRequired'
import { fourEyesTaskScreens } from '../fixtures/fourEyesTask'
import { groupsT1610Screens } from '../fixtures/groupsT1610'
import { helpComponentScreens } from '../fixtures/helpComponents'
import { helpScreens } from '../fixtures/helpScreens'
import { installHintScreens } from '../fixtures/installHint'
import { instanceDetailScreens } from '../fixtures/instanceDetail'
import { instanceReplayScreens } from '../fixtures/instanceReplay'
import { instancesBoardScreens } from '../fixtures/instancesBoard'
import { integrationMappingsScreens } from '../fixtures/integrationMappings'
import { layoutBaseScreens } from '../fixtures/layoutBase'
import { ledgerSettingsScreens } from '../fixtures/ledgerSettings'
import { leftoversR15Screens, leftoversR15ShellScreens } from '../fixtures/leftoversR15'
import { listDetailNarrowScreens } from '../fixtures/listDetailNarrow'
import { listDetailSaveScreens } from '../fixtures/listDetailSave'
import { listDetailSlice2Screens } from '../fixtures/listDetailSlice2'
import { listDetailSlice3Screens } from '../fixtures/listDetailSlice3'
import { codesRoutes } from '../fixtures/codes'
import { lotsRoutes } from '../fixtures/catalogLots'
import { listDetailSlice4Screens } from '../fixtures/listDetailSlice4'
import { locationsDataRoutes } from '../fixtures/locations'
import { orgQueryRoutes } from '../orgFixtures'
import { listDetailSlice5Screens, slice5TaskRoutes, slice5RolloutRoutes } from '../fixtures/listDetailSlice5'
import { listDetailSlice6Screens } from '../fixtures/listDetailSlice6'
import { listDetailSlice7Screens } from '../fixtures/listDetailSlice7'
import { metricsScreens } from '../fixtures/metrics'
import { myProblemReportsScreens } from '../fixtures/myProblemReports'
import { nodeDescriptionScreens } from '../fixtures/nodeDescriptions'
import { notificationBellScreens } from '../fixtures/notificationBell'
import { notificationTemplatesScreens } from '../fixtures/notificationTemplates'
import { notifyStepPickerScreens } from '../fixtures/notifyStepPicker'
import { numberSequencesScreens } from '../fixtures/numberSequences'
import { officialFormTemplatesScreens } from '../fixtures/officialFormTemplates'
import { pageHeaderNewMenuScreens } from '../fixtures/pageHeaderNewMenu'
import { pageTypeColumnScreens } from '../fixtures/pageTypeColumns'
import { docsShellT2020Screens } from '../fixtures/docsShellT2020'
import { printMenuT2020Screens } from '../fixtures/printMenuT2020'
import { printPreviewScreens } from '../fixtures/printPreview'
import { printTemplatesScreens } from '../fixtures/printTemplates'
import { printWordOnlyScreens } from '../fixtures/printWordOnly'
import { problemReportsScreens } from '../fixtures/problemReports'
import { processBindingScreens } from '../fixtures/processBindings'
import { processDesignerEditScreens } from '../fixtures/processDesignerEdit'
import { processDesignerVersionsScreens } from '../fixtures/processDesignerVersions'
import { processDiagramScreens } from '../fixtures/processDiagram'
import { processDiscoveryScreens } from '../fixtures/processDiscovery'
import { processMetricsScreens } from '../fixtures/processMetrics'
import { publicPagesScreens } from '../fixtures/publicPages'
import { queryStatesScreens } from '../fixtures/queryStates'
import { refPickerScreens } from '../fixtures/refPicker'
import { reportProblemScreens } from '../fixtures/reportProblem'
import { reportsIndexScreens } from '../fixtures/reportsIndex'
import { responsibleProposalScreens } from '../fixtures/responsibleProposal'
import { sessionNoticeScreens } from '../fixtures/sessionNotice'
import { shellFooterRoleScreens } from '../fixtures/shellFooterRole'
import { sideMenuDataScreens } from '../fixtures/sideMenuData'
import { startFormScreens } from '../fixtures/startForm'
import { starterAssigneeScreens } from '../fixtures/starterAssignee'
import { subProcessPickerScreens } from '../fixtures/subProcessPicker'
import { taskCompletedFormScreens } from '../fixtures/taskCompletedForm'
import { taskInboxScreens } from '../fixtures/taskInbox'
import { taskInboxAssetsScreens } from '../fixtures/taskInboxAssets'
import { taskInboxHandoverScreens } from '../fixtures/taskInboxHandover'
import { taskRefusalScreens } from '../fixtures/taskRefusals'
import { taskStarterCancelScreens } from '../fixtures/taskStarterCancel'
import { taskTenantDataHintsScreens } from '../fixtures/taskTenantDataHints'
import { taskUpgradeScreens } from '../fixtures/taskUpgrade'
import { timeCodesScreens } from '../fixtures/timeCodes'
import { tokensT2187Screens } from '../fixtures/tokensT2187'
import { truncatedListScreens } from '../fixtures/truncatedLists'
import { userResetScreens } from '../fixtures/userReset'
import { userSignInScreens } from '../fixtures/userSignIn'
import { usersImportScreens } from '../fixtures/usersImport'
import { voiceModeScreens } from '../fixtures/voiceModes'
import { waitingSinceScreens } from '../fixtures/waitingSince'
import { customRoleScreens } from '../customRoleFixtures'
import { masterDataImport, masterDataImportResult } from '../importFixtures'
import { importReportScreens } from '../importReportFixtures'
import { navRoleScreens } from '../navRoleFixtures'
import { roleGrantScreens } from '../roleGrantFixtures'
import { roleLabelsScreens } from '../roleLabelsFixtures'
import { topbarLanguage } from '../topbarFixtures'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...a11yDialogScreens,
  ...approvalRoutesScreens,
  ...approvalRulesScreens,
  ...auditLogScreens,
  ...canvasPropertyPanelScreens,
  ...companyConfigScreens,
  ...companyNotFoundScreens,
  ...companySettingsScreens,
  ...corePageTypeScreens,
  ...currenciesScreens,
  ...dateFieldScreens,
  ...definitionListScreens,
  ...definitionListFilterScreens,
  ...definitionNameScreens,
  ...definitionNameAdminScreens,
  ...diagramEditorFixScreens,
  ...dictionariesScreens,
  ...docLayoutScreens,
  ...documentPanelLayoutScreens,
  ...emptyErrorStates,
  ...entityListAndSolutionPackScreens,
  ...envBannerScreens,
  ...fieldMicScreens,
  ...firstStepsScreens,
  ...formRequiredScreens,
  ...fourEyesTaskScreens,
  ...groupsT1610Screens,
  ...helpComponentScreens,
  ...helpScreens,
  ...installHintScreens,
  ...instanceDetailScreens,
  ...instanceReplayScreens,
  ...instancesBoardScreens,
  ...integrationMappingsScreens,
  ...layoutBaseScreens,
  ...ledgerSettingsScreens,
  ...leftoversR15Screens,
  ...leftoversR15ShellScreens,
  ...listDetailNarrowScreens,
  ...listDetailSaveScreens,
  ...listDetailSlice2Screens,
  ...listDetailSlice3Screens(codesRoutes, lotsRoutes),
  ...listDetailSlice4Screens(locationsDataRoutes, orgQueryRoutes),
  ...listDetailSlice5Screens(slice5TaskRoutes, slice5RolloutRoutes),
  ...listDetailSlice6Screens,
  ...listDetailSlice7Screens,
  ...metricsScreens,
  ...myProblemReportsScreens,
  ...nodeDescriptionScreens,
  ...notificationBellScreens,
  ...notificationTemplatesScreens,
  ...notifyStepPickerScreens,
  ...numberSequencesScreens,
  ...officialFormTemplatesScreens,
  ...pageHeaderNewMenuScreens,
  ...pageTypeColumnScreens,
  ...docsShellT2020Screens,
  ...printMenuT2020Screens,
  ...printPreviewScreens,
  ...printTemplatesScreens,
  ...printWordOnlyScreens,
  ...problemReportsScreens,
  ...processBindingScreens,
  ...processDesignerEditScreens,
  ...processDesignerVersionsScreens,
  ...processDiagramScreens,
  ...processDiscoveryScreens,
  ...processMetricsScreens,
  ...publicPagesScreens,
  ...queryStatesScreens,
  ...refPickerScreens,
  ...reportProblemScreens,
  ...reportsIndexScreens,
  ...responsibleProposalScreens,
  ...sessionNoticeScreens,
  ...shellFooterRoleScreens,
  ...sideMenuDataScreens,
  ...startFormScreens,
  ...starterAssigneeScreens,
  ...subProcessPickerScreens,
  ...taskCompletedFormScreens,
  ...taskInboxScreens,
  ...taskInboxAssetsScreens,
  ...taskInboxHandoverScreens,
  ...taskRefusalScreens,
  ...taskStarterCancelScreens,
  ...taskTenantDataHintsScreens,
  ...taskUpgradeScreens,
  ...timeCodesScreens,
  ...tokensT2187Screens,
  ...truncatedListScreens,
  ...userResetScreens,
  ...userSignInScreens,
  ...usersImportScreens,
  ...voiceModeScreens,
  ...waitingSinceScreens,
  ...customRoleScreens,
  masterDataImport,
  masterDataImportResult,
  ...importReportScreens,
  ...navRoleScreens,
  ...roleGrantScreens,
  ...roleLabelsScreens,
  topbarLanguage,
]
