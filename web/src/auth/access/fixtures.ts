/**
 * Test fixtures for the access module: one `AccessInfo` per built-in role, shaped like the
 * body of GET /api/v1/me/access. The permission lists are copied from the grant matrix
 * (`Letflow.Api.Authorization`, `has_permission_in_scope?/3` per role; `platform_tenant` is true
 * only for the platform admin). Drift against the matrix is not tested in this slice.
 *
 * This is one of the few files allowed to name a role (tests/guards/no-role-literals.spec.ts).
 * Other tests pick a fixture by key and never write a role name.
 */

import type { AccessInfo, AccessState } from './types'

const platformAdmin: AccessInfo = {
  roles: ['PLATFORM_ADMIN'],
  platform_tenant: true,
  permissions: [
    'AttachmentLinksIssue',
    'AttachmentsManage',
    'AttachmentsRead',
    'AuditRead',
    'DefinitionsRead',
    'DefinitionsRollback',
    'DefinitionsWrite',
    'DlqOperate',
    'DocumentPrintTemplatesManage',
    'EntitiesAggregate',
    'EntitiesAttachmentsManage',
    'EntitiesAttachmentsRead',
    'EntitiesDefinitionsRead',
    'EntitiesDefinitionsWrite',
    'EntitiesQuery',
    'EntitiesRecordsExport',
    'EntitiesRecordsExportUnredacted',
    'EntitiesRecordsImport',
    'EntitiesRecordsWrite',
    'EntitiesRestrictionsManage',
    'HelpRead',
    'InstancesAdvanceTimer',
    'InstancesCancel',
    'InstancesRead',
    'InstancesStart',
    'MembershipsRead',
    'MetricsRead',
    'ModuleRolloutsManage',
    'ModulesManage',
    'MyAccessRead',
    'MyModulesRead',
    'PlatformServicesManage',
    'ProblemReportsManage',
    'PromotionsManage',
    'PromotionsRead',
    'PublicReadHandlesIssue',
    'RolesManage',
    'ScriptsPublish',
    'ScriptsWrite',
    'SolutionOverridesManage',
    'TasksAssign',
    'TasksComplete',
    'TasksRead',
    'TenantSettingsManage',
    'TenantsManage',
    'TokensManage',
    'UsersGroupsRolesManage',
    'WebhooksManage',
    'CurrenciesManage',
    'IntegrationMappingsManage',
  ],
}

const designer: AccessInfo = {
  roles: ['PROCESS_DESIGNER'],
  platform_tenant: false,
  permissions: [
    'AttachmentLinksIssue',
    'AttachmentsRead',
    'DefinitionsRead',
    'DefinitionsWrite',
    'EntitiesAggregate',
    'EntitiesAttachmentsRead',
    'EntitiesDefinitionsRead',
    'EntitiesDefinitionsWrite',
    'EntitiesQuery',
    'HelpRead',
    'InstancesRead',
    'InstancesStart',
    'MembershipsRead',
    'MyAccessRead',
    'MyModulesRead',
    'RolesManage',
    'ScriptsWrite',
    'TasksRead',
  ],
}

const operator: AccessInfo = {
  roles: ['PROCESS_OPERATOR'],
  platform_tenant: false,
  permissions: [
    'AttachmentLinksIssue',
    'AttachmentsManage',
    'AttachmentsRead',
    'AuditRead',
    'DefinitionsRead',
    'DlqOperate',
    'EntitiesAggregate',
    'EntitiesAttachmentsManage',
    'EntitiesAttachmentsRead',
    'EntitiesDefinitionsRead',
    'EntitiesQuery',
    'EntitiesRecordsWrite',
    'HelpRead',
    'InstancesAdvanceTimer',
    'InstancesCancel',
    'InstancesRead',
    'InstancesStart',
    'MembershipsRead',
    'MetricsRead',
    'MyAccessRead',
    'MyModulesRead',
    'TasksAssign',
    'TasksComplete',
    'TasksRead',
    'WebhooksManage',
  ],
}

const taskWorker: AccessInfo = {
  roles: ['TASK_WORKER'],
  platform_tenant: false,
  permissions: [
    'AttachmentLinksIssue',
    'AttachmentsRead',
    'DefinitionsRead',
    'EntitiesAggregate',
    'EntitiesAttachmentsRead',
    'EntitiesDefinitionsRead',
    'EntitiesQuery',
    'HelpRead',
    'InstancesRead',
    'MembershipsRead',
    'MyAccessRead',
    'MyModulesRead',
    'TasksComplete',
    'TasksRead',
    'TasksWorkInScope',
  ],
}

const agentRunner: AccessInfo = {
  roles: ['AGENT_RUNNER'],
  platform_tenant: false,
  permissions: [
    'HelpRead',
    'MembershipsRead',
    'MyAccessRead',
    'MyModulesRead',
  ],
}

const candidate: AccessInfo = {
  roles: ['CANDIDATE'],
  platform_tenant: false,
  permissions: [
    'MyAccessRead',
    'MyModulesRead',
  ],
}

