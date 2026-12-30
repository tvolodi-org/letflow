/** MaintenancePlanRunPanel — BP-MAINTENANCE-26 (M-7 B, REQ-916), the run button of the plans screen (G2, slice
 *  g2-2). The panel on top of the plans table: a planner who holds BOTH MaintenancePlanManage and
 *  MaintenanceOrderManage makes the orders of every due date inside the horizon now (`POST /plans/run`; the
 *  body is empty — the route refuses every key). The answer is the summary of the run: the orders made, the
 *  ones that existed already, the ones that wait for the next run (over the caps), the periods skipped, the
 *  retired cards and the entries that could not be made.
 *
 *  The server stays the authority: it answers 403 when the caller may not make work orders, and the panel says
 *  so in words. The reason of an entry that could not be made is a word of the server's own vocabulary
 *  (`Letflow.Modules.Maintenance.Plans.reason_text/1`): a reason the catalogue knows has its own words, an
 *  unknown one gets the generic text — the raw code never reaches the screen.
 *
 *  One call at a time: the button and the confirm button are disabled while the run is in the air, so a
 *  second click makes no second call. A second run of the same day makes no new orders (the server answers
 *  the same records as "existing") — that is the server's own rule, not a check of the screen. */
import { useRef, useState } from 'react'
import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useAccess } from '@/auth/access'
import { useAuth } from '@/auth/AuthContext'
import { Button } from '@/components/ui/Button'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { maintenanceApi, type PlanRunSummary } from './maintenance.api'
import { maintenanceQueryKeys } from './maintenanceQueryKeys'
import { MAINTENANCE_ORDER_MANAGE, MAINTENANCE_PLAN_MANAGE } from './maintenancePermissions'
import { REASONS, errorMessageId } from './maintenanceModel'
import { formatDate } from '@/i18n/format'

/** The message id of the reason of one entry that could not be made. The server sends a word of its own
 *  vocabulary; a reason the catalogue knows has its own words, an unknown one gets the generic text (the raw
 *  code never reaches the screen). */
function failureReasonId(reason: string): string {
  return (REASONS as readonly string[]).includes(reason) ? `maintenance.error.${reason}` : 'maintenance.error.unknown'
}

/** The message id of the refusal of the run. The 403 is the server's answer to a caller who may not make work
 *  orders; the other refusals carry their own reason (`errorMessageId` reads it). */
function runErrorId(err: unknown): string {
  const status = (err as { status?: number } | null | undefined)?.status
  if (status === 403) return 'maintenance.plans.runForbidden'
  return errorMessageId(err)
}

export default function MaintenancePlanRunPanel() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const queryClient = useQueryClient()

  const [confirming, setConfirming] = useState(false)
  const [summary, setSummary] = useState<PlanRunSummary | null>(null)
  // One call at a time: the buttons are disabled while the run is in the air, but the state of a button
  // arrives a tick later — the flag closes that gap.
  const inFlight = useRef(false)

  // The route needs BOTH atoms: MaintenancePlanManage to read the plans and MaintenanceOrderManage to make
  // the orders. A user without one of them sees no button and a line that says who may run.
  const canRun = can(MAINTENANCE_PLAN_MANAGE) && can(MAINTENANCE_ORDER_MANAGE)

  const run = useMutation({
    mutationFn: () => maintenanceApi.runPlans(),
    onSuccess: (after) => {
      setConfirming(false)
      setSummary(after)
      // The run made orders: the lists of the module are read again (the orders and the calendar of the due
      // work read the orders of the plans).
      void queryClient.invalidateQueries({ queryKey: maintenanceQueryKeys.all(tenantId) })
    },
    onSettled: () => {
      inFlight.current = false
    },
  })

  const start = () => {
    if (inFlight.current) return
    inFlight.current = true
    run.mutate()
  }

  return (
    <div data-testid="plans-run-panel">
      {canRun ? (
        <Button
          variant="primary"
          size="md"
          loading={run.isPending}
          disabled={run.isPending}
          data-testid="plans-run"
          onClick={() => {
            run.reset()
            setConfirming(true)
          }}
        >
          {t('maintenance.plans.run')}
        </Button>
      ) : (
        /* The action is not there: the line says who may run (owner checklist item 23). */
        <p className="lf-hint" data-testid="plans-no-run-right">
          {t('maintenance.plans.noRunRight')}
        </p>
      )}
      {run.isPending && (
        <p className="lf-hint" data-testid="plans-run-running">
          {t('maintenance.plans.running')}
        </p>
      )}
      {summary !== null && (
        <div data-testid="plans-run-result">
          <p className="lf-hint" data-testid="plans-run-result-title">
            {t('maintenance.plans.result')}
          </p>
          <dl className="lf-dl">
            <dt>{t('maintenance.plans.made')}</dt>
            <dd className="mono" data-testid="plans-run-made">
              {summary.made}
            </dd>
            <dt>{t('maintenance.plans.existing')}</dt>
            <dd className="mono" data-testid="plans-run-existing">
              {summary.existing}
            </dd>
            <dt>{t('maintenance.plans.waiting')}</dt>
            <dd className="mono" data-testid="plans-run-waiting">
              {summary.waiting}
            </dd>
            <dt>{t('maintenance.plans.skippedPeriods')}</dt>
            <dd className="mono" data-testid="plans-run-skipped">
              {summary.skipped_periods}
            </dd>
            <dt>{t('maintenance.plans.cardsInactive')}</dt>
            <dd className="mono" data-testid="plans-run-inactive">
              {summary.cards_inactive}
            </dd>
          </dl>
          {summary.failed_count > 0 && (
            <>
              <p data-testid="plans-run-failed-title">{t('maintenance.plans.failedTitle')}</p>
              <ul data-testid="plans-run-failed">
                {summary.failed.map((f, index) => (
                  <li key={`${f.asset_card_id}-${f.work_key}-${f.date}-${index}`} data-testid={`plans-run-failed-${index}`}>
                    {t('maintenance.plans.failedRow', {
                      card: f.asset_card_id,
                      work: f.work_key,
                      date: formatDate(f.date),
                      reason: t(failureReasonId(f.reason)),
                    })}
                  </li>
                ))}
              </ul>
            </>
          )}
        </div>
      )}
      <ConfirmDialog
        open={confirming}
        title={t('maintenance.plans.runConfirmTitle')}
        body={t('maintenance.plans.runConfirmBody')}
        confirmText={t('maintenance.plans.run')}
        cancelText={t('maintenance.common.cancel')}
        isLoading={run.isPending}
        error={run.isError ? t(runErrorId(run.error)) : null}
        onCancel={() => setConfirming(false)}
        onConfirm={start}
      />
    </div>
  )
}
