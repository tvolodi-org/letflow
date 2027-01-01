// @vitest-environment jsdom
/**
 * T-1522 / D-114(1): the role-based sidebar. The visible entries are computed by `visibleNavGroups` from the
 * entries' own `permission` and the user's permission set. The sets come from the server's effective permission
 * matrix (priv/permission_matrix/: core.golden and modules/<id>.golden), not from a hand-kept list. A role is picked by
 * its access fixture key; no role name is written here (no-role-literals guard).
 */
import { readFileSync, readdirSync } from 'node:fs'
import { join } from 'node:path'
import { describe, expect, it } from 'vitest'
import { ACCESS_FIXTURES, type AccessFixtureName } from '@/auth/access/fixtures'
import { NAV_GROUPS, NAV_ITEMS, TENANT_ADMIN_GROUPS, tenantAdminGroupRecords } from '../AppShell'
import { buildNavTree, type NavTreeNode } from '../NavTree'
import { visibleNavGroups } from '../navVisibility'
import { NAV_ROLE_PERMISSIONS } from '@/dev/harness/navRoleAccess'
import { REGISTERED_MODULES, getImportTypesFor } from '@/modules/registry'
import { ALL_BASELINE_ITEMS } from '@/test-utils/menuBaseline'

const GOLDEN_DIR = join(__dirname, '..', '..', '..', '..', '..', 'priv', 'permission_matrix')
const GOLDEN = [
  join(GOLDEN_DIR, 'core.golden'),
  ...readdirSync(join(GOLDEN_DIR, 'modules'))
    .filter((name) => name.endsWith('.golden'))
    .sort()
    .map((name) => join(GOLDEN_DIR, 'modules', name)),
]
  .map((path) => readFileSync(path, 'utf8'))
  .join('\n')

/** role -> permissions allowed, and every permission atom of the matrix. */
function parseGolden(text: string) {
  const byRole: Record<string, Set<string>> = {}
  const atoms = new Set<string>()
  for (const line of text.split(/\r?\n/)) {
    if (!line || line.startsWith('#')) continue
    const [role, permission, allowed] = line.split(' ')
    atoms.add(permission)
    byRole[role] ??= new Set()
    if (allowed === 'true') byRole[role].add(permission)
  }
  return { byRole, atoms }
}
const golden = parseGolden(GOLDEN)

const ALL_INSTALLED = REGISTERED_MODULES.map((m) => ({ module_id: m.id, version: '1' }))

function setFor(fixture: AccessFixtureName): Set<string> {
  return golden.byRole[ACCESS_FIXTURES[fixture].roles[0]]
}

function view(permissions: Set<string>, isPlatformTenant = false, importTypeCount?: number) {
  const can = (p: string) => permissions.has(p)
  const importTypes = getImportTypesFor(ALL_INSTALLED, can)
  const groups = visibleNavGroups({
    groups: NAV_GROUPS,
    items: NAV_ITEMS,
    moduleItems: ALL_BASELINE_ITEMS,
    can,
    isPlatformTenant,
    importTypeCount: importTypeCount ?? importTypes.length,
  })
  return {
    groups: groups.map((g) => g.id),
    groupLabels: groups.map((g) => g.label),
    labels: groups.flatMap((g) => g.items.map((i) => i.label)),
    importTypes: importTypes.map((t) => t.entityType),
    items: groups.flatMap((g) => g.items),
    byGroup: Object.fromEntries(groups.map((g) => [g.id, g.items.map((i) => i.label)])),
    // REQ-945: the tree of the section Company administration, drawn from the same items.
    tree: buildNavTree(groups.find((g) => g.id === 'tenantAdmin')?.items ?? [], tenantAdminGroupRecords('en')),
  }
}

/** The names of the groups the drawn tree shows. */
function groupNames(tree: NavTreeNode[]): string[] {
  return tree.filter((n) => n.kind === 'group').map((n) => (n.kind === 'group' ? n.group.label : ''))
}