const tenantAdmin: AccessInfo = {
  roles: ['TENANT_ADMIN'],
  platform_tenant: false,
  permissions: [
    'AttachmentLinksIssue',
    'AttachmentsManage',
    'AttachmentsRead',
    'AuditRead',
    'DefinitionsRead',
    'DefinitionsRollback',
    'DefinitionsWrite',
    'DlqOperate',
    'DocumentPrintTemplatesManage',
    'EntitiesAggregate',
    'EntitiesAttachmentsManage',
    'EntitiesAttachmentsRead',
    'EntitiesDefinitionsRead',
    'EntitiesDefinitionsWrite',
    'EntitiesQuery',
    'EntitiesRecordsExport',
    'EntitiesRecordsExportUnredacted',
    'EntitiesRecordsImport',
    'EntitiesRecordsWrite',
    'EntitiesRestrictionsManage',
    'HelpRead',
    'InstancesAdvanceTimer',
    'InstancesCancel',
    'InstancesRead',
    'InstancesStart',
    'MembershipsRead',
    'MetricsRead',
    'ModulesManage',
    'MyAccessRead',
    'MyModulesRead',
    'PromotionsManage',
    'PromotionsRead',
    'PublicReadHandlesIssue',
    'RolesManage',
    'ScriptsPublish',
    'ScriptsWrite',
    'SolutionOverridesManage',
    'TasksAssign',
    'TasksComplete',
    'TasksRead',
    'TenantSettingsManage',
    'TokensManage',
    'UsersGroupsRolesManage',
    'WebhooksManage',
  ],
}

const auditor: AccessInfo = {
  roles: ['TENANT_AUDITOR'],
  platform_tenant: false,
  permissions: [
    'AttachmentsRead',
    'AuditRead',
    'DefinitionsRead',
    'EntitiesAggregate',
    'EntitiesAttachmentsRead',
    'EntitiesDefinitionsRead',
    'EntitiesQuery',
    'HelpRead',
    'InstancesRead',
    'MembershipsRead',
    'MetricsRead',
    'MyAccessRead',
    'MyModulesRead',
    'PromotionsRead',
    'TasksRead',
  ],
}

const storekeeper: AccessInfo = {
  roles: ['STOREKEEPER'],
  platform_tenant: false,
  permissions: [
    'EntitiesDefinitionsRead',
    'EntitiesQuery',
    'EntitiesRecordsImport',
    'HelpRead',
    'MembershipsRead',
    'MyAccessRead',
    'MyModulesRead',
    'TasksComplete',
    'TasksRead',
  ],
}

/** What the modules add to the fixtures above: each module lists its own permissions per fixture in
 *  `web/src/modules/<id>/accessFixtures.json`, found by name, so a new module adds no line to this file.
 *  Test data only: nothing of the production bundle imports this file. */
export type ModuleAccessFixtures = Partial<Record<AccessFixtureName, readonly string[]>>

interface NodeBuiltins {
  getBuiltinModule(id: 'fs'): {
    readdirSync(path: URL): string[]
    existsSync(path: URL): boolean
    readFileSync(path: URL, encoding: 'utf8'): string
  }
}

function loadModuleFixtures(): ModuleAccessFixtures[] {
  try {
    // Vite (vitest, the dev harness) replaces this call with the files themselves.
    return Object.values(
      import.meta.glob<ModuleAccessFixtures>('../../modules/*/accessFixtures.json', { eager: true, import: 'default' }),
    )
  } catch (error) {
    // Playwright loads this file in plain Node (tests/e2e/helpers.ts), where there is no glob: read the same files.
    const node = (globalThis as { process?: NodeBuiltins }).process
    if (!node) throw error
    const fs = node.getBuiltinModule('fs')
    const root = new URL('../../modules/', import.meta.url)
    return fs
      .readdirSync(root)
      .sort()
      .map((id) => new URL(`${id}/accessFixtures.json`, root))
      .filter((file) => fs.existsSync(file))
      .map((file) => JSON.parse(fs.readFileSync(file, 'utf8')) as ModuleAccessFixtures)
  }
}

const moduleFixtures = loadModuleFixtures()

function withModulePermissions(name: AccessFixtureName, core: AccessInfo): AccessInfo {
  const added = moduleFixtures.flatMap((file) => file[name] ?? [])
  return added.length === 0 ? core : { ...core, permissions: [...core.permissions, ...added] }
}

const CORE_FIXTURES = {
  platformAdmin,
  designer,
  operator,
  taskWorker,
  agentRunner,
  candidate,
  tenantAdmin,
  auditor,
  storekeeper,
} as const satisfies Record<string, AccessInfo>

export type AccessFixtureName = keyof typeof CORE_FIXTURES

export const ACCESS_FIXTURES = Object.fromEntries(
  Object.entries(CORE_FIXTURES).map(([name, info]) => [name, withModulePermissions(name as AccessFixtureName, info)]),
) as Record<AccessFixtureName, AccessInfo>

/** `userId` stands for the caller's tenant user record id (`user_id` of GET /me/access). */
export function accessState(name: AccessFixtureName, userId?: string): AccessState {
  return { status: 'ready', info: userId ? { ...ACCESS_FIXTURES[name], user_id: userId } : ACCESS_FIXTURES[name] }
}

export const LOADING_STATE: AccessState = { status: 'loading' }

export const ERROR_STATE: AccessState = { status: 'error', error: new Error('access failed'), retry: () => {} }
