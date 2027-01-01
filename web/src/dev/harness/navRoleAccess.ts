/** Access sets of the four role screens of the sidebar walk (T-1522). The role-named fixtures in auth/access/fixtures.ts
 *  predate the modules, so the module atoms a tenant administrator holds are added here; the test
 *  navVisibility.test.ts (N9) pins every set here to the golden files under priv/permission_matrix/.
 *  REQ-780: the codes atoms come from the module's own fixture (modules/codes/accessFixtures.json), which names the
 *  roles the matrix grants them to; a list that names an atom twice is not a set (N9 compares atom for atom). */
import { ACCESS_FIXTURES } from '@/auth/access/fixtures'

export const MODULE_ATOMS_TENANT_ADMIN = [
  'ApprovalRoutesManage', 'ApprovalRulesManage', 'AssetsApprove', 'AssetsCardWrite', 'AssetsCountOrder', 'AssetsCountRecord', 'AssetsPost', 'AssetsRead', 'AssetsReconcile', 'AssetsReverse', 'AssetsWithdraw', 'CatalogConversionRead', 'CatalogItemsWrite', 'CatalogLotQuality', 'CatalogLotsWrite', 'CurrenciesManage',
  'DataExport', 'DocumentHold', 'DocumentsRetentionManage', 'EntitiesExtensionsManage', 'EntitiesRecordsImportAnyType', 'EntitiesViewsManage', 'ExamGradingRead', 'ExamGradingWrite',
  'IntegrationMappingsManage', 'LabelsManage', 'LedgerSettingsManage', 'LocationsWrite', 'MaintenanceMeterReadingEnter', 'MaintenanceOrderManage', 'MaintenancePlanManage', 'MaintenanceRead', 'MaintenanceRequestCreate', 'MesBatchPost', 'MesBatchReportRead', 'MesCertificateRead', 'MesDeviationManage', 'MesDeviationRead', 'MesQcManage', 'MesQcRead', 'MesRecipeManage', 'MesRecipeRead', 'MesTraceRead', 'MesWorkOrderManage', 'MesWorkOrderRead', 'NotificationTemplatesManage', 'NumberSequencesManage',
  'OfficialFormTemplatesManage', 'OrgEmployeesWrite', 'OrgStructureWrite', 'PhotosAdd', 'PhotosDelete', 'ProcurementLineRecord', 'ProcurementRequestDecide', 'ProcurementRequestRead',
  'ProcurementRequestWrite', 'ScheduledJobsManage', 'StockApprove', 'StockCountOrder', 'StockCountRecord', 'StockInspect', 'StockPost', 'StockQuickCount', 'StockRead', 'StockReconcile',
  'StockReverse', 'StockWithdraw', 'StockWorkbookApply', 'TasksReadAll', 'TasksReassignRouted', 'TenantSecurityManage', 'TimeCodesManage', 'ProcessBindingsManage',
]

export const NAV_ROLE_PERMISSIONS = {
  // `OutboundDestinationsManage` is a CORE atom, not a module atom (T-2597, pilot gap G14: the
  // per-tenant outbound allow-list). The matrix grants it to the tenant administrator, so the admin
  // screen carries it -- navVisibility.test.ts (N9) pins this set to the matrix, atom for atom.
  // (Role names are spelled out only in web/src/auth/access; a role name in a comment here trips
  // tests/guards/no-role-literals.spec.ts.)
  admin: [...ACCESS_FIXTURES.tenantAdmin.permissions, ...MODULE_ATOMS_TENANT_ADMIN, 'MyPreferencesSet', 'OutboundDestinationsManage'],
  storekeeper: [...ACCESS_FIXTURES.storekeeper.permissions, 'MyPreferencesSet'],
  worker: [...ACCESS_FIXTURES.taskWorker.permissions, 'MyPreferencesSet'],
  /** A custom role: the task atoms only. Not in the matrix, so no golden check beyond "every atom exists". */
  scoped: ['TasksRead', 'TasksComplete', 'EntitiesQuery'],
} as const

export type NavRole = keyof typeof NAV_ROLE_PERMISSIONS

/** Module ids the tenant of the role screens has installed (all registered modules). */
export const ALL_MODULE_IDS = ['exam', 'org', 'locations', 'codes', 'catalog_items', 'stock', 'assets', 'maintenance', 'hr']

/** T-3298: the answer of `GET /definitions/startable` on the role screens and in the walk (invented processes). Only a
 *  role holding the start permission asks for it. */
export const STARTABLE_SAMPLE = {
  items: [
    { name: 'leave_request', group: 'work', may_start: true, label: { en: 'Leave request', ru: 'Заявление на отпуск', kk: 'Демалысқа өтініш' } },
    { name: 'vendor_review', group: 'tenant_admin', may_start: false, label: { en: 'Supplier check', ru: 'Проверка поставщика', kk: 'Жеткізушіні тексеру' } },
  ],
  truncated: false,
}