/** The items under a group of the drawn tree, by the name of the group (empty when the group is not drawn). */
function under(tree: NavTreeNode[], name: string): string[] {
  const node = tree.find((n) => n.kind === 'group' && n.group.label === name)
  if (node == null || node.kind !== 'group') return []
  return node.children.map((c) => (c.kind === 'item' ? c.item.label : c.group.label))
}

describe('role-based sidebar (golden-backed)', () => {
  it('N1 tenant admin: every tenant entry, work and company administration groups, all eleven import types', () => {
    const v = view(setFor('tenantAdmin'))
    expect(v.groups).toEqual(['work', 'tenantAdmin'])
    // T-4512: the group of the company's own tools reads 'Company administration' in English, not
    // 'Tenant administration' (which reads as the administration of every tenant).
    expect(v.groupLabels).toEqual(['Work', 'Company administration'])
    expect(v.labels).toEqual([
      'Running processes', 'My Tasks', 'Business processes', 'Reports', 'Exams', 'Question Bank', 'Grading', 'Exam builder',
      'Legal companies', 'Sites', 'Departments', 'Positions', 'Employees', 'Storage places', 'Storage place links',
      'Codes', 'Items', 'Lots', 'Stock documents', 'Balances', 'Movements', 'Counts', 'Low stock', 'Conclusions', 'Quick count',
      'Asset cards', 'Asset documents', 'Asset balances', 'Asset movements', 'Asset counts', 'Asset settings',
      'Maintenance requests', 'Maintenance orders', 'Maintenance calendar', 'My maintenance orders',
      'Equipment classes', 'Maintenance plans', 'Maintenance settings',
      'Purchase requests',
      'Users', 'Groups', 'Approval rules', 'Approval routes',
      'Print Templates', 'Notification templates', 'Official forms', 'Negative balances', 'Number sequences',
      'Currencies', 'Dictionaries', 'Time codes', 'Import data',
      'Webhooks', 'Tokens', 'Integration mappings',
      'Audit', 'Process metrics', 'Scheduled jobs', 'Module lifecycle', 'Metrics', 'Solution Packs',
    ])
    expect(v.importTypes).toEqual([
      'org_unit', 'org_position', 'org_employee', 'location_node',
      'catalog_uom', 'catalog_item', 'catalog_counterparty', 'catalog_lot', 'stock_opening_line',
      'assets_card', 'assets_opening_line',
    ])
  })

  it('N1b T-4513: the company administrator sees no platform tool and no Platform group', () => {
    const v = view(setFor('tenantAdmin'))
    // The company's administration group holds only the company's own tools. Promotion Reviews (a
    // definition promoted from one tenant to another) and DLQ (the failed-message queue) are tools of
    // the platform, so they need the platform tenant (owner, 12 Dec 2026) and a company administrator
    // sees neither of them.
    expect(v.labels).not.toContain('Promotion Reviews')
    expect(v.labels).not.toContain('DLQ')
    expect(v.byGroup.tenantAdmin).not.toContain('Promotion Reviews')
    expect(v.byGroup.tenantAdmin).not.toContain('DLQ')
    expect(v.groups).not.toContain('platform')
    expect(v.byGroup.platform).toBeUndefined()
  })

  it('N2 storekeeper: stock screens, Quick count and My Tasks; Import data with exactly stock_opening_line; no org/users entry', () => {
    const v = view(setFor('storekeeper'))
    expect(v.groups).toEqual(['work', 'tenantAdmin'])
    // T-2239: Quick count is a storekeeper entry (StockQuickCount), the Excel load is not (StockWorkbookApply)
    // REQ-780: the codes entry follows CodesRead, which the storekeeper holds
    expect(v.labels).toEqual(['My Tasks', 'Reports', 'Codes', 'Items', 'Stock documents', 'Balances', 'Movements', 'Counts', 'Low stock', 'Conclusions', 'Quick count', 'My maintenance orders', 'Import data'])
    expect(v.importTypes).toEqual(['stock_opening_line'])
  })

  it('N2b a role holding the import permission but no type permission loses Import data', () => {
    const v = view(new Set(['EntitiesRecordsImport', 'TasksRead']))
    // REQ-899: My maintenance orders needs TasksRead only (module nav item)
    expect(v.labels).toEqual(['My Tasks', 'My maintenance orders'])
    expect(v.importTypes).toEqual([])
  })

  it('N3 task worker: only the Work group with Instances, My Tasks, Definitions, Reports', () => {
    const v = view(setFor('taskWorker'))
    expect(v.groups).toEqual(['work'])
    expect(v.groupLabels).toEqual(['Work'])
    expect(v.labels).toEqual(['Running processes', 'My Tasks', 'Business processes', 'Reports', 'My maintenance orders'])
  })

  it('N4 scoped users (custom permission sets): exactly the entries their atoms allow', () => {
    expect(view(new Set(['TasksRead', 'TasksComplete', 'EntitiesQuery'])).labels).toEqual(['My Tasks', 'Reports', 'My maintenance orders'])
    // T-1874: the Reports entry is permission-based: without EntitiesQuery it is absent
    expect(view(new Set(['TasksRead'])).labels).not.toContain('Reports')
    expect(view(new Set(['StockRead'])).labels).toEqual(['Items', 'Stock documents', 'Balances', 'Movements', 'Counts', 'Low stock', 'Conclusions'])
    expect(view(new Set()).labels).toEqual([])
  })

  it('N5 a group with no visible entry is hidden', () => {
    const v = view(new Set(['TasksRead']))
    expect(v.groups).toEqual(['work'])
  })

  it('N6 while access is loading or failed (can is false) nothing gated shows', () => {
    const v = view(new Set())
    expect(v.groups).toEqual([])
    expect(v.labels).toEqual([])
  })

  it('N6b platform-only entries need the platform tenant as well as the permission', () => {
    const perms = setFor('platformAdmin')
    expect(view(perms, false).groups).not.toContain('platform')
    expect(view(perms, true).groups).toContain('platform')
    // T-4512: the company group of the platform company reads 'Company administration' too.
    expect(view(perms, true).groupLabels).toEqual(['Work', 'Company administration', 'Platform'])
    // T-4513: the two tools that moved into the platform group are in it for the platform operator.
    const v = view(perms, true)
    expect(v.byGroup.platform).toContain('Promotion Reviews')
    expect(v.byGroup.platform).toContain('DLQ')
    expect(v.byGroup.tenantAdmin).not.toContain('Promotion Reviews')
    expect(v.byGroup.tenantAdmin).not.toContain('DLQ')
  })

  it('N7 for each role, every visible entry carries a permission that role holds (no entry leads to a refused page)', () => {
    for (const name of Object.keys(ACCESS_FIXTURES) as AccessFixtureName[]) {
      const perms = setFor(name)
      const isPlatform = ACCESS_FIXTURES[name].platform_tenant
      for (const item of view(perms, isPlatform).items) {
        expect(perms.has(item.permission), `${name}: ${item.label} needs ${item.permission}`).toBe(true)
        if (item.platformOnly) expect(isPlatform, `${name}: ${item.label} is platform-only`).toBe(true)
      }
    }
  })

  it('N8 every permission atom a nav entry or import type names exists in the permission matrix', () => {
    const named = [
      ...NAV_ITEMS.map((n) => n.permission as string),
      ...ALL_BASELINE_ITEMS.map((n) => n.permission),
      ...REGISTERED_MODULES.flatMap((m) => (m.importTypes ?? []).map((t) => t.permission)),
    ]
    for (const atom of named) expect(golden.atoms.has(atom), `unknown permission atom ${atom}`).toBe(true)
  })

  it('N9 the role screens\' access sets equal the permission matrix (no drift)', () => {
    const pairs = [['admin', 'tenantAdmin'], ['storekeeper', 'storekeeper'], ['worker', 'taskWorker']] as const
    for (const [screen, fixture] of pairs) {
      expect([...NAV_ROLE_PERMISSIONS[screen]].sort(), screen).toEqual([...setFor(fixture)].sort())
    }
    for (const atom of NAV_ROLE_PERMISSIONS.scoped) expect(golden.atoms.has(atom), atom).toBe(true)
  })

  it('N9b no access fixture grants an atom the matrix denies that role', () => {
    for (const name of Object.keys(ACCESS_FIXTURES) as AccessFixtureName[]) {
      const perms = setFor(name)
      for (const atom of ACCESS_FIXTURES[name].permissions) expect(perms.has(atom), `${name}: ${atom}`).toBe(true)
    }
  })
})

