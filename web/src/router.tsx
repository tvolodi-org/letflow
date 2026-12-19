import type { ReactNode } from 'react'
import { createBrowserRouter, type RouteObject } from 'react-router-dom'
import { ProtectedRoute } from '@/auth/ProtectedRoute'
import { P, RequirePermission, type Permission } from '@/auth/access'
import OidcCallbackPage from '@/pages/OidcCallbackPage'
import { LoginRoute } from '@/pages/LoginPage'
import SignupPage from '@/pages/signup/SignupPage'
import SignupResultPage from '@/pages/signup/SignupResultPage'
import { AuthenticatedShellRoot } from '@/components/layout/AuthenticatedShellRoot'
// ISS-0822: ProcessModulesPage import removed — Letflow.Routers.ProcessModules is
// deferred to S5 (process-module packaging); no backend is mounted and the page
// would 404 on every request. Route removed until S5 is implemented.
import TenantDashboardPage from '@/pages/dashboard/TenantDashboardPage'
import PlatformDashboardPage from '@/pages/dashboard/PlatformDashboardPage'
import DefinitionListPage from '@/pages/definitions/DefinitionListPage'
import DefinitionEditorPage from '@/pages/definitions/DefinitionEditorPage'
import PromotionReviewPage from '@/pages/definitions/PromotionReviewPage'
import PromotionReviewListPage from '@/pages/promotions/PromotionReviewListPage'
import DefinitionRollbackPage from '@/pages/definitions/DefinitionRollbackPage'
import InstanceBoardPage from '@/pages/instances/InstanceBoardPage'
import InstanceDetailPage from '@/pages/instances/InstanceDetailPage'
import AttachmentViewerPage from '@/pages/instances/AttachmentViewerPage'
import TaskInboxPage from '@/pages/tasks/TaskInboxPage'
import StartEntryPage from '@/pages/start/StartEntryPage'
import UsersPage from '@/pages/admin/UsersPage'
import UserDetailPage from '@/pages/admin/UserDetailPage'
import UsersImportPage from '@/pages/admin/usersImport/UsersImportPage'
import GroupsPage from '@/pages/admin/GroupsPage'
import TokensPage from '@/pages/admin/TokensPage'
import AuditLogPage from '@/pages/admin/AuditLogPage'
import AppearanceSettingsPage from '@/pages/admin/AppearanceSettingsPage'
import MySettingsPage from '@/pages/me/MySettingsPage'
import MyProblemReportsPage from '@/pages/me/MyProblemReportsPage'
import HealthDashboardPage from '@/pages/admin/HealthDashboardPage'
import ProcessMetricsPage from '@/pages/admin/ProcessMetricsPage'
import MetricsPage from '@/pages/admin/MetricsPage'
import DlqPage from '@/pages/dlq/DlqPage'
import WebhooksPage from '@/pages/dlq/WebhooksPage'
import RegisterTenantPage from '@/pages/admin/onboarding/RegisterTenantPage'
import RegisterTenantRoute from '@/pages/admin/onboarding/RegisterTenantRoute'
import OnboardingProgressPage from '@/pages/admin/onboarding/OnboardingProgressPage'
import OnboardingResultPage from '@/pages/admin/onboarding/OnboardingResultPage'
import TenantsPage from '@/pages/admin/tenants/TenantsPage'
import EditTenantPage from '@/pages/admin/tenants/EditTenantPage'
import ModuleRolloutsPage from '@/pages/admin/module-rollouts/ModuleRolloutsPage'
import ProblemReportsPage from '@/pages/admin/problem-reports/ProblemReportsPage'
import CoreHelpPage from '@/pages/help/CoreHelpPage'
import ServicesPage from '@/pages/admin/services/ServicesPage'
import PlatformMigrationConsolePage from '@/pages/admin/platform-migrations/PlatformMigrationConsolePage'
import SolutionPackUpdateLauncherPage from '@/pages/solution-packs/SolutionPackUpdateLauncherPage'
import SolutionPackUpdateReviewPage from '@/pages/solution-packs/SolutionPackUpdateReviewPage'
import SolutionPackOverridesPage from '@/pages/solution-packs/SolutionPackOverridesPage'
import EventRetentionPage from '@/pages/admin/event-retention/EventRetentionPage'
import NotificationTemplatesPage from '@/pages/admin/NotificationTemplatesPage'
import PrintTemplatesPage from '@/pages/admin/PrintTemplatesPage'
import IntegrationMappingsPage from '@/pages/mappings/IntegrationMappingsPage'
import CurrenciesPage from '@/pages/admin/currencies/CurrenciesPage'
import ScheduledJobsPage from '@/pages/scheduledJobs/ScheduledJobsPage'
import ApprovalRulesPage from '@/pages/admin/approval-rules/ApprovalRulesPage'
import ApprovalRoutesPage from '@/pages/admin/approval-routes/ApprovalRoutesPage'
import LedgerSettingsPage from '@/pages/admin/ledger-settings/LedgerSettingsPage'
import NumberSequencesPage from '@/pages/admin/number-sequences/NumberSequencesPage'
import TimeCodesPage from '@/pages/admin/time-codes/TimeCodesPage'
import DictionariesPage from '@/pages/admin/dictionaries/DictionariesPage'
import OfficialFormTemplatesPage from '@/pages/admin/official-forms/OfficialFormTemplatesPage'
import MasterDataImportPage from '@/pages/admin/import/MasterDataImportPage'
import ModuleUninstallPage from '@/pages/admin/moduleLifecycle/ModuleUninstallPage'
import EntityListBrowserPage from '@/pages/entities/EntityListBrowserPage'
import ReportBuilderPage from '@/pages/entities/ReportBuilderPage'
import ReportsIndexPage from '@/pages/entities/ReportsIndexPage'
import { NotFoundPage } from '@/pages/NotFoundPage'
import VerifyCertificatePage from '@/pages/VerifyCertificatePage'
import { REGISTERED_MODULE_ROUTE_OBJECTS } from '@/modules/registry'

