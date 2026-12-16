import type { DefinitionStatus, InstanceStatus, TaskStatus } from '@/types/api'

type InstanceListFilters = {
  status?: InstanceStatus[]
  definition_id?: string
  cursor?: string
  page_size?: number
}

type DefinitionListFilters = {
  status?: DefinitionStatus
  name?: string
  cursor?: string
  page_size?: number
}

type TaskListFilters = {
  status?: TaskStatus
  instance_id?: string
  assignee_ref?: string
  cursor?: string
  page_size?: number
}

/** SR-13 (T-4481): the narrowing and the order of the task list. The server owns them (T-4480), so
 *  they are part of the query key: another filter is another read. */
type TaskInboxFilters = {
  status?: TaskStatus
  filter?: 'me' | 'group' | 'all'
  sort?: string
  dir?: 'asc' | 'desc'
  cursor?: string
  page_size?: number
}

type AdminAuditFilters = {
  actor?: string
  resource_type?: string
  resource_id?: string
  from?: string
  to?: string
  cursor?: string
  page_size?: number
}

type EventFilters = {
  event_type?: string
  from?: string
  to?: string
}

function sortStatuses(statuses?: InstanceStatus[]): InstanceStatus[] | undefined {
  if (!statuses || statuses.length === 0) return undefined
  return [...statuses].sort()
}

/**
 * REQ-384 §7.1 — tenant-keyed query-cache isolation.
 *
 * Every group backed by per-tenant-schema or per-tenant-filtered data takes
 * the active tenant id as its FIRST argument and leads its key array with
 * `['tenant', tenantId, ...]` — React Query matches/invalidates by key-array
 * PREFIX, so the tenant id must lead, not trail, for a single
 * `removeQueries({ queryKey: ['tenant', tenantId] })` call (AuthProvider's
 * `switchTenant`, see `web/src/auth/AuthProvider.tsx`) to address exactly one
 * tenant's whole cache subtree in one call.
 *
 * Call sites should almost never call these builders directly with a
 * hand-supplied `tenantId` — use `useTenantScopedQueryKeys()`
 * (`web/src/api/useTenantScopedQueryKeys.ts`), which partially applies the
 * active tenant id from `useAuth()` so every call site keeps the exact same
 * calling shape it had before this requirement (`queryKeys.instances.list(filters)`
 * with no `tenantId` parameter at the call site). The raw, tenant-parameterized
 * builders below exist so that partial application, and only that, has one
 * place to do it.
 *
 * Groups that are NOT tenant-scoped (unchanged shape, no tenant prefix) are
 * `admin.tenants`/`admin.tenantDetail` (the public-schema `tenants` list
 * itself — platform-wide, not "this tenant's business data"), `onboarding`
 * (pre-authentication, no tenant session exists yet), `admin.health`/
 * `admin.metrics` (infrastructure liveness/Prometheus exposition, no tenant
 * dimension in the response shape at all), and `me` (REQ-384 §6.1 — the
 * membership list a user consults in order to switch, not data scoped to
 * whichever tenant happens to be active).
 */
/**
 * REQ-384 §7.3.1 — the whole-tenant-subtree prefix key `AuthProvider`'s
 * `switchTenant` cancels/removes on a switch: every tenant-scoped group's
 * own `.all(tenantId)` is `[...tenantRoot(tenantId), <group>]`, so removing
 * this one key removes every tenant-scoped group in a single prefix-matched
 * call.
 */
export function tenantRoot(tenantId: string) {
  return ['tenant', tenantId] as const
}

