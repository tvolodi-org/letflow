/** MaintenancePlansPage — BP-MAINTENANCE-26 (M-7 B, REQ-916), the plans screen (G2, slice g2-1). The plan of every
 *  equipment class: its status, the date it was resumed on and the number of its kinds of work. The classes come
 *  from `GET /classes?active=true` (the server sorts them by code and pages them by the cursor of the last code).
 *
 *  A holder of MaintenancePlanManage pauses, resumes and ends the plan of a class: `PUT /classes/:id/plan` with a
 *  body that carries exactly the key `status`. The server stays the authority — it refuses a plan that is already
 *  ended (409 `plan_ended`) and the screen says so in words. A reader sees the table and no action.
 *
 *  The list is paged like the sibling screens: the server answers at most 50 classes at a time, so the screen
 *  offers the next page instead of hiding the classes beyond the first one (owner checklist item 15).
 *
 *  The run button and the summary of the run (slice g2-2) are the panel above the table
 *  (`MaintenancePlanRunPanel`). The caps of the plan (g2-3) are the limits section below the table
 *  (`MaintenancePlanLimitsSection`). */
import { useState } from 'react'
import { useInfiniteQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useAccess } from '@/auth/access'
import { useAuth } from '@/auth/AuthContext'
import { useToast } from '@/hooks/useToast'
import { Button } from '@/components/ui/Button'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { StatusPill } from '@/components/ui/StatusPill'
import { classifyError } from '@/utils/classifyError'
import { MaintenanceIntlProvider } from './MaintenanceIntlProvider'
import MaintenancePlanLimitsSection from './MaintenancePlanLimitsSection'
import MaintenancePlanRunPanel from './MaintenancePlanRunPanel'
import { maintenanceApi, type MaintenanceClass, type PlanStatus } from './maintenance.api'
import { maintenanceQueryKeys } from './maintenanceQueryKeys'
import { MAINTENANCE_PLAN_MANAGE, MAINTENANCE_READ } from './maintenancePermissions'
import { errorMessageId, planStatusLook, planStatusMessageId } from './maintenanceModel'
import { formatDate } from '@/i18n/format'

export default function MaintenancePlansPage() {
  return (
    <MaintenanceIntlProvider>
      <MaintenancePlansScreen />
    </MaintenanceIntlProvider>
  )
}

