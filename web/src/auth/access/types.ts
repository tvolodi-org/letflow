/** Shapes of the access module. The server (GET /api/v1/me/access) is the only source of truth. */

/** Permission atoms the server reports (`Letflow.Api.Authorization`), as strings. */
export type Permission = string

/** The permissions the SPA names, so call sites carry no string literals and typos fail type-check.
 *  Module permissions (e.g. the exam module's) are not core permissions and are plain strings. */
export const P = {
  InstancesRead: 'InstancesRead',
  InstancesStart: 'InstancesStart',
  InstancesCancel: 'InstancesCancel',
  TasksRead: 'TasksRead',
  TasksAssign: 'TasksAssign',
  TasksComplete: 'TasksComplete',
  DefinitionsRead: 'DefinitionsRead',
  DefinitionsWrite: 'DefinitionsWrite',
  DefinitionsRollback: 'DefinitionsRollback',
  PromotionsRead: 'PromotionsRead',
  PromotionsManage: 'PromotionsManage',
  DlqOperate: 'DlqOperate',
  DocumentPrintTemplatesManage: 'DocumentPrintTemplatesManage',
  NotificationTemplatesManage: 'NotificationTemplatesManage',
  WebhooksManage: 'WebhooksManage',
  UsersGroupsRolesManage: 'UsersGroupsRolesManage',
  TokensManage: 'TokensManage',
  AuditRead: 'AuditRead',
  MetricsRead: 'MetricsRead',
  TenantsManage: 'TenantsManage',
  PlatformServicesManage: 'PlatformServicesManage',
  ModuleRolloutsManage: 'ModuleRolloutsManage',
  ProblemReportsManage: 'ProblemReportsManage',
  ModulesManage: 'ModulesManage',
  TenantSettingsManage: 'TenantSettingsManage',
  EntitiesDefinitionsRead: 'EntitiesDefinitionsRead',
  EntitiesRecordsWrite: 'EntitiesRecordsWrite',
  EntitiesRecordsImport: 'EntitiesRecordsImport',
  /** The wide import grant (roles stage 0 S0-1, decision 0081 D4): a holder may load the
   *  module-managed types (items, units, org data) from a file, not the opening lines only.
   *  Read in-handler by the import route; TENANT_ADMIN and PLATFORM_ADMIN hold it. */
  EntitiesRecordsImportAnyType: 'EntitiesRecordsImportAnyType',
  EntitiesRecordsExport: 'EntitiesRecordsExport',
  EntitiesViewsManage: 'EntitiesViewsManage',
  EntitiesQuery: 'EntitiesQuery',
  EntitiesAggregate: 'EntitiesAggregate',
  SolutionOverridesManage: 'SolutionOverridesManage',
  CurrenciesManage: 'CurrenciesManage',
  IntegrationMappingsManage: 'IntegrationMappingsManage',
  ApprovalRulesManage: 'ApprovalRulesManage',
  ApprovalRoutesManage: 'ApprovalRoutesManage',
  /** Process binding B8 (T-4881): bind a tenant copy to a module's standard process. */
  ProcessBindingsManage: 'ProcessBindingsManage',
  ScheduledJobsManage: 'ScheduledJobsManage',
  LedgerSettingsManage: 'LedgerSettingsManage',
  NumberSequencesManage: 'NumberSequencesManage',
  OfficialFormTemplatesManage: 'OfficialFormTemplatesManage',
  /** HR slice 5 (T-4402): the tenant's table of the kinds of time (the routes of `Letflow.Routers.TimeCodes`). */
  TimeCodesManage: 'TimeCodesManage',
} as const

/** Body of GET /api/v1/me/access. */
export interface AccessInfo {
  roles: string[]
  permissions: string[]
  platform_tenant: boolean
  /** The caller's tenant user record id; optional so an older server still type-checks. */
  user_id?: string
}

export type AccessState =
  | { status: 'loading' }
  | { status: 'error'; error: unknown; retry: () => void }
  | { status: 'ready'; info: AccessInfo }