/** T-4490: the screen is always mounted for a holder of ModulesManage (it carries INSTALL); the REQ-630 flag,
 *  read inside the page at render time, hides only the uninstall and reactivate sections. */
function ModuleLifecycleRoute() {
  return (
    <RequirePermission permission={P.ModulesManage}>
      <ModuleUninstallPage />
    </RequirePermission>
  )
}

/**
 * GH #2238 slice 2a (REQ-450): a platform page mounts only when the server-reported permission
 * and the platform tenant both grant it. A direct URL otherwise renders PermissionDenied and the
 * page's data hooks never run. Each call mirrors the platformOnly NAV_ITEMS entry for the route.
 */
function platformPage(permission: Permission, page: ReactNode) {
  return (
    <RequirePermission permission={permission} platformOnly>
      {page}
    </RequirePermission>
  )
}

/** Task S0d: the screen harness exists only in the dev server. `import.meta.env.DEV` is a build-time constant,
 *  so the production bundle contains neither the route nor the module (harness.build.test.ts proves it). */
const harnessRoutes: RouteObject[] = import.meta.env.DEV
  ? [
      {
        path: '/__harness/:screen/*',
        lazy: async () => ({ Component: (await import('@/dev/harness/HarnessPage')).HarnessPage }),
      },
    ]
  : []