// REQ-945: the 22 items of the section Company administration are grouped into five named groups.
describe('the groups of the section Company administration (REQ-945)', () => {
  const admin = () => NAV_ITEMS.filter((n) => n.group === 'tenantAdmin')
  const keyOf = (n: (typeof NAV_ITEMS)[number]) => n.parent

  it('REQ-945 the 22 items of the section tenantAdmin are partitioned into the five groups (4, 5, 4, 3, 6), none left out and none twice', () => {
    const items = admin()
    expect(items).toHaveLength(22)
    const counts = new Map<string, number>()
    for (const n of items) {
      const key = keyOf(n)
      expect(key, `${n.to} has no group`).toBeTruthy()
      expect(TENANT_ADMIN_GROUPS.map((g) => g.key), `${n.to} names an unknown group`).toContain(key)
      counts.set(key!, (counts.get(key!) ?? 0) + 1)
    }
    // The counts of criteria 2 to 6, in the order of the groups.
    expect(TENANT_ADMIN_GROUPS.map((g) => counts.get(g.key))).toEqual([4, 5, 4, 3, 6])
    // No item is left out and none is in two groups: the sum is the whole section.
    expect([...counts.values()].reduce((a, b) => a + b, 0)).toBe(22)
  })

  it('REQ-945 the five blocks are contiguous and in the order of the groups in NAV_ITEMS', () => {
    const keys = admin().map(keyOf)
    const blocks = TENANT_ADMIN_GROUPS.map((g) => keys.filter((k) => k === g.key).length)
    // Every group is one contiguous block, and the blocks stand in the order of the group records.
    expect(keys).toEqual(TENANT_ADMIN_GROUPS.flatMap((g) => keys.filter((k) => k === g.key)))
    expect(blocks.every((n) => n > 0)).toBe(true)
  })

  it('REQ-945 the permission and the route of every tenantAdmin item are unchanged', () => {
    const table: [string, string][] = [
      ['/admin/users', 'UsersGroupsRolesManage'],
      ['/admin/groups', 'UsersGroupsRolesManage'],
      ['/admin/approval-rules', 'ApprovalRulesManage'],
      ['/admin/approval-routes', 'ApprovalRoutesManage'],
      ['/admin/print-templates', 'DocumentPrintTemplatesManage'],
      ['/admin/notification-templates', 'NotificationTemplatesManage'],
      ['/admin/official-forms', 'OfficialFormTemplatesManage'],
      ['/admin/ledger-settings', 'LedgerSettingsManage'],
      ['/admin/number-sequences', 'NumberSequencesManage'],
      ['/admin/currencies', 'CurrenciesManage'],
      ['/admin/dictionaries', 'TenantSettingsManage'],
      ['/admin/time-codes', 'TimeCodesManage'],
      ['/admin/import', 'EntitiesRecordsImport'],
      ['/webhooks', 'WebhooksManage'],
      ['/admin/tokens', 'TokensManage'],
      ['/admin/integration-mappings', 'IntegrationMappingsManage'],
      ['/admin/audit', 'AuditRead'],
      ['/admin/process-metrics', 'AuditRead'],
      ['/admin/scheduled-jobs', 'ScheduledJobsManage'],
      ['/admin/module-lifecycle', 'ModulesManage'],
      ['/admin/metrics', 'MetricsRead'],
      ['/solution-packs', 'ModulesManage'],
    ]
    expect(table).toHaveLength(admin().length)
    expect(admin().map((n) => [n.to, n.permission as string])).toEqual(table)
    // The rule of the import entry stays: it needs an import type the person may import.
    expect(admin().find((n) => n.to === '/admin/import')?.needsImportTypes).toBe(true)
  })

  it('REQ-945 the roles: every atom of the section gives 4, 5, 4 (3 without an import type), 3 and 6; {AuditRead} gives only System with Audit and Process metrics; {WebhooksManage, TokensManage} gives only Integrations with two items; {WebhooksManage} gives Webhooks alone with no group name; the administrator of the platform tenant gives People and access 2, Documents and print 4', () => {
    const admin = view(setFor('tenantAdmin'))
    expect(groupNames(admin.tree)).toEqual(['People and access', 'Documents and print', 'Reference data', 'Integrations', 'System'])
    expect(under(admin.tree, 'People and access')).toEqual(['Users', 'Groups', 'Approval rules', 'Approval routes'])
    expect(under(admin.tree, 'Documents and print')).toEqual(['Print Templates', 'Notification templates', 'Official forms', 'Negative balances', 'Number sequences'])
    expect(under(admin.tree, 'Reference data')).toEqual(['Currencies', 'Dictionaries', 'Time codes', 'Import data'])
    expect(under(admin.tree, 'Integrations')).toEqual(['Webhooks', 'Tokens', 'Integration mappings'])
    expect(under(admin.tree, 'System')).toEqual(['Audit', 'Process metrics', 'Scheduled jobs', 'Module lifecycle', 'Metrics', 'Solution Packs'])
    // No import type the person may import: Reference data holds three items.
    expect(under(view(setFor('tenantAdmin'), false, 0).tree, 'Reference data')).toEqual(['Currencies', 'Dictionaries', 'Time codes'])
    // {AuditRead}: only the group System, with two items; the four other groups are not drawn.
    const auditor = view(new Set(['AuditRead']))
    expect(groupNames(auditor.tree)).toEqual(['System'])
    expect(under(auditor.tree, 'System')).toEqual(['Audit', 'Process metrics'])
    // {WebhooksManage, TokensManage}: only the group Integrations, with two items.
    const integrator = view(new Set(['WebhooksManage', 'TokensManage']))
    expect(groupNames(integrator.tree)).toEqual(['Integrations'])
    expect(under(integrator.tree, 'Integrations')).toEqual(['Webhooks', 'Tokens'])
    // {WebhooksManage}: one item, so it is drawn as the item, without the name of the group (R1.7).
    const one = view(new Set(['WebhooksManage']))
    expect(groupNames(one.tree)).toEqual([])
    expect(one.tree.map((n) => (n.kind === 'item' ? n.item.label : ''))).toEqual(['Webhooks'])
    // The administrator of the platform tenant: the tools of the company it may use.
    const platform = view(setFor('platformAdmin'), true)
    expect(under(platform.tree, 'People and access')).toEqual(['Users', 'Groups'])
    expect(under(platform.tree, 'Documents and print')).toEqual(['Print Templates', 'Notification templates', 'Official forms', 'Number sequences'])
    expect(under(platform.tree, 'Integrations')).toEqual(['Webhooks', 'Tokens', 'Integration mappings'])
    expect(under(platform.tree, 'System')).toHaveLength(6)
    const reference = under(platform.tree, 'Reference data')
    expect(reference.filter((l) => l !== 'Import data').sort()).toEqual(['Currencies', 'Dictionaries'])
    expect(reference.includes('Import data')).toBe(platform.importTypes.length > 0)
  })
})
