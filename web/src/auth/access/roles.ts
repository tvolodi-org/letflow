/**
 * The built-in role names, the same set as `@roles` in `lib/letflow/api/authorization.ex`
 * (tests/guards/role-set.spec.ts keeps the two equal). Role names may appear only inside this
 * directory (tests/guards/no-role-literals.spec.ts): the rest of the SPA asks `can(permission)`.
 */
export const ROLES = [
  'PLATFORM_ADMIN',
  'PROCESS_DESIGNER',
  'PROCESS_OPERATOR',
  'TASK_WORKER',
  'AGENT_RUNNER',
  'CANDIDATE',
  'TENANT_ADMIN',
  'TENANT_AUDITOR',
  'STOREKEEPER',
  'MES_OPERATOR',
  'MES_SHIFT_LEAD',
  'MES_QC_ANALYST',
  'MES_QA_RELEASER',
] as const

export type Role = (typeof ROLES)[number]

/** The group-bound role that makes its members tenant administrators (UI hint for the groups page). */
export const TENANT_ADMIN_ROLE: Role = 'TENANT_ADMIN'

/** The stock role (the asset register and the stock documents). */
export const STOREKEEPER_ROLE: Role = 'STOREKEEPER'

/** The task worker role (the tasks assigned to them or their groups). */
export const TASK_WORKER_ROLE: Role = 'TASK_WORKER'
