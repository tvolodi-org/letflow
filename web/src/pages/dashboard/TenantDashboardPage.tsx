/** The tenant home page (T-5430): the company, my tasks, the first steps while unfinished, the module panels, the
 *  process cards for who may open the process pages, and the install guide (phones only). */
import { useQuery } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { P, useAccess } from '@/auth/access'
import { useTenantContext } from '@/auth/useTenantContext'
import { InstallHint } from '@/components/layout/InstallHint'
import { definitionsApi } from '@/api/definitions'
import { instancesApi } from '@/api/instances'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { useInstalledModules } from '@/hooks/useInstalledModules'
import { getHomePanels } from '@/modules/registry'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { GLOSSARY } from '@/i18n/glossary'
import { ModulesFirstLoginHint } from './ModulesFirstLoginHint'
import { FirstStepsChecklist } from './FirstStepsChecklist'
import { MyTasksCard } from './MyTasksCard'
import { dashboardMessages } from './dashboardMessages'
import { definitionLabel } from './definitionLabels'
import { Banner } from '@/components/ui/Banner'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Skeleton } from '@/components/ui/Skeleton'
import { fillFeedback } from '@/components/ui/feedbackMessages'
import { classifyError, type RendererState } from '@/utils/classifyError'

/** The page of the running processes the tile counts. The list answers one page and no total, so the number
 *  of the tile is the number of that page; a longer list is shown as a lower bound ("25+"), never as a
 *  total the server did not give. */
const RUNNING_PAGE_SIZE = 25

export default function TenantDashboardPage(): JSX.Element {
  const { tenantDisplayName, isUnknown } = useTenantContext()
  const locale = useUiLocale()
  const t = dashboardMessages[locale]
  const tenantKeys = useTenantScopedQueryKeys()
  const access = useAccess()
  const can = (p: string) => access.isReady && access.can(p)
  // The process cards need the permission that opens the process page (the menu's own gates).
  const canReadDefinitions = can(P.DefinitionsRead)
  const canReadInstances = can(P.InstancesRead)

  const { data: definitions, isLoading: loadingDefs, isError: errorDefs, error: defsError, refetch: refetchDefs } = useQuery({
    queryKey: tenantKeys.definitions.list({ page_size: 5 }),
    queryFn: () => definitionsApi.list({ page_size: 5 }),
    enabled: canReadDefinitions,
  })

  // The number of the running processes (the list of the running processes answers one page and no total).
  const { data: running, isLoading: loadingRunning, isError: errorRunning } = useQuery({
    queryKey: tenantKeys.instances.list({ status: ['ACTIVE'], page_size: RUNNING_PAGE_SIZE }),
    queryFn: () => instancesApi.list({ status: ['ACTIVE'], page_size: RUNNING_PAGE_SIZE }),
    enabled: canReadInstances,
  })

  const { data: installedModules } = useInstalledModules()
  const homePanels = access.isReady ? getHomePanels(installedModules ?? [], (p) => access.can(p)) : []

  const definitionsState: RendererState = loadingDefs ? 'loading' : errorDefs ? classifyError(defsError) : 'success'
  // The number the tile shows, and whether the list of the running processes is longer than the page.
  const runningCount = running?.items.length ?? 0
  const runningMore = (running?.next_cursor ?? null) !== null

  return (
    <div className="lf-dashboard" data-testid="tenant-dashboard">
      <div data-testid="tenant-dashboard-heading">
        <PageHeader title={tenantDisplayName} />
      </div>

      {isUnknown && (
        <div data-testid="tenant-unknown-banner">
          <Banner tone="warning">{t.tenantUnknown}</Banner>
        </div>
      )}

      {can(P.TasksRead) && <MyTasksCard />}

      <ModulesFirstLoginHint />

      <FirstStepsChecklist />

      {homePanels.length > 0 && (
        <div className="lf-dashboard__panels" data-testid="tenant-dashboard-home-panels">
          {homePanels.map((p) => (
            <p.panel key={p.moduleId} />
          ))}
        </div>
      )}

      {(canReadDefinitions || canReadInstances) && (
        <div className="lf-dashboard__grid" data-testid="tenant-dashboard-grid">
          {canReadDefinitions && (
            <section className="lf-card" data-testid="tile-definitions">
              <div className="lf-card__head">
                <h2 className="lf-card__title">{t.recentDefinitions}</h2>
              </div>
              <div className="lf-card__body">
                <QueryStateBoundary state={definitionsState} onRetry={() => { void refetchDefs() }} columns={[{ widthPercent: 100 }]}>
                  {(definitions?.items ?? []).slice(0, 5).map((d) => (
                    <div key={d.id}>
                      <Link to={`/definitions/${encodeURIComponent(d.id)}`} title={d.name}>
                        {definitionLabel(d.name, locale)}
                      </Link>
                    </div>
                  ))}
                  {(!definitions?.items || definitions.items.length === 0) && <p className="lf-muted">{t.noDefinitions}</p>}
                </QueryStateBoundary>
              </div>
            </section>
          )}

          {/* The number of the running processes (the page the list answers; a longer list is a lower bound). */}
          {canReadInstances && (
            <section className="lf-card" data-testid="tile-instances">
              <div className="lf-card__head">
                <h2 className="lf-card__title">{GLOSSARY['nav.runningProcesses'][locale]}</h2>
                {loadingRunning ? (
                  <Skeleton width={40} />
                ) : errorRunning ? null : (
                  <span
                    className="lf-count"
                    data-testid="tile-instances-count"
                    /* T-5435: a screen reader does not announce an aria-label on a plain span, so the
                       *  count carries a role that takes one (the finding of the GUI review of 31 Dec). */
                    role="status"
                    aria-label={runningMore ? fillFeedback(t.runningProcessesAtLeast, { n: runningCount }) : undefined}
                  >
                    {runningCount}
                    {runningMore ? '+' : ''}
                  </span>
                )}
              </div>
              <div className="lf-card__body">
                <Link to="/instances" data-testid="tile-instances-link">{t.openInstances}</Link>
              </div>
            </section>
          )}
        </div>
      )}

      <InstallHint />
    </div>
  )
}