function MaintenancePlansScreen() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const queryClient = useQueryClient()
  const toast = useToast()
  const [ending, setEnding] = useState<MaintenanceClass | null>(null)

  const canRead = can(MAINTENANCE_READ)
  const canManage = can(MAINTENANCE_PLAN_MANAGE)

  // The classes are paged: the server answers at most 50 at a time and names the next page with its cursor.
  const classes = useInfiniteQuery({
    // The key of the classes screen (G1): the same list, the same cache entry.
    queryKey: maintenanceQueryKeys.classes(tenantId, 'true'),
    queryFn: ({ pageParam }) =>
      maintenanceApi.listClasses(true, pageParam === '' ? undefined : (pageParam as string)),
    initialPageParam: '' as string,
    getNextPageParam: (last) => last.next_cursor ?? undefined,
    enabled: canRead,
    retry: false,
  })

  const change = useMutation({
    mutationFn: (variables: { classId: string; status: PlanStatus }) =>
      maintenanceApi.setPlanStatus(variables.classId, variables.status),
    onSuccess: async (after) => {
      setEnding(null)
      toast.success(
        t('maintenance.plans.changed', { code: after.code, status: t(planStatusMessageId(after.plan_status)) }),
      )
    },
    // The list is read again after EVERY write, the refused one too: a plan that was ended elsewhere leaves
    // the row stale, and the next try would be refused again (409 plan_ended). The whole family of the classes
    // is read again (every filter of the classes screen shows the status of the plan), and the record of the
    // class that changed.
    onSettled: async (_data, _error, variables) => {
      await queryClient.invalidateQueries({ queryKey: maintenanceQueryKeys.classesAll(tenantId) })
      await queryClient.invalidateQueries({ queryKey: maintenanceQueryKeys.class(tenantId, variables.classId) })
    },
  })

  const rows: MaintenanceClass[] = classes.data?.pages.flatMap((p) => p.rows) ?? []
  // A failed read of the FIRST page: the table shows the message of this screen with its retry. The states
  // the table cannot show (no permission, the server is busy) are the ones of the shared boundary. A failed
  // read of a LATER page leaves the rows that are already there, and the failure is said next to the button.
  const firstPageFailed = classes.isError && rows.length === 0
  const readState = firstPageFailed ? classifyError(classes.error) : classes.isPending ? 'loading' : 'success'
  const state = firstPageFailed && readState === 'fetch-failure' ? 'success' : readState

  const columns: DataTableColumn<MaintenanceClass>[] = [
    {
      key: 'class',
      label: t('maintenance.plans.class'),
      render: (r) => (
        <span data-testid={`plans-row-class-${r.id}`}>
          <span className="mono">{r.code}</span>
          {r.name !== '' ? ` · ${r.name}` : ''}
        </span>
      ),
    },
    {
      key: 'status',
      label: t('maintenance.classes.planStatus'),
      render: (r) => (
        <span>
          <StatusPill
            tone={planStatusLook(r.plan_status).tone}
            glyph={planStatusLook(r.plan_status).glyph}
            data-testid={`plans-row-status-${r.id}`}
          >
            {t(planStatusMessageId(r.plan_status))}
          </StatusPill>
          {/* An ended plan has no action left, and the row says why (owner checklist item 23). */}
          {r.plan_status === 'ended' ? (
            <span className="lf-hint" data-testid={`plans-row-ended-${r.id}`}>
              {' '}
              {t('maintenance.plans.endedReason')}
            </span>
          ) : null}
        </span>
      ),
    },
    {
      key: 'resumed',
      label: t('maintenance.plans.resumedOn'),
      mono: true,
      render: (r) => formatDate(r.plan_resumed_on, undefined, intl.locale) || t('maintenance.common.dash'),
    },
    { key: 'works', label: t('maintenance.plans.works'), render: (r) => String(r.work_types.length) },
    {
      key: 'actions',
      label: t('maintenance.plans.actions'),
      render: (r) => {
        // An ended plan stays ended: it has no action left.
        if (!canManage || r.plan_status === 'ended') return null
        return (
          <span className="lf-btn-row">
            {r.plan_status === 'active' && (
              <Button
                variant="ghost"
                size="sm"
                disabled={change.isPending}
                data-testid={`plans-pause-${r.id}`}
                onClick={() =>
                  change.mutate({ classId: r.id, status: 'paused' }, { onError: (err) => toast.error(t(errorMessageId(err))) })
                }
              >
                {t('maintenance.plans.pause')}
                {/* The code of the class in the accessible name of the action: a screen reader must say WHICH
                    plan the button changes. The Button takes no aria-label, so the code rides along hidden. */}
                <span className="sr-only">{` ${r.code}`}</span>
              </Button>
            )}
            {r.plan_status === 'paused' && (
              <Button
                variant="ghost"
                size="sm"
                disabled={change.isPending}
                data-testid={`plans-resume-${r.id}`}
                onClick={() =>
                  change.mutate({ classId: r.id, status: 'active' }, { onError: (err) => toast.error(t(errorMessageId(err))) })
                }
              >
                {t('maintenance.plans.resume')}
                <span className="sr-only">{` ${r.code}`}</span>
              </Button>
            )}
            <Button
              variant="secondary"
              size="sm"
              disabled={change.isPending}
              data-testid={`plans-end-${r.id}`}
              onClick={() => {
                change.reset()
                setEnding(r)
              }}
            >
              {t('maintenance.plans.end')}
              <span className="sr-only">{` ${r.code}`}</span>
            </Button>
          </span>
        )
      },
    },
  ]

  return (
    <>
      <PageHeader
        eyebrow={t('maintenance.common.eyebrow')}
        title={t('maintenance.plans.title')}
        lede={t('maintenance.plans.lede')}
      />
      <QueryStateBoundary state={state} onRetry={() => void classes.refetch()}>
        <p className="lf-hint" data-testid="plans-note">
          {t('maintenance.plans.note')}
        </p>
        {!canManage && (
          <p className="lf-hint" data-testid="plans-no-manage">
            {t('maintenance.plans.noPlanManage')}
          </p>
        )}
        {/* The run of the plans (M-7 B): a planner makes the orders of the due dates now. The panel is above the
            table of the plans — it is the action of the whole screen, not of one row. */}
        <MaintenancePlanRunPanel />
        <DataTable
          columns={columns}
          data={rows}
          isLoading={classes.isPending}
          emptyMessage={t('maintenance.plans.empty')}
          getRowId={(r) => r.id}
          error={firstPageFailed ? t('maintenance.plans.loadError') : undefined}
          onRetry={() => void classes.refetch()}
          labels={{ loading: t('maintenance.common.loading'), retry: t('maintenance.common.retry') }}
        />
        {/* The classes beyond the first page are shown, not hidden: the server answers 50 at a time. */}
        {classes.hasNextPage ? (
          <div className="lf-table-foot">
            <Button
              variant="secondary"
              size="sm"
              loading={classes.isFetchingNextPage}
              onClick={() => void classes.fetchNextPage()}
              data-testid="plans-load-more"
            >
              {t('maintenance.common.loadMore')}
            </Button>
            {/* A page that could not be read is said next to the button that asks for it. */}
            {classes.isFetchNextPageError ? (
              <p className="lf-hint" data-testid="plans-next-page-error">
                {t('maintenance.plans.nextPageError')}
              </p>
            ) : null}
          </div>
        ) : null}
      </QueryStateBoundary>
      {/* The caps of the plan (M-7 B): a section of its own below the table, for a holder of ModulesManage
          only. The screen shows nothing to anybody else. */}
      <MaintenancePlanLimitsSection />
      <ConfirmDialog
        open={ending != null}
        title={t('maintenance.plans.endTitle')}
        body={t('maintenance.plans.endBody', { code: ending?.code ?? '' })}
        confirmText={t('maintenance.plans.confirmEnd')}
        cancelText={t('maintenance.common.cancel')}
        confirmVariant="danger"
        isLoading={change.isPending}
        error={ending != null && change.isError ? t(errorMessageId(change.error)) : null}
        onCancel={() => setEnding(null)}
        onConfirm={() => {
          if (ending != null) change.mutate({ classId: ending.id, status: 'ended' })
        }}
      />
    </>
  )
}
