/** MaintenancePlanPage — BP-MAINTENANCE-29 (M-9), the screen part, and BP-MAINTENANCE-28 (M-8, REQ-923 part 3):
 *  the equipment item page of the maintenance module. Two tabs of one equipment card: `Plan` (the next due dates
 *  of `GET /cards/:id/plan` and, for a holder of MaintenancePlanManage and MaintenanceOrderManage, the move of one
 *  date — `POST /cards/:id/plan/move`) and `Meters` (the meters of the card and the reading a technician enters,
 *  REQ-923 part 3). The tab `Meters` shows to a holder of MaintenanceMeterReadingEnter only; the server stays the
 *  authority. The change history (the audit rows) has no read route yet and is not shown. */
import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { Link, useParams } from 'react-router-dom'
import { useAccess } from '@/auth/access'
import { useAuth } from '@/auth/AuthContext'
import { useToast } from '@/hooks/useToast'
import { Button } from '@/components/ui/Button'
import { DateField } from '@/components/ui/DateField'
import { Dialog } from '@/components/ui/Dialog'
import { Field } from '@/components/ui/Field'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { DetailTabs } from '@/components/ui/listDetail'
import { classifyError } from '@/utils/classifyError'
import MaintenanceCardClassSection from './MaintenanceCardClassSection'
import { MaintenanceIntlProvider } from './MaintenanceIntlProvider'
import MaintenanceMetersPanel from './MaintenanceMetersPanel'
import { maintenanceApi, MOVE_SCOPES, type MoveScope, type PlanDueEntry } from './maintenance.api'
import { maintenanceQueryKeys } from './maintenanceQueryKeys'
import {
  MAINTENANCE_METER_READING_ENTER,
  MAINTENANCE_ORDER_MANAGE,
  MAINTENANCE_PLAN_MANAGE,
  MAINTENANCE_READ,
} from './maintenancePermissions'
import { errorMessageId } from './maintenanceModel'
import { formatDate } from '@/i18n/format'

export default function MaintenancePlanPage() {
  return (
    <MaintenanceIntlProvider>
      <MaintenancePlanScreen />
    </MaintenanceIntlProvider>
  )
}