export const queryKeys = {
  instances: {
    all: (tenantId: string) => ['tenant', tenantId, 'instances'] as const,
    list: (tenantId: string, filters: InstanceListFilters) => [
      ...queryKeys.instances.all(tenantId),
      'list',
      {
        ...filters,
        status: sortStatuses(filters.status),
      },
    ] as const,
    detail: (tenantId: string, id: string) => [...queryKeys.instances.all(tenantId), 'detail', id] as const,
    events: (tenantId: string, id: string, filters?: EventFilters) =>
      [...queryKeys.instances.all(tenantId), 'events', id, filters ?? {}] as const,
    timeline: (tenantId: string, id: string, cursor: string | null, pageSize: number) =>
      [...queryKeys.instances.all(tenantId), 'timeline', id, cursor, pageSize] as const,
    /** T-1520: every timeline page of an instance (infinite query), for the diagram's path evidence. */
    timelineAll: (tenantId: string, id: string) => [...queryKeys.instances.all(tenantId), 'timeline-all', id] as const,
    /** T-1635: every NODE_ENTERED page of an instance (infinite query), for the replay screen. */
    nodeEntries: (tenantId: string, id: string) => [...queryKeys.instances.all(tenantId), 'node-entries', id] as const,
    attachments: (tenantId: string, instanceId: string) =>
      [...queryKeys.instances.all(tenantId), 'attachments', instanceId] as const,
    pins: (tenantId: string, instanceId: string) =>
      [...queryKeys.instances.all(tenantId), 'pins', instanceId] as const,
  },

  /** REQ-392 §5.2 — tenant-wide (not instance-scoped) storage-usage figure.
   *  A new top-level group, not nested under `instances`, since
   *  `Attachments.storage_summary/1` takes no `instance_id`. */
  attachments: {
    storageUsage: (tenantId: string) => ['tenant', tenantId, 'attachments', 'storage-usage'] as const,
  },

  stock: {
    all: (tenantId: string) => [...tenantRoot(tenantId), 'stock'] as const,
    postingRules: (tenantId: string) => [...queryKeys.stock.all(tenantId), 'posting-rules'] as const,
    balance: (tenantId: string, key: string) => [...queryKeys.stock.all(tenantId), 'negative-balance', key] as const,
  },

  definitions: {
    all: (tenantId: string) => ['tenant', tenantId, 'definitions'] as const,
    list: (tenantId: string, filters: DefinitionListFilters) =>
      [...queryKeys.definitions.all(tenantId), 'list', filters] as const,
    detail: (tenantId: string, id: string) => [...queryKeys.definitions.all(tenantId), 'detail', id] as const,
    active: (tenantId: string, name: string) => [...queryKeys.definitions.all(tenantId), 'active', name] as const,
    /** T-3298: under `all`, so activating or deprecating a process re-reads the side menu. */
    startable: (tenantId: string) => [...queryKeys.definitions.all(tenantId), 'startable'] as const,
    versions: (tenantId: string, name: string) => [...queryKeys.definitions.all(tenantId), 'versions', name] as const,
    search: (tenantId: string, query: string, page_size?: number, cursor?: string, status?: string) =>
      [...queryKeys.definitions.all(tenantId), 'search', query, page_size, cursor, status] as const,
  },

  tasks: {
    all: (tenantId: string) => ['tenant', tenantId, 'tasks'] as const,
    list: (tenantId: string, filters: TaskListFilters) => [...queryKeys.tasks.all(tenantId), 'list', filters] as const,
    detail: (tenantId: string, id: string) => [...queryKeys.tasks.all(tenantId), 'detail', id] as const,
    inbox: (tenantId: string) => [...queryKeys.tasks.all(tenantId), 'inbox'] as const,
    /** The narrowed / ordered inbox. `inbox/1` stays the prefix, so an invalidation of it reaches every variant. */
    inboxFiltered: (tenantId: string, filters: TaskInboxFilters) =>
      [...queryKeys.tasks.inbox(tenantId), filters] as const,
  },

  admin: {
    // Tenant-scoped admin sub-groups (per-tenant-schema/per-tenant-filtered data).
    audit: (tenantId: string, filters?: AdminAuditFilters) =>
      ['tenant', tenantId, 'admin', 'audit', filters ?? {}] as const,
    processMetrics: (tenantId: string, days: number) =>
      ['tenant', tenantId, 'admin', 'process-metrics', days] as const,
    groups: (tenantId: string) => ['tenant', tenantId, 'admin', 'groups'] as const,
    groupMembers: (tenantId: string, groupId: string) =>
      ['tenant', tenantId, 'admin', 'group-members', groupId] as const,
    tokens: (tenantId: string) => ['tenant', tenantId, 'admin', 'tokens'] as const,
    users: (tenantId: string, filters?: { search?: string; status?: string; cursor?: string; page_size?: number }) =>
      ['tenant', tenantId, 'admin', 'users', filters ?? {}] as const,
    userDetail: (tenantId: string, id: string) => ['tenant', tenantId, 'admin', 'user', id] as const,
    roles: (tenantId: string) => ['tenant', tenantId, 'admin', 'roles'] as const,
    roleGrants: (tenantId: string) => ['tenant', tenantId, 'admin', 'role-grants'] as const,
    services: (tenantId: string, filters?: { after_id?: string; limit?: number }) =>
      ['tenant', tenantId, 'admin', 'services', filters ?? {}] as const,

    // NOT tenant-scoped — public-schema `tenants` list / infra-liveness endpoints.
    // See this file's moduledoc for why these stay exempt.
    all: ['admin'] as const,
    health: () => [...queryKeys.admin.all, 'health'] as const,
    readiness: () => [...queryKeys.admin.all, 'readiness'] as const,
    backupStatus: () => [...queryKeys.admin.all, 'backup-status'] as const,
    metrics: () => [...queryKeys.admin.all, 'metrics'] as const,
    tenants: (filters?: {
      search?: string
      cursor?: string
      page_size?: number
      status?: 'active' | 'inactive'
      sort?: 'display_name' | 'slug' | 'idp_realm' | 'status' | 'created'
      direction?: 'asc' | 'desc'
    }) => [...queryKeys.admin.all, 'tenants', filters ?? {}] as const,
    tenantDetail: (slug: string) => [...queryKeys.admin.all, 'tenant', slug] as const,
  },

  dlq: {
    all: (tenantId: string) => ['tenant', tenantId, 'dlq'] as const,
    list: (
      tenantId: string,
      filters?: { search?: string; status?: string; source_type?: string; cursor?: string; page_size?: number },
    ) => [...queryKeys.dlq.all(tenantId), 'list', filters ?? {}] as const,
    detail: (tenantId: string, id: string) => [...queryKeys.dlq.all(tenantId), 'detail', id] as const,
  },

  webhooks: {
    all: (tenantId: string) => ['tenant', tenantId, 'webhooks'] as const,
    list: (tenantId: string) => [...queryKeys.webhooks.all(tenantId), 'list'] as const,
    detail: (tenantId: string, id: string) => [...queryKeys.webhooks.all(tenantId), 'detail', id] as const,
    deliveries: (tenantId: string, id: string, limit = 20) =>
      [...queryKeys.webhooks.all(tenantId), 'deliveries', id, limit] as const,
  },

  // NOT tenant-scoped — pre-authentication, no tenant session exists yet.
  onboarding: {
    all: ['onboarding'] as const,
    status: (id: string) => ['onboarding', 'status', id] as const,
    hostname: (h: string) => ['onboarding', 'hostname', h] as const,
  },

  promotions: {
    all: (tenantId: string) => ['tenant', tenantId, 'promotions'] as const,
    context: (tenantId: string, reviewId: string) => [...queryKeys.promotions.all(tenantId), 'context', reviewId] as const,
    /** REQ-398 §3.2 — same shape as `dlq.list`. */
    list: (tenantId: string, filters?: { status?: string; def_id?: string; def_type?: string; cursor?: string; page_size?: number }) =>
      [...queryKeys.promotions.all(tenantId), 'list', filters ?? {}] as const,
  },

  entities: {
    all: (tenantId: string) => ['tenant', tenantId, 'entities'] as const,
    definition: (tenantId: string, entityType: string) =>
      [...queryKeys.entities.all(tenantId), 'definition', entityType] as const,
    records: (tenantId: string, entityType: string, filters?: { cursor?: string; page_size?: number; filters?: unknown }) =>
      [...queryKeys.entities.all(tenantId), 'records', entityType, filters ?? {}] as const,
    /** REQ-393 browser-query screen — separate from `records` to avoid cache
     *  collisions with EntityCrudPage (different filter shape, no EXCLUDE_DELETED). */
    browserRecords: (
      tenantId: string,
      entityType: string,
      params?: { filters?: unknown; sort?: unknown; pageSize?: number; cursor?: string },
    ) => [...queryKeys.entities.all(tenantId), 'browser', entityType, params ?? {}] as const,
    /** REQ-556 saved list views of one entity type. */
    views: (tenantId: string, entityType: string) =>
      [...queryKeys.entities.all(tenantId), 'views', entityType] as const,
    /** REQ-634 saved report definitions of one entity type. */
    reports: (tenantId: string, entityType: string) =>
      [...queryKeys.entities.all(tenantId), 'reports', entityType] as const,
    /** T-1874 every saved report the caller may see, all entity types (Reports menu page). */
    reportsAll: (tenantId: string) => [...queryKeys.entities.all(tenantId), 'reports-all'] as const,
  },

  modules: {
    all: (tenantId: string) => ['tenant', tenantId, 'modules'] as const,
    list: (tenantId: string, filters?: { cursor?: string; page_size?: number }) =>
      [...queryKeys.modules.all(tenantId), 'list', filters ?? {}] as const,
    detail: (tenantId: string, moduleId: string, version: string) =>
      [...queryKeys.modules.all(tenantId), 'detail', moduleId, version] as const,
    shares: (tenantId: string, moduleId: string) => [...queryKeys.modules.all(tenantId), 'shares', moduleId] as const,
  },

  /** HR slice H2 (row W1): the order register of the HR module. Tenant-scoped like every other group:
   *  the tenant id leads the key and is only a cache part, never a request field. The Chief HR Officer
   *  list of H1 is gone (T-4555): the HR access is a role permission now, and its key lives with the
   *  other admin keys (admin.roleGrants). */
  hr: {
    all: (tenantId: string) => ['tenant', tenantId, 'hr'] as const,
    /** HR slice H1 (row W2): the employee cards of the tenant and the org options of the create form. */
    employees: (tenantId: string, filter: string) => [...queryKeys.hr.all(tenantId), 'employees', filter] as const,
    /** The prefix of every list of the employee cards: a change of a card invalidates the list whatever its
     *  filter is (the key of a list carries the filter). */
    employeesAll: (tenantId: string) => [...queryKeys.hr.all(tenantId), 'employees'] as const,
    employee: (tenantId: string, id: string) => [...queryKeys.hr.all(tenantId), 'employees', 'one', id] as const,
    employeeHistory: (tenantId: string, id: string) => [...queryKeys.hr.all(tenantId), 'employees', 'history', id] as const,
    /** HR slice H7 (row H7-3): the documents of one employee (the orders that name the employee or carry
     *  it in a line) and the kinds the company offers under "New document". */
    employeeDocuments: (tenantId: string, id: string) =>
      [...queryKeys.hr.all(tenantId), 'employees', 'documents', id] as const,
    /** HR slice H5 (row H5-6): the leave balance register of one card. */
    leaveBalance: (tenantId: string, id: string) => [...queryKeys.hr.all(tenantId), 'leave-balance', id] as const,
    orgUnits: (tenantId: string) => [...queryKeys.hr.all(tenantId), 'org-units'] as const,
    orgPositions: (tenantId: string) => [...queryKeys.hr.all(tenantId), 'org-positions'] as const,
    /** HR slice H1 (row W3): the signer periods of one company (the panel of the legal-entity record). */
    signers: (tenantId: string, legalEntityId: string) =>
      [...queryKeys.hr.all(tenantId), 'signers', legalEntityId] as const,
    /** HR slice H2 (row W1): the order register and one order of it. */
    orders: (tenantId: string, filters?: Record<string, string>) =>
      [...queryKeys.hr.all(tenantId), 'orders', filters ?? {}] as const,
    order: (tenantId: string, id: string) => [...queryKeys.hr.all(tenantId), 'orders', id] as const,
    /** HR slice H6 (row H6-4): the month sheet and its history. */
    timesheet: (tenantId: string, year: number, month: number) =>
      [...queryKeys.hr.all(tenantId), 'timesheet', year, month] as const,
    timesheetHistory: (tenantId: string, year: number, month: number) =>
      [...queryKeys.hr.all(tenantId), 'timesheet', year, month, 'history'] as const,
    /** HR slice H3 (row B8): the hirings list and one hiring with its five steps. */
    hirings: (tenantId: string) => [...queryKeys.hr.all(tenantId), 'hirings'] as const,
    hiring: (tenantId: string, id: string) => [...queryKeys.hr.all(tenantId), 'hirings', id] as const,
    /** The org units and positions the application form of the hiring offers (row B8). */
    orgRefs: (tenantId: string) => [...queryKeys.hr.all(tenantId), 'org-refs'] as const,
    /** HR slice H3 (row B10): the two registers of the hiring (the contracts and the assignments);
     *  the period filter is part of the key. */
    registers: (tenantId: string, tab: string, from: string, to: string) =>
      [...queryKeys.hr.all(tenantId), 'registers', tab, from, to] as const,
  },

  /** HR slice 5 (T-4402): the tenant's table of the kinds of time (a tenant table, schema-per-tenant). */
  timeCodes: {
    all: (tenantId: string) => ['tenant', tenantId, 'time-codes'] as const,
    list: (tenantId: string) => [...queryKeys.timeCodes.all(tenantId), 'list'] as const,
  },

  help: {
    all: (tenantId: string) => ['tenant', tenantId, 'help'] as const,
    /** REQ-366 §2.2 — one key per (screenId, processDefinitionId) pair
     *  `useHelpContent` resolves. */
    resolved: (tenantId: string, screenId: string, processDefinitionId: string | null) =>
      [...queryKeys.help.all(tenantId), 'resolved', screenId, processDefinitionId] as const,
  },

  exam: {
    all: (tenantId: string) => ['tenant', tenantId, 'exam'] as const,
    session: (tenantId: string, sessionId: string) => [...queryKeys.exam.all(tenantId), 'session', sessionId] as const,
    /** ExamListPage's own list key (REQ-338) — deliberately not
     *  `queryKeys.entities.records(...)`: that group is REQ-336's own
     *  addition and REQ-338 does not depend on REQ-336 (see
     *  web/src/api/exam.ts's own moduledoc). */
    list: (tenantId: string, filters?: { page_size?: number }) =>
      [...queryKeys.exam.all(tenantId), 'list', filters ?? {}] as const,
    /** ExamMyResultsPage's key (GH 3321): the caller's own finished sessions, per page. */
    mine: (tenantId: string, filters?: { cursor?: string | null; page_size?: number }) =>
      [...queryKeys.exam.all(tenantId), 'mine', filters ?? {}] as const,
  },

  /** REQ-375 §3.1 — platform migration rollout console. */
  platformMigrations: {
    all: (tenantId: string) => ['tenant', tenantId, 'platform-migrations'] as const,
    status: (tenantId: string, rolloutId: string) => [...queryKeys.platformMigrations.all(tenantId), 'status', rolloutId] as const,
  },

  /** T-1660 — platform module rollout operator screen. */
  moduleRollouts: {
    all: (tenantId: string) => ['tenant', tenantId, 'module-rollouts'] as const,
    list: (tenantId: string) => [...queryKeys.moduleRollouts.all(tenantId), 'list'] as const,
    status: (tenantId: string, rolloutId: string) => [...queryKeys.moduleRollouts.all(tenantId), 'status', rolloutId] as const,
  },

  /** T-2007 — owner inbox of problem reports (platform screen). */
  problemReportsInbox: {
    all: (tenantId: string) => ['tenant', tenantId, 'problem-reports-inbox'] as const,
    lists: (tenantId: string) => [...queryKeys.problemReportsInbox.all(tenantId), 'list'] as const,
    list: (tenantId: string, status: string) => [...queryKeys.problemReportsInbox.lists(tenantId), status] as const,
    detail: (tenantId: string, id: string) => [...queryKeys.problemReportsInbox.all(tenantId), 'detail', id] as const,
    /** T-2015 — blob URL for one problem-report image (platform screen). */
    image: (tenantId: string, reportId: string, imageId: string) =>
      [...queryKeys.problemReportsInbox.all(tenantId), 'image', reportId, imageId] as const,
  },

  /** REQ-381 design §3.2 — solution-pack update review/apply screen. */
  solutionPackUpdate: {
    all: (tenantId: string) => ['tenant', tenantId, 'solutionPackUpdate'] as const,
    review: (tenantId: string, packId: string, targetVersion: string) =>
      [...queryKeys.solutionPackUpdate.all(tenantId), 'review', packId, targetVersion] as const,
  },

  /** REQ-631 — per-tenant solution-pack overrides screen. */
  solutionPackOverrides: {
    all: (tenantId: string) => ['tenant', tenantId, 'solutionPackOverrides'] as const,
    list: (tenantId: string, packId: string) =>
      [...queryKeys.solutionPackOverrides.all(tenantId), packId] as const,
  },

  /** REQ-377 §3.2 — operator-facing history-retirement screen. */
  eventRetention: {
    all: (tenantId: string) => ['tenant', tenantId, 'event-retention'] as const,
    summary: (tenantId: string) => [...queryKeys.eventRetention.all(tenantId), 'summary'] as const,
    retirement: (tenantId: string, id: string) => [...queryKeys.eventRetention.all(tenantId), 'retirement', id] as const,
  },

  /** REQ-614 — print-template override authoring screen. */
  printOverrides: {
    all: (tenantId: string) => ['tenant', tenantId, 'print-overrides'] as const,
    list: (tenantId: string, filters?: Record<string, unknown>) =>
      [...queryKeys.printOverrides.all(tenantId), 'list', filters ?? {}] as const,
    detail: (tenantId: string, id: string) => [...queryKeys.printOverrides.all(tenantId), 'detail', id] as const,
  },

  /** REQ-827 — currency directory. */
  currencies: {
    all: (tenantId: string) => ['tenant', tenantId, 'currencies'] as const,
    list: (tenantId: string) => [...queryKeys.currencies.all(tenantId), 'list'] as const,
  },

  /** BP-DESIGNER-19 — integration mappings admin screen. */
  integrationMappings: {
    all: (tenantId: string) => ['tenant', tenantId, 'integration-mappings'] as const,
    list: (tenantId: string) => [...queryKeys.integrationMappings.all(tenantId), 'list'] as const,
  },

  /** T-1989 — four-eyes switch (approval rules) admin screen. */
  approvalRules: {
    all: (tenantId: string) => ['tenant', tenantId, 'approval-rules'] as const,
    list: (tenantId: string) => [...queryKeys.approvalRules.all(tenantId), 'list'] as const,
  },

  /** BP-PLATFORM-39 part C — approval routes admin screen. */
  approvalRoutes: {
    all: (tenantId: string) => ['tenant', tenantId, 'approval-routes'] as const,
    list: (tenantId: string) => [...queryKeys.approvalRoutes.all(tenantId), 'list'] as const,
    userSearch: (tenantId: string, search: string) => [...queryKeys.approvalRoutes.all(tenantId), 'user-search', search] as const,
    user: (tenantId: string, id: string) => [...queryKeys.approvalRoutes.all(tenantId), 'user', id] as const,
  },

  /** BP-DESIGNER-20 — scheduled jobs admin screen. */
  scheduledJobs: {
    all: (tenantId: string) => ['tenant', tenantId, 'scheduled-jobs'] as const,
    list: (tenantId: string) => [...queryKeys.scheduledJobs.all(tenantId), 'list'] as const,
  },

  /** REQ-839 — negative balance switch (ledger settings) admin screen. */
  ledgerSettings: {
    all: (tenantId: string) => ['tenant', tenantId, 'ledger-settings'] as const,
    list: (tenantId: string) => [...queryKeys.ledgerSettings.all(tenantId), 'list'] as const,
  },

  /** T-3813 — number sequence definitions (BP-TENANT-ADMIN-29). */
  numberSequences: {
    all: (tenantId: string) => ['tenant', tenantId, 'number-sequences'] as const,
    list: (tenantId: string) => [...queryKeys.numberSequences.all(tenantId), 'list'] as const,
  },

  /** T-2599 (pilot gap G5a) — the compiled platform function catalogue the designer's picker reads. Tenant-scoped:
   *  the platform family is visible only in the platform tenant (INV-10), so the answer differs per tenant. */
  platformFunctions: {
    all: (tenantId: string) => ['tenant', tenantId, 'platform-functions'] as const,
    list: (tenantId: string) => [...queryKeys.platformFunctions.all(tenantId), 'list'] as const,
  },

  /** T-2600 (pilot gap G5b) — the compiled notification template catalogue the designer's template picker
   *  reads. Tenant-scoped: the read is a route of the tenant, so the answer is dropped when the tenant
   *  changes. */
  notificationTemplates: {
    all: (tenantId: string) => ['tenant', tenantId, 'notification-templates'] as const,
    catalogue: (tenantId: string) => [...queryKeys.notificationTemplates.all(tenantId), 'catalogue'] as const,
    list: (tenantId: string) => [...queryKeys.notificationTemplates.all(tenantId), 'list'] as const,
  },

  /** T-1983 — official-form templates admin screen. */
  officialFormTemplates: {
    all: (tenantId: string) => ['tenant', tenantId, 'official-form-templates'] as const,
    list: (tenantId: string) => [...queryKeys.officialFormTemplates.all(tenantId), 'list'] as const,
    fields: (tenantId: string, form: string) => [...queryKeys.officialFormTemplates.all(tenantId), 'fields', form] as const,
  },

  /** REQ-384 §6.1 — the membership list a user consults in order to switch.
   *  Deliberately NOT tenant-scoped — see this file's moduledoc. */
  me: {
    all: ['me'] as const,
    memberships: () => [...queryKeys.me.all, 'memberships'] as const,
    /** REQ-406 — installed-module list is tenant-scoped because it exposes
     *  per-tenant business data, even though the route lives under /me. */
    modules: (tenantId: string) => ['tenant', tenantId, 'me', 'modules'] as const,
    /** T-4630 — the side-menu records; under the modules key, so an install or uninstall refetches them too. */
    menu: (tenantId: string) => ['tenant', tenantId, 'me', 'modules', 'menu'] as const,
    /** T-1391 — the user's preferences and the effective values; tenant-scoped (tenant defaults are tenant data). */
    preferences: (tenantId: string) => ['tenant', tenantId, 'me', 'preferences'] as const,
    /** T-2403 — the tenant's own app_name and timezone (GET /tenant/settings); tenant-scoped. */
    tenantSettings: (tenantId: string) => ['tenant', tenantId, 'me', 'tenant-settings'] as const,
    /** T-1561 — the user's in-app notification list (the bell); tenant-scoped. */
    notifications: (tenantId: string) => ['tenant', tenantId, 'me', 'notifications'] as const,
    /** REQ-872 — the caller's own problem reports (My reports); tenant-scoped. */
    problemReports: (tenantId: string) => ['tenant', tenantId, 'me', 'problem-reports'] as const,
  },
}