/** The route tree, exported so the nav/guard parity test (navGuardParity.test.ts) and the role-walk harness can read it. */
export const appRoutes: RouteObject[] = [
  ...harnessRoutes,
  {
    path: '/auth/callback',
    element: <OidcCallbackPage />,
  },
  {
    // REQ-438: public email-first login screen, outside ProtectedRoute. Only
    // reached when VITE_EMAIL_FIRST_LOGIN is on (ProtectedRoute routes here);
    // with the flag off nothing links to it.
    path: '/login',
    element: <LoginRoute />,
  },
  {
    // T-2748: public self-service sign-up (form and the page the mailed link opens). Outside ProtectedRoute;
    // the server answers 404 on /api/signup/config while LETFLOW_SIGNUP_ENABLED is off, and the form says so.
    path: '/signup',
    element: <SignupPage />,
  },
  {
    path: '/signup/verify',
    element: <SignupResultPage />,
  },
  {
    // BilimBaga T4a: public certificate check keyed by the one-time public handle;
    // outside ProtectedRoute, no login.
    path: '/verify/:handle',
    element: <VerifyCertificatePage />,
  },
  {
    path: '/',
    element: (
      <ProtectedRoute>
        <AuthenticatedShellRoot />
      </ProtectedRoute>
    ),
    children: [
      { index: true, element: <TenantDashboardPage /> },
      { path: 'dashboard', element: <TenantDashboardPage /> },
      { path: 'platform-dashboard', element: <PlatformDashboardPage /> },
      { path: 'definitions', element: <DefinitionListPage /> },
      { path: 'definitions/new', element: <DefinitionEditorPage /> },
      { path: 'definitions/:id', element: <DefinitionEditorPage /> },
      { path: 'definitions/:id/promotions/:reviewId', element: <PromotionReviewPage /> },
      { path: 'definitions/:id/rollback', element: <DefinitionRollbackPage /> },
      // REQ-398: top-level promotion-review list/queue page, sibling to
      // /definitions and /instances — not nested under definitions/*
      // since it browses reviews across every definition. T-4513: a platform
      // tool, so the page needs the platform tenant like its nav entry.
      { path: 'promotions', element: platformPage(P.PromotionsRead, <PromotionReviewListPage />) },
      { path: 'instances', element: <InstanceBoardPage /> },
      { path: 'instances/:id', element: <InstanceDetailPage /> },
      { path: 'instances/:id/attachments/:attachmentId', element: <AttachmentViewerPage /> },
      { path: 'tasks', element: <TaskInboxPage /> },
      // T-3298: the page a "start a process" side menu entry opens (the entries come from GET /definitions/startable).
      { path: 'start/:name', element: <RequirePermission permission={P.InstancesStart}><StartEntryPage /></RequirePermission> },
      { path: 'admin/users', element: <RequirePermission permission={P.UsersGroupsRolesManage}><UsersPage /></RequirePermission> },
      { path: 'admin/users/import', element: <RequirePermission permission={P.UsersGroupsRolesManage}><UsersImportPage /></RequirePermission> },
      { path: 'admin/users/:userId', element: <RequirePermission permission={P.UsersGroupsRolesManage}><UserDetailPage /></RequirePermission> },
      { path: 'admin/groups', element: <RequirePermission permission={P.UsersGroupsRolesManage}><GroupsPage /></RequirePermission> },
      { path: 'admin/tokens', element: <RequirePermission permission={P.TokensManage}><TokensPage /></RequirePermission> },
      { path: 'admin/audit', element: <RequirePermission permission={P.AuditRead}><AuditLogPage /></RequirePermission> },
      { path: 'admin/appearance', element: <AppearanceSettingsPage /> },
      { path: 'me/settings', element: <MySettingsPage /> },
      { path: 'me/problem-reports', element: <MyProblemReportsPage /> },
      { path: 'admin/notification-templates', element: <RequirePermission permission={P.NotificationTemplatesManage}><NotificationTemplatesPage /></RequirePermission> },
      { path: 'admin/print-templates', element: <RequirePermission permission={P.DocumentPrintTemplatesManage}><PrintTemplatesPage /></RequirePermission> },
      { path: 'admin/integration-mappings', element: <RequirePermission permission={P.IntegrationMappingsManage}><IntegrationMappingsPage /></RequirePermission> },
      { path: 'admin/currencies', element: <RequirePermission permission={P.CurrenciesManage}><CurrenciesPage /></RequirePermission> },
      { path: 'admin/official-forms', element: <RequirePermission permission={P.OfficialFormTemplatesManage}><OfficialFormTemplatesPage /></RequirePermission> },
      { path: 'admin/scheduled-jobs', element: <RequirePermission permission={P.ScheduledJobsManage}><ScheduledJobsPage /></RequirePermission> },
      { path: 'admin/approval-rules', element: <RequirePermission permission={P.ApprovalRulesManage}><ApprovalRulesPage /></RequirePermission> },
      { path: 'admin/approval-routes', element: <RequirePermission permission={P.ApprovalRoutesManage}><ApprovalRoutesPage /></RequirePermission> },
      { path: 'admin/ledger-settings', element: <RequirePermission permission={P.LedgerSettingsManage}><LedgerSettingsPage /></RequirePermission> },
      { path: 'admin/number-sequences', element: <RequirePermission permission={P.NumberSequencesManage}><NumberSequencesPage /></RequirePermission> },
      { path: 'admin/dictionaries', element: <RequirePermission permission={P.TenantSettingsManage}><DictionariesPage /></RequirePermission> },
      { path: 'admin/time-codes', element: <RequirePermission permission={P.TimeCodesManage}><TimeCodesPage /></RequirePermission> },
      { path: 'admin/import', element: <RequirePermission permission={P.EntitiesRecordsImport}><MasterDataImportPage /></RequirePermission> },
      { path: 'admin/module-lifecycle', element: <ModuleLifecycleRoute /> },
      { path: 'admin/health', element: platformPage(P.TenantsManage, <HealthDashboardPage />) },
      { path: 'admin/process-metrics', element: <RequirePermission permission={P.AuditRead}><ProcessMetricsPage /></RequirePermission> },
      { path: 'admin/metrics', element: <MetricsPage /> },
      { path: 'admin/onboarding', element: platformPage(P.TenantsManage, <RegisterTenantPage />) },
      // T-3403: the old register-tenant URL. When the server's menu carries the server-driven entry of
      // `platform.register_tenant`, the URL goes to that entry (the process starts, its first task opens); with the
      // entry absent the old page stays exactly as it is.
      { path: 'admin/onboarding/new', element: platformPage(P.TenantsManage, <RegisterTenantRoute />) },
      { path: 'admin/onboarding/:onboardingId/progress', element: <OnboardingProgressPage /> },
      { path: 'admin/onboarding/:onboardingId/result', element: <OnboardingResultPage /> },
      { path: 'admin/tenants', element: platformPage(P.TenantsManage, <TenantsPage />) },
      { path: 'admin/tenants/:slug/edit', element: platformPage(P.TenantsManage, <EditTenantPage />) },
      { path: 'help/:topic', element: <CoreHelpPage /> },
      { path: 'admin/module-rollouts', element: platformPage(P.ModuleRolloutsManage, <ModuleRolloutsPage />) },
      { path: 'admin/problem-reports', element: platformPage(P.ProblemReportsManage, <ProblemReportsPage />) },
      { path: 'admin/services', element: platformPage(P.PlatformServicesManage, <ServicesPage />) },
      // admin/modules route removed in ISS-0822: Letflow.Routers.ProcessModules is
      // deferred to S5 — no backend exists, every API call 404s. Restore this route
      // when S5's backend is implemented (see router.ex's deferred table).
      { path: 'admin/platform-migrations', element: platformPage(P.TenantsManage, <PlatformMigrationConsolePage />) },
      // REQ-381: solution-pack update review screen. `/solution-packs` IS
      // the minimal "company's pack screen" entry point (design §4.1, no
      // real pack inventory exists yet -- OQ-2); the review route is
      // direct-navigation-only (reached via the launcher's
      // navigate(..., { state })), same convention as
      // `definitions/:id/promotions/:reviewId`.
      { path: 'solution-packs', element: <SolutionPackUpdateLauncherPage /> },
      { path: 'solution-packs/:packId/update-review', element: <SolutionPackUpdateReviewPage /> },
      // REQ-631: per-tenant overrides of one pack; DefinitionsRead reads, SolutionOverridesManage writes (controls only)
      {
        path: 'solution-packs/:packId/overrides',
        element: (
          <RequirePermission permission={P.DefinitionsRead}>
            <SolutionPackOverridesPage />
          </RequirePermission>
        ),
      },
      { path: 'admin/event-retention', element: platformPage(P.TenantsManage, <EventRetentionPage />) },
      // T-4513: the failed-message queue is a platform tool, so the page needs the
      // platform tenant like its nav entry (the server's own rules do not change).
      { path: 'dlq', element: platformPage(P.DlqOperate, <DlqPage />) },
      { path: 'webhooks', element: <RequirePermission permission={P.WebhooksManage}><WebhooksPage /></RequirePermission> },
      // REQ-393: tenant-agnostic entity-list browse screen (filter/sort/page-size)
      { path: 'entities/:entityType', element: <EntityListBrowserPage /> },
      // T-1874: Reports menu page, lists the saved reports of every module
      {
        path: 'reports',
        element: (
          <RequirePermission permission={P.EntitiesQuery}>
            <ReportsIndexPage />
          </RequirePermission>
        ),
      },
      // REQ-634: saved report builder; EntitiesQuery is the read permission of the report routes
      {
        path: 'entities/:entityType/reports',
        element: (
          <RequirePermission permission={P.EntitiesQuery}>
            <ReportBuilderPage />
          </RequirePermission>
        ),
      },
      // REQ-412 / ISS-0844: module-provided routes, wrapped in ModuleGuard by registry.ts.
      // Paths only render when the module is installed; uninstalled routes fall through.
      ...REGISTERED_MODULE_ROUTE_OBJECTS,
      // Catch-all: any path not matched above renders the not-found page.
      { path: '*', element: <NotFoundPage /> },
    ],
  },
]

export const router = createBrowserRouter(appRoutes)