function MaintenancePlanScreen() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const { cardId = '' } = useParams<{ cardId: string }>()
  const queryClient = useQueryClient()
  const toast = useToast()
  const [tab, setTab] = useState('plan')
  const [moving, setMoving] = useState<PlanDueEntry | null>(null)
  const [newDate, setNewDate] = useState('')
  const [scope, setScope] = useState<MoveScope>('this_date')
  const [reason, setReason] = useState('')
  const [dateError, setDateError] = useState<string | null>(null)

  const canRead = can(MAINTENANCE_READ)
  // BP-MAINTENANCE-24: a holder of the plan permission links the class from the panel of the tab Plan.
  const canManage = can(MAINTENANCE_PLAN_MANAGE)
  const canMove = can(MAINTENANCE_PLAN_MANAGE) && can(MAINTENANCE_ORDER_MANAGE)
  // M-8: the tab with the readings shows to a holder of the narrow atom only (the server refuses the others).
  const canEnterReading = can(MAINTENANCE_METER_READING_ENTER)

  const plan = useQuery({
    queryKey: maintenanceQueryKeys.plan(tenantId, cardId),
    queryFn: () => maintenanceApi.cardPlan(cardId),
    enabled: canRead && cardId !== '',
    retry: false,
  })

  const move = useMutation({
    mutationFn: (entry: PlanDueEntry) =>
      maintenanceApi.moveDue(cardId, {
        work_key: entry.work_key,
        due_date: entry.date,
        new_date: newDate,
        scope,
        ...(reason.trim() === '' ? {} : { reason: reason.trim() }),
      }),
    onSuccess: (view) => {
      toast.success(t(view.changed ? 'maintenance.plan.moved' : 'maintenance.plan.unchanged', { date: formatDate(view.planned_date, undefined, intl.locale) }))
      setMoving(null)
      void queryClient.invalidateQueries({ queryKey: maintenanceQueryKeys.plan(tenantId, cardId) })
    },
  })

  const workName = (key: string) => plan.data?.works.find((w) => w.key === key)?.name ?? key
  const entries = plan.data?.due ?? []

  const open = (entry: PlanDueEntry) => {
    move.reset()
    setNewDate('')
    setScope('this_date')
    setReason('')
    setDateError(null)
    setMoving(entry)
  }

  const planPanel = (
    <QueryStateBoundary
      state={plan.isError ? classifyError(plan.error) : plan.isLoading ? 'loading' : 'success'}
      onRetry={() => void plan.refetch()}
    >
      {plan.data?.class == null ? (
        <div className="lf-plan__body" data-testid="plan-empty">
          <p className="lf-plan__empty">{t('maintenance.plan.empty')}</p>
          {/* BP-MAINTENANCE-24: a holder of the plan permission links the class from here; a reader keeps
              the way to the asset cards. */}
          {canManage ? (
            <MaintenanceCardClassSection cardId={cardId} />
          ) : (
            <Link to="/admin/assets/cards" className="lf-btn lf-btn--primary" data-testid="plan-empty-action">
              {t('maintenance.plan.emptyAction')}
            </Link>
          )}
        </div>
      ) : (
        <div className="lf-plan__body" data-testid="plan-body">
          <MaintenanceCardClassSection cardId={cardId} />
          <div className="lf-table-wrap lf-plan__due">
          <table className="lf-table" data-testid="plan-table">
            <thead>
              <tr>
                <th>{t('maintenance.plan.date')}</th>
                <th>{t('maintenance.plan.work')}</th>
                <th>{t('maintenance.plan.includes')}</th>
              </tr>
            </thead>
            <tbody>
              {entries.map((e) => (
                <tr key={`${e.date}|${e.work_key}`} data-testid="plan-row">
                  <td className="mono">{formatDate(e.date, undefined, intl.locale)}</td>
                  <td>
                    {workName(e.work_key)}
                    {canMove && (
                      <div>
                        <Button
                          variant="ghost"
                          size="sm"
                          onClick={() => open(e)}
                          aria-label={t('maintenance.plan.moveLabel', { work: workName(e.work_key), date: formatDate(e.date, undefined, intl.locale) })}
                          data-testid="plan-move"
                        >
                          {t('maintenance.plan.move')}
                        </Button>
                      </div>
                    )}
                  </td>
                  <td>{e.includes.map(workName).join(', ')}</td>
                </tr>
              ))}
            </tbody>
          </table>
          </div>
          <p className="lf-plan__note" data-testid="plan-history-note">{t('maintenance.plan.history')}</p>
        </div>
      )}
    </QueryStateBoundary>
  )

  return (
    <div className="lf-plan">
      <PageHeader eyebrow={t('maintenance.common.eyebrow')} title={t('maintenance.equipment.title')} lede={t('maintenance.equipment.lede')} />
      <DetailTabs
        aria-label={t('maintenance.tabs.label')}
        selected={tab}
        onChange={setTab}
        tabs={[
          { id: 'plan', label: t('maintenance.tabs.plan'), panel: planPanel },
          ...(canEnterReading
            ? [{ id: 'meters', label: t('maintenance.tabs.meters'), panel: <MaintenanceMetersPanel cardId={cardId} /> }]
            : []),
        ]}
      />
      <Dialog
        open={moving != null}
        title={t('maintenance.plan.moveTitle')}
        confirmText={t('maintenance.plan.move')}
        cancelText={t('maintenance.common.cancel')}
        isLoading={move.isPending}
        error={move.isError ? t(errorMessageId(move.error)) : null}
        onCancel={() => setMoving(null)}
        onConfirm={() => {
          if (newDate === '') {
            setDateError(t('maintenance.plan.newDateRequired'))
            return
          }
          setDateError(null)
          if (moving != null) move.mutate(moving)
        }}
        testId="plan-move-dialog"
      >
        {moving != null && (
          <p>{t('maintenance.plan.moveBody', { work: workName(moving.work_key), date: formatDate(moving.date, undefined, intl.locale) })}</p>
        )}
        <DateField
          label={t('maintenance.plan.newDate')}
          value={newDate}
          onChange={setNewDate}
          error={dateError ?? undefined}
          data-testid="plan-new-date"
        />
        <Select
          name="scope"
          label={t('maintenance.plan.scope')}
          width="m"
          value={scope}
          options={MOVE_SCOPES.map((s) => ({
            value: s,
            label: t(s === 'this_date' ? 'maintenance.plan.scopeThis' : 'maintenance.plan.scopeSeries'),
          }))}
          onChange={(v) => setScope(v as MoveScope)}
        />
        <Field label={t('maintenance.plan.reason')}>
          <input
            className="lf-control"
            value={reason}
            maxLength={500}
            onChange={(e) => setReason(e.target.value)}
            data-testid="plan-reason"
          />
        </Field>
      </Dialog>
    </div>
  )
}
