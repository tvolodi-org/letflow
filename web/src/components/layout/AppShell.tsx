import { ToastContainer } from '@/components/ui/Toast'
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { Outlet, NavLink, useLocation } from 'react-router-dom'
import { ChevronsLeft, X } from 'lucide-react'
import { useQuery } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { P, useAccess, type Permission } from '@/auth/access'
import { ApiConnectivityBanner } from './ApiConnectivityBanner'
import { SessionNotice } from './SessionNotice'
import { TestEnvironmentBanner } from './TestEnvironmentBanner'
import { SkipLink } from './SkipLink'
import { TenantHeader } from './TenantHeader'
import { TopBar } from '@/components/ui/TopBar'
import { Banner } from '@/components/ui/Banner'
import { Skeleton } from '@/components/ui/Skeleton'
import { useUiMessages } from '@/components/ui/uiMessages'
import { useUiLocale, useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { currentTheme, setTheme, type Theme } from '@/theming/theme'
import { navLabel, navMessages, type NavAdminGroupId } from './navMessages'
import { GLOSSARY } from '@/i18n/glossary'
import { UserMenu, UserMenuTrigger } from './UserMenu'
import { useTenantContext } from '@/auth/useTenantContext'
import { TenantSwitcher } from '@/auth/TenantSwitcher'
import { dlqApi } from '@/api/dlq'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { useBranding } from '@/theming/BrandingContext'
import { useInstalledModules } from '@/hooks/useInstalledModules'
import { getImportTypesFor } from '@/modules/registry'
import { moduleMenuGroups, moduleMenuItems, useMenu } from '@/hooks/useMenu'
import { buildNavTree, NavTree, type NavGroupRecord } from './NavTree'
import { NavSearch, moveBetweenLinks } from './NavSearch'
import { countNavItems, narrowNavTree } from './navSearch'
import { useLayoutPrefs } from '@/hooks/useLayoutPrefs'
import { useSplit } from '@/components/ui/layout/Splitter'
import { layoutMessages } from '@/components/ui/layout/layoutMessages'
import { NavIcon, hasNavIcon } from './navIcons'
import { NotificationBell } from './NotificationBell'
import { ReportProblemButton } from './ReportProblemButton'
import { installActionCapture, recordAction, resetCapture } from '@/lib/problemReport/capture'
import { visibleNavGroups, type NavGroup, type NavItem } from './navVisibility'
import { navLinkState, startableNavItems, hasRegisterTenantEntry, REGISTER_TENANT_NAV_ITEM } from './startableNav'
import { useStartableEntries } from '@/hooks/useStartableEntries'
import { PageTypeProvider, type PageType } from './pageType'

const NARROW_QUERY = '(max-width: 900px)'
const isNarrow = () => typeof window !== 'undefined' && !!window.matchMedia && window.matchMedia(NARROW_QUERY).matches
/** Width of the collapsed side nav: the design token, read from the computed style (64 px fallback). */
const collapsedNavWidth = () => {
  if (typeof document === 'undefined') return 64
  const v = parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--sidenav-collapsed-width'))
  return Number.isFinite(v) ? v : 64
}

export type { NavGroup }

/** Sidebar groups in render order (REQ-450). A group renders only when it has a visible entry.
 *  T-4512: the group of the company's own tools reads 'Company administration' in English; the group
 *  id stays 'tenantAdmin' (code, tests, harness). */
export const NAV_GROUPS: { id: NavGroup; label: string }[] = [
  { id: 'work', label: 'Work' },
  { id: 'tenantAdmin', label: 'Company administration' },
  { id: 'platform', label: 'Platform' },
]

export const NAV_ITEMS: NavItem[] = [
  { to: '/instances', group: 'work', label: GLOSSARY['nav.runningProcesses'].en, permission: P.InstancesRead },
  { to: '/tasks', group: 'work', label: 'My Tasks', permission: P.TasksRead },
  { to: '/definitions', group: 'work', label: 'Business processes', permission: P.DefinitionsRead },
  // T-1874: saved reports of every module; EntitiesQuery is the read permission of the report routes.
  { to: '/reports', group: 'work', label: 'Reports', permission: P.EntitiesQuery },
  // REQ-398: promotion-review list/queue page. Supersedes ISS-0730 §1's
  // "no nav entry, no contextual link -- direct URL only" decision for
  // PromotionReviewPage.tsx, now that REQ-397's list endpoint exists --
  // that decision's own stated rationale ("no list endpoint exists") no
  // longer holds, and this is a global nav entry to a list page, not the
  // contextual per-definition link ISS-0730 §1 separately declined. T-4513
  // (owner, 12 Dec 2026): both entries below are platform tools, so the group
  // is Platform and the platform tenant is needed (no server change).
  { to: '/promotions', group: 'platform', label: 'Promotion Reviews', permission: P.PromotionsRead, platformOnly: true },
  { to: '/dlq', group: 'platform', label: 'DLQ', permission: P.DlqOperate, platformOnly: true },
  // REQ-945: the 22 items of the section Company administration are grouped into five groups. The block stands
  // where the first item of the section stood, because the tree draws a group where its first visible item
  // stands (web/src/components/layout/NavTree.tsx::buildNavTree): the order of these lines places the groups,
  // and the order of the lines inside a block is the order of today's lines. The route, the label and the
  // permission of every item stay as they are; only the `parent` is new.
  { to: '/admin/users', group: 'tenantAdmin', label: 'Users', permission: P.UsersGroupsRolesManage, parent: 'tenantAdmin.people' },
  { to: '/admin/groups', group: 'tenantAdmin', label: 'Groups', permission: P.UsersGroupsRolesManage, parent: 'tenantAdmin.people' },
  { to: '/admin/approval-rules', group: 'tenantAdmin', label: 'Approval rules', permission: P.ApprovalRulesManage, parent: 'tenantAdmin.people' },
  { to: '/admin/approval-routes', group: 'tenantAdmin', label: 'Approval routes', permission: P.ApprovalRoutesManage, parent: 'tenantAdmin.people' },
  { to: '/admin/print-templates', group: 'tenantAdmin', label: 'Print Templates', permission: P.DocumentPrintTemplatesManage, parent: 'tenantAdmin.documents' },
  { to: '/admin/notification-templates', group: 'tenantAdmin', label: 'Notification templates', permission: P.NotificationTemplatesManage, parent: 'tenantAdmin.documents' },
  { to: '/admin/official-forms', group: 'tenantAdmin', label: 'Official forms', permission: P.OfficialFormTemplatesManage, parent: 'tenantAdmin.documents' },
  { to: '/admin/ledger-settings', group: 'tenantAdmin', label: 'Negative balances', permission: P.LedgerSettingsManage, parent: 'tenantAdmin.documents' },
  { to: '/admin/number-sequences', group: 'tenantAdmin', label: 'Number sequences', permission: P.NumberSequencesManage, parent: 'tenantAdmin.documents' },
  { to: '/admin/currencies', group: 'tenantAdmin', label: 'Currencies', permission: P.CurrenciesManage, parent: 'tenantAdmin.reference' },
  // HR slice 5 (T-4402): the tenant's table of the kinds of time. The table is configuration, so it is the
  // tenant administrator's screen (the Chief HR Officer sees the codes in the HR screens of the later rows).
  // T-4774 (reference dictionaries, slice 2): the lists the forms choose from; the tenant's own values are settings.
  { to: '/admin/dictionaries', group: 'tenantAdmin', label: 'Dictionaries', permission: P.TenantSettingsManage, parent: 'tenantAdmin.reference' },
  { to: '/admin/time-codes', group: 'tenantAdmin', label: 'Time codes', permission: P.TimeCodesManage, parent: 'tenantAdmin.reference' },
  { to: '/admin/import', group: 'tenantAdmin', label: 'Import data', permission: P.EntitiesRecordsImport, needsImportTypes: true, parent: 'tenantAdmin.reference' },
  { to: '/webhooks', group: 'tenantAdmin', label: 'Webhooks', permission: P.WebhooksManage, parent: 'tenantAdmin.integrations' },
  { to: '/admin/tokens', group: 'tenantAdmin', label: 'Tokens', permission: P.TokensManage, parent: 'tenantAdmin.integrations' },
  { to: '/admin/integration-mappings', group: 'tenantAdmin', label: 'Integration mappings', permission: P.IntegrationMappingsManage, parent: 'tenantAdmin.integrations' },
  { to: '/admin/audit', group: 'tenantAdmin', label: 'Audit', permission: P.AuditRead, parent: 'tenantAdmin.system' },
  { to: '/admin/process-metrics', group: 'tenantAdmin', label: 'Process metrics', permission: P.AuditRead, parent: 'tenantAdmin.system' },
  { to: '/admin/scheduled-jobs', group: 'tenantAdmin', label: 'Scheduled jobs', permission: P.ScheduledJobsManage, parent: 'tenantAdmin.system' },
  { to: '/admin/module-lifecycle', group: 'tenantAdmin', label: 'Module lifecycle', permission: P.ModulesManage, parent: 'tenantAdmin.system' },
  { to: '/admin/metrics', group: 'tenantAdmin', label: 'Metrics', permission: P.MetricsRead, parent: 'tenantAdmin.system' },
  // REQ-381: solution-pack update review screen. `/solution-packs` needs a
  // discoverable nav link (unlike PromotionReviewPage.tsx's deliberate
  // no-nav-entry choice) -- REQ-381's own text requires the review screen
  // be "reachable from the company's pack screen," and the launcher page
  // serves that role (design §7). platform-admin role-only, same OQ-3 judgment
  // call as the launcher/review pages' own role gate (design §4.1).
  { to: '/solution-packs', group: 'tenantAdmin', label: 'Solution Packs', permission: P.ModulesManage, parent: 'tenantAdmin.system' },
  { to: '/admin/health', group: 'platform', label: 'Health', permission: P.TenantsManage, platformOnly: true },
  { to: '/admin/onboarding/new', group: 'platform', label: 'Register Tenant', permission: P.TenantsManage, platformOnly: true },
  { to: '/admin/tenants', group: 'platform', label: 'Tenants', permission: P.TenantsManage, platformOnly: true },
  { to: '/admin/services', group: 'platform', label: 'Services', permission: P.PlatformServicesManage, platformOnly: true },
  { to: '/admin/module-rollouts', group: 'platform', label: 'Module rollouts', permission: P.ModuleRolloutsManage, platformOnly: true },
  { to: '/admin/problem-reports', group: 'platform', label: 'Problem reports', permission: P.ProblemReportsManage, platformOnly: true },
  // REQ-375: operator-facing rollout-status screen for REQ-374's
  // platform-wide tenant-migration fanout runner. Same :TenantsManage
  // (platform-admin role-only) risk class as admin/tenants, admin/onboarding.
  { to: '/admin/platform-migrations', group: 'platform', label: 'Platform Migrations', permission: P.TenantsManage, platformOnly: true },
  // REQ-377: operator-facing history-retirement screen for REQ-376's
  // whole-partition retirement mechanism. Same :TenantsManage
  // (platform-admin role-only) risk class as admin/platform-migrations.
  { to: '/admin/event-retention', group: 'platform', label: 'Event Retention', permission: P.TenantsManage, platformOnly: true },
]

/** REQ-945: the five groups of the section Company administration. The key is namespaced under the section, so it
 *  cannot collide with the key of a module group (a module's key is `<module>.<name>`). The order is the step of ten
 *  of the menu register; the order of the groups on the screen is the order of the lines of ::NAV_ITEMS, because
 *  the tree draws a group where its first visible item stands (web/src/components/layout/NavTree.tsx::buildNavTree). */
export const TENANT_ADMIN_GROUPS: { key: string; id: NavGroup; order: number }[] = [
  { key: 'tenantAdmin.people', id: 'tenantAdmin', order: 10 },
  { key: 'tenantAdmin.documents', id: 'tenantAdmin', order: 20 },
  { key: 'tenantAdmin.reference', id: 'tenantAdmin', order: 30 },
  { key: 'tenantAdmin.integrations', id: 'tenantAdmin', order: 40 },
  { key: 'tenantAdmin.system', id: 'tenantAdmin', order: 50 },
]

/** The group records of the section Company administration, with their names in the language of the person. */
export function tenantAdminGroupRecords(locale: UiLocale): NavGroupRecord[] {
  const words = navMessages[locale].adminGroups
  return TENANT_ADMIN_GROUPS.map((g) => ({
    key: g.key,
    order: g.order,
    label: words[g.key.slice('tenantAdmin.'.length) as NavAdminGroupId],
  }))
}

/** `fluid` forces the wide column (`lf-content--fluid`: no `--content-max-width` cap, clamp-token panes).
 *  T-5103: `data` is the default of the shell, so a screen does not need this prop to fill the
 *  window; it stays accepted for the dev harness fixtures, which mount the shell outside a router path. */
export function AppShell({
  fluid: fluidProp = false,
  userMenuOpen: userMenuOpenProp = false,
}: { fluid?: boolean; userMenuOpen?: boolean } = {}) {
  const { session, logout } = useAuth()
  const uiLocale = useUiLocale()
  const setUiLocale = useUiLocaleStore((s) => s.setLocale)
  const access = useAccess()
  const tenant = useTenantContext()
  const tenantKeys = useTenantScopedQueryKeys()
  const { appName, logoUrl } = useBranding()
  const [navOpen, setNavOpen] = useState(false)
  // Side nav: collapsed flag and width are remembered (ui.layout, shell.sidenav); the drawer under 900 px is unchanged.
  const store = useLayoutPrefs()
  const lm = layoutMessages[uiLocale]
  const ui = useUiMessages()
  const appRef = useRef<HTMLDivElement>(null)
  const layerRef = useRef<HTMLDivElement>(null)
  const [navCollapsed, setNavCollapsed] = useState(() => !!store.getShell().collapsed)
  const [narrow, setNarrow] = useState(isNarrow)
  useEffect(() => {
    if (!window.matchMedia) return
    const mq = window.matchMedia(NARROW_QUERY)
    const on = () => setNarrow(mq.matches)
    mq.addEventListener?.('change', on)
    return () => mq.removeEventListener?.('change', on)
  }, [])
  const navSplit = useSplit(appRef, layerRef, {
    id: 'sidenav',
    shell: true,
    unit: 'px',
    vars: ['--sidenav-width'],
    sized: 'before',
    min: [200],
    max: [360],
    flexMin: 320,
    collapsible: [0],
    collapsedSize: collapsedNavWidth(),
    labels: [lm.navResize],
    panes: () => [document.getElementById('app-sidenav'), document.getElementById('app-main')],
    enabled: () => !isNarrow(),
    onCollapse: (c) => setNavCollapsed(!!c[0]),
  })
  const navState = narrow || !navCollapsed ? 'expanded' : 'collapsed'
  const { pathname } = useLocation()
  // T-1950: the problem-report rings start empty on every shell mount (login, tenant switch, retry) and follow the page.
  useEffect(() => {
    resetCapture()
    return installActionCapture()
  }, [])
  useEffect(() => {
    recordAction('nav', pathname)
  }, [pathname])
  // T-5103: the width of the column comes from the type the page declares (design rule 16 of the
  // platform design system). A page that declares nothing is `data` — the default of the shell.
  // The list of the fluid paths that decided the width of an undeclared page is gone (T-5100).
  const [declaredType, setDeclaredType] = useState<PageType | undefined>(undefined)
  const pageTypeValue = useMemo(() => ({ type: declaredType, setType: setDeclaredType }), [declaredType])
  const pageType: PageType = fluidProp ? 'data' : (declaredType ?? 'data')
  const contentClass =
    pageType === 'data'
      ? 'lf-content lf-content--fluid'
      : pageType === 'reading'
        ? 'lf-content lf-content--reading'
        : 'lf-content'
  // The drawer closes on navigation and on Escape.
  useEffect(() => setNavOpen(false), [pathname])
  useEffect(() => {
    if (!navOpen) return
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setNavOpen(false)
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [navOpen])
  // T-4633: the drawer's own close button goes away with the drawer, so the focus returns to the button that opens it.
  const closeDrawer = () => {
    setNavOpen(false)
    appRef.current?.querySelector<HTMLElement>('.lf-topbar__menu')?.focus()
  }
  // REQ-957: the menu of the person. One menu, two triggers: the one of the top bar (the name of the
  // person is its text) and the one of the collapsed rail (the initials). The menu itself is drawn once.
  const [userMenuOpen, setUserMenuOpen] = useState(userMenuOpenProp)
  const [userMenuFocus, setUserMenuFocus] = useState<'first' | 'last' | null>(null)
  const [userMenuSource, setUserMenuSource] = useState<'bar' | 'rail' | null>(userMenuOpenProp ? 'bar' : null)
  const barTriggerRef = useRef<HTMLButtonElement | null>(null)
  const railTriggerRef = useRef<HTMLButtonElement | null>(null)
  const userMenuAnchor = useRef<HTMLElement | null>(null)
  // The harness opens the menu on mount (REQ-957, the screenshot matrix of the change): the anchor of
  // the menu is then the trigger of the top bar, which is attached before the menu places itself.
  const setBarTrigger = useCallback(
    (el: HTMLButtonElement | null) => {
      barTriggerRef.current = el
      if (el != null && userMenuOpenProp) userMenuAnchor.current = el
    },
    [userMenuOpenProp],
  )
  const setRailTrigger = useCallback((el: HTMLButtonElement | null) => {
    railTriggerRef.current = el
  }, [])
  const [theme, setLocalTheme] = useState<Theme>(() => currentTheme())
  const openUserMenu = (el: HTMLElement | null, focus: 'first' | 'last' | null) => {
    userMenuAnchor.current = el
    setUserMenuFocus(focus)
    setUserMenuSource(el === railTriggerRef.current ? 'rail' : 'bar')
    setUserMenuOpen(true)
  }
  const closeUserMenu = () => {
    setUserMenuOpen(false)
    setUserMenuFocus(null)
  }
  const selectTheme = (next: Theme) => {
    setTheme(next)
    setLocalTheme(next)
  }
  const { data: installedModules = [] } = useInstalledModules()

  const dlqThreshold = Number(import.meta.env.VITE_DLQ_ALERT_THRESHOLD ?? '10')
  const { data: dlqSummary } = useQuery({
    queryKey: tenantKeys.dlq.list({ status: 'pending', page_size: 101 }),
    queryFn: () => dlqApi.list({ status: 'pending', page_size: 101 }),
    refetchInterval: 15000,
    enabled: access.can(P.DlqOperate),
  })

  const pendingDlqCount = dlqSummary?.items?.length ?? 0
  const dlqSeverity = pendingDlqCount <= 0 ? 'none' : (pendingDlqCount > dlqThreshold ? 'critical' : 'warning')

  // T-3298: the processes the caller may start, from the server. Loading or failed: no entry.
  const { data: startable } = useStartableEntries()

  // T-3403: when the server's menu carries the server-driven entry of `platform.register_tenant` (the definition v4
  // writes it), that entry replaces the static "Register Tenant" item: the item is not shown. A menu that could not be
  // read keeps the static item (fail safe).
  const registerTenantIsServerDriven = hasRegisterTenantEntry(startable?.items)
  const navItems = NAV_ITEMS.filter((n) => !(registerTenantIsServerDriven && n.to === REGISTER_TENANT_NAV_ITEM))

  // T-4630: modules that declare menu records get their items from the server; loading or failed: no module entry (T-4711), the shell says so below.
  const { data: menu, isError: menuFailed, isPending: menuPending, refetch: refetchMenu } = useMenu()
  const moduleNavItems = moduleMenuItems(installedModules, menuFailed ? undefined : menu, uiLocale)
  const menuGroups = moduleMenuGroups(menuFailed ? undefined : menu, uiLocale)
  // REQ-945: the five groups of the section Company administration are declared here, in the web code (the menu
  // register answers the records of the installed modules only). They are handed to the tree together with the
  // server's group records; a group without a visible item draws nothing.
  const treeGroups = [...tenantAdminGroupRecords(uiLocale), ...menuGroups]
  const importTypeCount = getImportTypesFor(installedModules, (p) => access.can(p as Permission)).length
  // Nothing gated renders until /me/access is ready: can() is false while loading or failed.
  const visibleGroups = visibleNavGroups({
    groups: NAV_GROUPS,
    items: [...navItems, ...startableNavItems(startable?.items, uiLocale, access.isPlatformTenant)],
    moduleItems: moduleNavItems,
    can: (p) => access.can(p as Permission),
    isPlatformTenant: access.isPlatformTenant,
    importTypeCount,
  })

  // T-4632: the menu's search text. Not saved, and cleared when a page is opened from the menu; the rail has no field.
  const [menuSearch, setMenuSearch] = useState('')
  const navRef = useRef<HTMLElement>(null)
  const activeSearch = navState === 'collapsed' ? '' : menuSearch
  const labelOf = (n: NavItem) => n.localizedLabel ?? navLabel(uiLocale, n.to, n.label)
  const searchedGroups = visibleGroups.map((g) => ({
    ...g,
    matches: countNavItems(narrowNavTree(buildNavTree(g.items, treeGroups), activeSearch, labelOf)),
  }))
  const matchCount = searchedGroups.reduce((n, g) => n + g.matches, 0)
  const searching = activeSearch.trim() !== ''

  const renderNavItem = (n: NavItem, depth: number) => {
    const label = labelOf(n)
    // T-5104 (F3): a nested entry with no icon of its own carries no letter glyph; the empty icon column is kept,
    // so its label sits at the left edge the other entries of the group sit at.
    const nested = depth > 0
    const noIcon = nested && !hasNavIcon(n.to)
    return (
      <NavLink
        key={n.to}
        to={n.to}
        state={navLinkState(n.to)}
        className={noIcon ? 'lf-sidenav__item lf-sidenav__item--no-icon' : 'lf-sidenav__item'}
        title={label}
        onClick={() => { setNavOpen(false); setMenuSearch('') }}
      >
        <NavIcon to={n.to} label={label} nested={nested} />
        <span>{label}</span>
        {n.to === '/dlq' && dlqSeverity !== 'none' && (
          <span
            className={dlqSeverity === 'critical' ? 'lf-pill lf-pill--danger' : 'lf-pill lf-pill--warning'}
            aria-label={`DLQ pending count ${pendingDlqCount}`}
          >
            {pendingDlqCount}
          </span>
        )}
      </NavLink>
    )
  }

  return (
    <div ref={appRef} className={navOpen ? 'lf-app is-nav-open' : 'lf-app'} data-nav={navState}>
      <SkipLink label="Skip to main content" />
      {/* Sidebar: night in both themes; a drawer under 900px (is-nav-open on .lf-app). */}
      <aside className="lf-sidenav lf-night" id="app-sidenav" aria-label={navMessages[uiLocale].sidebar} data-testid="sidenav">
        {/* T-4633: the pinned header. The company name with the collapse button at its right end (in the rail the button
            is the first icon); in the drawer the same place holds "Close menu", because a drawer collapses by closing. */}
        <div className="lf-sidenav__head" data-testid="sidenav-head">
          <div className="lf-sidenav__brand">
            <div className="lf-sidenav__tenant">
              {logoUrl != null && <img src={logoUrl} alt={appName} height={24} />}
              {appName}
            </div>
            <TenantHeader />
            <TenantSwitcher />
          </div>
          {narrow ? (
            <button type="button" className="lf-sidenav__close" data-testid="sidenav-close" aria-label={ui.closeMenu} title={ui.closeMenu} onClick={closeDrawer}>
              <X className="lf-icon" aria-hidden="true" />
            </button>
          ) : (
            <button
              type="button"
              className="lf-sidenav__toggle"
              data-testid="sidenav-toggle"
              aria-expanded={navState === 'expanded'}
              aria-controls="app-sidenav"
              aria-label={navState === 'collapsed' ? lm.navExpand : lm.navCollapse}
              title={navState === 'collapsed' ? lm.navExpand : lm.navCollapse}
              onClick={() => navSplit.current?.toggle(0)}
            >
              <ChevronsLeft className="lf-icon" aria-hidden="true" />
            </button>
          )}
        </div>

        <NavSearch
          value={menuSearch}
          onChange={setMenuSearch}
          count={matchCount}
          collapsed={navState === 'collapsed'}
          onExpand={() => navSplit.current?.toggle(0)}
          navRef={navRef}
          messages={navMessages[uiLocale].search}
        />

        <nav ref={navRef} aria-label={navMessages[uiLocale].mainNav} onKeyDown={moveBetweenLinks}>
          {/* A section without a match is hidden, not unmounted: what was open before typing is open after it. */}
          {searchedGroups.map((g) => (
            <div key={g.id} className="lf-sidenav__group" hidden={searching && g.matches === 0} role="group" aria-label={navMessages[uiLocale].groups[g.id]} data-testid={`nav-group-${g.id}`}>
              <div className="lf-sidenav__label">{navMessages[uiLocale].groups[g.id]}</div>
              <NavTree
                items={g.items}
                groups={treeGroups}
                pathname={pathname}
                flat={navState === 'collapsed'}
                search={activeSearch}
                labelOf={labelOf}
                renderItem={renderNavItem}
              />
            </div>
          ))}
          {menuPending && installedModules.length > 0 && (
            <div className="lf-sidenav__empty" role="status" aria-busy="true" data-testid="nav-module-menu-loading">
              <span className="sr-only">{navMessages[uiLocale].moduleMenu.loading}</span>
              <Skeleton width="80%" />
              <Skeleton width="60%" />
              <Skeleton width="70%" />
            </div>
          )}
          {menuFailed && (
            <div data-testid="nav-module-menu-failed">
              <Banner
                tone="danger"
                action={
                  <button type="button" className="lf-btn lf-btn--ghost lf-btn--sm" onClick={() => void refetchMenu()}>
                    {navMessages[uiLocale].moduleMenu.retry}
                  </button>
                }
              >
                {navMessages[uiLocale].moduleMenu.failed}
              </Banner>
            </div>
          )}
          {searching && matchCount === 0 && (
            <p className="lf-sidenav__empty" data-testid="nav-search-empty">
              {navMessages[uiLocale].search.nothingFound}
            </p>
          )}
          {startable?.truncated === true && access.can(P.InstancesStart) && (
            <p className="lf-sidenav__label" data-testid="nav-startable-truncated">
              {navMessages[uiLocale].startTruncated}
            </p>
          )}
        </nav>

        {/* REQ-957: the footer of the side nav holds the name of the person; the personal actions of the
            shell live in the menu of the person (the top bar, and the avatar of the collapsed rail). */}
        <div className="lf-sidenav__foot">
          <div data-testid="user-display-name">{session?.display_name}</div>
          {navState === 'collapsed' && (
            <UserMenuTrigger
              variant="rail"
              label={navMessages[uiLocale].accountMenu}
              displayName={session?.display_name ?? ''}
              open={userMenuOpen && userMenuSource === 'rail'}
              onOpen={openUserMenu}
              onClose={closeUserMenu}
              buttonRef={setRailTrigger}
            />
          )}
        </div>
      </aside>
      {navOpen && <div className="lf-scrim" data-testid="nav-scrim" onClick={() => setNavOpen(false)} aria-hidden="true" />}

      <div className="lf-main" id="app-main">
        <TopBar
          menuOpen={navOpen}
          onMenuToggle={() => setNavOpen((o) => !o)}
          menuControls="app-sidenav"
          end={
            <>
              <ReportProblemButton />
              <NotificationBell />
              <UserMenuTrigger
                variant="bar"
                label={navMessages[uiLocale].accountMenu}
                displayName={session?.display_name ?? ''}
                open={userMenuOpen && userMenuSource === 'bar'}
                onOpen={openUserMenu}
                onClose={closeUserMenu}
                buttonRef={setBarTrigger}
              />
            </>
          }
        />
        <PageTypeProvider value={pageTypeValue}>
          <main id="main-content" className={contentClass} tabIndex={-1}>
            <TestEnvironmentBanner />
            <SessionNotice />
            <ApiConnectivityBanner />
            <Outlet />
          </main>
        </PageTypeProvider>
      </div>
      <ToastContainer />
      {/* REQ-957: the menu of the person — one menu, opened by the trigger of the top bar or by the
          avatar of the collapsed rail. It filters nothing: every item is shown to every signed-in person. */}
      <UserMenu
        open={userMenuOpen}
        anchor={userMenuAnchor}
        focusOnOpen={userMenuFocus}
        onClose={closeUserMenu}
        displayName={session?.display_name ?? ''}
        roles={access.roles}
        organisation={tenant.isUnknown ? null : tenant.tenantDisplayName}
        locale={uiLocale}
        theme={theme}
        onSelectLocale={(code) => setUiLocale(code)}
        onSelectTheme={selectTheme}
        onResetLayout={() => store.resetAll()}
        onSignOut={logout}
      />
      <div className="lf-split-layer" ref={layerRef} />
    </div>
  )
}
