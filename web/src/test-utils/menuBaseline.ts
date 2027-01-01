/** T-4711 (module independence, follow-up 3 of 4): the menu items of every module as the web modules listed them in
 *  their own `navItems` before the lists were deleted (the shell now draws a module's items from `GET /me/menu`, the
 *  `:menu` of the module's manifest). This is the BASELINE the tests compare with: the same addresses, permissions and
 *  order as `@today` of `test/letflow/modules/menu_manifests_test.exs` (the Elixir side checks the manifests against it).
 *  Test support only: the tests and the dev-only screen harness (`web/src/dev/harness/fixtures/hrNav.tsx`, absent from
 *  the production build) import it; the app code does not. `test/letflow/modules/menu_manifests_test.exs` compares this
 *  table with `@today` there, so a drift between the two is a red. */
/** The parent group of every item (the table the task asks for: label, route, permission, parent group) is the
 *  `parent` key of its record in the module's manifest; the groups per module are pinned by
 *  `test/letflow/modules/menu_manifests_test.exs` (roots test, hr and assets parent tests), and every module of this
 *  table has a `:menu` (modules with no `:menu`: none, so none loses an entry). Parent groups, by module:
 *  assets Assets > Operations (cards, documents, counts) / Reports (balances, movements), settings under Assets;
 *  hr HR > Hiring (hirings) / Staff records (employees, orders, order numbering, registers) / Time and payroll
 *  (timesheet); org Organization; maintenance Maintenance; exam Exams; catalog_items Catalog; locations Locations;
 *  stock Warehouse > Operations / Reports; codes and procurement flat. */
export interface BaselineItem {
  to: string
  label: string
  permission: string
}

export const MENU_BASELINE: Record<string, BaselineItem[]> = {
  exam: [
    { to: '/exam', label: 'Exams', permission: 'ExamSessionStart' },
    { to: '/admin/questions', label: 'Question Bank', permission: 'EntitiesRecordsWrite' },
    { to: '/exam/grading', label: 'Grading', permission: 'ExamGradingRead' },
    { to: '/admin/bilimbaga/exam-builder', label: 'Exam builder', permission: 'ExamAuthoringWrite' },
  ],
  org: [
    { to: '/admin/org/legal-entities', label: 'Legal companies', permission: 'OrgStructureWrite' },
    { to: '/admin/org/sites', label: 'Sites', permission: 'OrgStructureWrite' },
    { to: '/admin/org/units', label: 'Departments', permission: 'OrgStructureWrite' },
    { to: '/admin/org/positions', label: 'Positions', permission: 'OrgEmployeesWrite' },
    { to: '/admin/org/employees', label: 'Employees', permission: 'OrgEmployeesWrite' },
  ],
  locations: [
    { to: '/admin/locations', label: 'Storage places', permission: 'LocationsWrite' },
    { to: '/admin/locations/links', label: 'Storage place links', permission: 'LocationsWrite' },
  ],
  codes: [{ to: '/admin/codes', label: 'Codes', permission: 'CodesWrite' }],
  catalog_items: [
    { to: '/admin/catalog/items', label: 'Items', permission: 'StockRead' },
    { to: '/admin/catalog/lots', label: 'Lots', permission: 'CatalogLotsWrite' },
  ],
  stock: [
    { to: '/admin/stock/documents', label: 'Stock documents', permission: 'StockRead' },
    { to: '/admin/stock/balances', label: 'Balances', permission: 'StockRead' },
    { to: '/admin/stock/movements', label: 'Movements', permission: 'StockRead' },
    { to: '/admin/stock/counts', label: 'Counts', permission: 'StockRead' },
    { to: '/admin/stock/low-stock', label: 'Low stock', permission: 'StockRead' },
    { to: '/admin/stock/conclusions', label: 'Conclusions', permission: 'StockRead' },
    { to: '/admin/stock/quick-count', label: 'Quick count', permission: 'StockQuickCount' },
  ],
  assets: [
    { to: '/admin/assets/cards', label: 'Asset cards', permission: 'AssetsCardWrite' },
    { to: '/admin/assets/documents', label: 'Asset documents', permission: 'AssetsRead' },
    { to: '/admin/assets/balances', label: 'Asset balances', permission: 'AssetsRead' },
    { to: '/admin/assets/movements', label: 'Asset movements', permission: 'AssetsRead' },
    { to: '/admin/assets/counts', label: 'Asset counts', permission: 'AssetsRead' },
    { to: '/admin/assets/settings', label: 'Asset settings', permission: 'ModulesManage' },
  ],
  maintenance: [
    { to: '/admin/maintenance/requests', label: 'Maintenance requests', permission: 'MaintenanceRead' },
    { to: '/admin/maintenance/orders', label: 'Maintenance orders', permission: 'MaintenanceRead' },
    { to: '/admin/maintenance/calendar', label: 'Maintenance calendar', permission: 'MaintenanceRead' },
    { to: '/maintenance/my-orders', label: 'My maintenance orders', permission: 'TasksRead' },
    { to: '/admin/maintenance/classes', label: 'Equipment classes', permission: 'MaintenanceRead' },
    { to: '/admin/maintenance/plans', label: 'Maintenance plans', permission: 'MaintenanceRead' },
    { to: '/admin/maintenance/settings', label: 'Maintenance settings', permission: 'MaintenanceRead' },
  ],
  procurement: [{ to: '/admin/procurement/requests', label: 'Purchase requests', permission: 'ProcurementRequestRead' }],
  hr: [
    { to: '/admin/hr/employees', label: 'Employees (HR)', permission: 'HrAccess' },
    { to: '/admin/hr/calendar', label: 'Working calendar', permission: 'HrAccess' },
    { to: '/admin/hr/orders', label: 'Orders', permission: 'HrAccess' },
    { to: '/admin/hr/orders?filter=signature', label: 'Orders waiting for signature', permission: 'HrOrdersSignRead' },
    { to: '/admin/hr/series', label: 'Order numbering', permission: 'HrAccess' },
    { to: '/hr/timesheets', label: 'Timesheet', permission: 'HrAccess' },
    { to: '/admin/hr/hirings', label: 'Hirings', permission: 'HrAccess' },
    { to: '/admin/hr/registers/contracts', label: 'Registers (HR)', permission: 'HrAccess' },
  ],
}

/** Every module's items, flat, in the registry order of the modules (the order the shell always had). */
export const ALL_BASELINE_ITEMS: BaselineItem[] = Object.values(MENU_BASELINE).flat()

/** The answer of `GET /api/v1/me/menu` for a person who holds every permission, built from the baseline (flat: no
 *  groups). The shell filters the items by the permissions of the test's access state, as before. */
export const MENU_ANSWER_ALL = {
  modules: Object.keys(MENU_BASELINE),
  groups: [],
  items: Object.entries(MENU_BASELINE).flatMap(([module, items]) =>
    items.map((n, i) => ({
      key: `${module}.item_${i}`,
      module,
      order: (i + 1) * 10,
      route: n.to,
      permission: n.permission,
      label: { en: n.label, ru: n.label, kk: n.label },
    })),
  ),
}

/** For a test's `client.get` mock: the menu answer for the menu route, an empty page for the rest. */
export const getWithMenu = async (url: unknown) => (String(url).includes('/me/menu') ? MENU_ANSWER_ALL : { items: [] })
