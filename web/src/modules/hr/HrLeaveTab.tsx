/** HrLeaveTab — the tab "Leave" of the employee card (HR slice H5, build row H5-6; design
 *  `docs/bp/hr/h5-vacation.md` sections 1 to 3; BP-HR-51, BP-HR-52).
 *
 *  It shows the balance register of the card (the recorded movements and their sum), takes a correction
 *  with a reason (R7) and holds the leave application behind the button "Leave": the draft is saved to
 *  be counted by the server, approved or marked not needed, and then gives the leave order, which opens
 *  in the order screen. Every rule (R1 to R7) is the server's; the screen shows its answer. */
import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useNavigate } from 'react-router-dom'
import { useQueryKeyTenantId } from '@/api/useTenantScopedQueryKeys'
import { useHrQueryKeys } from './hrQueryKeys'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { DataTable } from '@/components/ui/DataTable'
import { DateField } from '@/components/ui/DateField'
import { Field } from '@/components/ui/Field'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { useToast } from '@/hooks/useToast'
import { formatDate, localDayIso } from '@/i18n/format'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { hrApi } from './hr.api'
import { hrCalendarApi, hrCalendarQueryKeys } from './hrCalendar.api'
import { EMPTY_LEAVE, LeaveFields, LeavePreviewLines, leaveAttrs, type LeaveValues } from './HrLeaveForms'
import {
  addDays,
  hrLeaveApi,
  leaveRefusalId,
  leaveRefusalYear,
  type LeaveAccrualLine,
  type LeaveApplication,
  type LeaveMovement,
} from './hrLeave.api'

/** The day of the tenant, as the working calendar of the server names it (the tenant settings are not
 *  readable by an HR officer). The day of the browser stands in until it has answered. */
function useTenantToday(): string {
  const tenantId = useQueryKeyTenantId()
  const [local] = useState(localDayIso)
  const year = Number(local.slice(0, 4))
  const calendar = useQuery({
    queryKey: hrCalendarQueryKeys.year(tenantId, year),
    queryFn: () => hrCalendarApi.year(year),
    retry: false,
  })
  return calendar.data?.today ?? local
}

/** The application of one leave: draft, then approved (or not needed), then the order. */
function LeaveApplicationForm({ cardId, onClose }: { cardId: string; onClose: () => void }) {
  const intl = useIntl()
  const locale = useUiLocale()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const navigate = useNavigate()
  const toast = useToast()
  const queryClient = useQueryClient()
  const keys = useHrQueryKeys()

  const today = useTenantToday()
  const [typedDate, setApplicationDate] = useState<string | null>(null)
  const applicationDate = typedDate ?? today
  const [values, setValues] = useState<LeaveValues>(EMPTY_LEAVE)
  const [notNeeded, setNotNeeded] = useState(false)
  const [reason, setReason] = useState('')
  const [wantedDays, setWantedDays] = useState('')
  const [application, setApplication] = useState<LeaveApplication | null>(null)
  /** What the last count was made of: an edit after it makes the count and its warnings stale. */
  const [counted, setCounted] = useState('')
  const draftKey = (date: string, next: LeaveValues) => JSON.stringify([date, leaveAttrs(next)])

  /** Saves the draft (the first save creates it): the answer carries the server's count and warnings. */
  async function saveDraft(next: LeaveValues, current: LeaveApplication | null): Promise<LeaveApplication> {
    const attrs = { application_date: applicationDate, ...leaveAttrs(next) }
    const saved = current
      ? await hrLeaveApi.updateApplication(current.record_id, { pay_month: null, ...attrs })
      : await hrLeaveApi.createApplication({ employee_id: cardId, ...attrs })
    setApplication(saved)
    setCounted(draftKey(applicationDate, next))
    return saved
  }

  const action = useMutation({
    mutationFn: async (what: 'save' | 'propose' | 'approve' | 'notNeeded' | 'delete' | 'order') => {
      if (what === 'save') {
        await saveDraft(values, application)
      } else if (what === 'propose') {
        // "End date for N days": the server counts; the end moves on by the days it did not count.
        const wanted = Number(wantedDays)
        // A span of public holidays only is refused as a draft (R3): the end moves on by one day.
        let end = addDays(values.date_from, wanted - 1)
        let saved = application
        for (let i = 0; ; i++) {
          try {
            saved = await saveDraft({ ...values, date_to: end }, saved)
          } catch (err) {
            if (i >= 30 || leaveRefusalId(err) !== 'hr.leave.refusal.leave_days_zero') throw err
            end = addDays(end, 1)
            continue
          }
          setValues({ ...values, date_to: end })
          if (i >= 30 || !saved.count || saved.count.days >= wanted) break
          end = addDays(end, wanted - saved.count.days)
        }
      } else if (what === 'approve' && application) {
        // The button is held while the draft differs from the counted one: nothing to save here.
        setApplication(await hrLeaveApi.approveApplication(application.record_id))
      } else if (what === 'notNeeded') {
        setApplication(
          await hrLeaveApi.createApplication({
            employee_id: cardId,
            application_date: applicationDate,
            not_needed_reason: reason,
          }),
        )
      } else if (what === 'delete' && application) {
        await hrLeaveApi.deleteApplication(application.record_id)
        onClose()
      } else if (what === 'order' && application) {
        const order = await hrApi.createOrder({
          kind: 'leave',
          order_date: today,
          basis: t('hr.leave.orderBasis', { date: formatDate(applicationDate, undefined, locale) }),
          employees: [cardId],
          // An application that is not needed holds no dates: the order gets the typed ones.
          body: { application_id: application.record_id, ...(notNeeded ? leaveAttrs(values) : {}) },
        })
        void queryClient.invalidateQueries({ queryKey: keys.all() })
        navigate(`/admin/hr/orders/${encodeURIComponent(order.record_id)}`)
      }
    },
    onSuccess: (_, what) => {
      if (what === 'approve') toast.success(t('hr.leave.application.approvedToast'))
    },
  })

  const state = application?.state
  const done = state === 'approved' || state === 'not_needed'
  const busy = action.isPending
  const datesReady = values.date_from !== '' && values.date_to !== ''
  const wanted = Number(wantedDays)
  const stale = state === 'draft' && draftKey(applicationDate, values) !== counted

  return (
    <section className="lf-card" aria-labelledby="hr-leave-application-title">
      <div className="lf-card__head">
        <h3 className="lf-card__title" id="hr-leave-application-title">
          {t('hr.leave.application.title')}
        </h3>
      </div>
      <div className="lf-card__body lf-form">
        {action.isError && (
          <Banner tone="danger">{t(leaveRefusalId(action.error), { year: leaveRefusalYear(action.error) })}</Banner>
        )}
        <DateField
          label={t('hr.leave.field.applicationDate')}
          value={applicationDate}
          disabled={done}
          onChange={setApplicationDate}
        />
        {!application && (
          <Checkbox label={t('hr.leave.application.notNeeded')} checked={notNeeded} onChange={setNotNeeded} />
        )}
        {notNeeded && (
          <Field label={t('hr.leave.application.notNeededReason')} width="m">
            <input id="hr-leave-not-needed-reason" value={reason} disabled={done} onChange={(e) => setReason(e.target.value)} />
          </Field>
        )}
        <LeaveFields values={values} onChange={setValues} disabled={state === 'approved'} />
        {!notNeeded && !done && (
          <>
            <Field label={t('hr.leave.field.wantedDays')} hint={t('hr.leave.field.wantedDaysHint')} width="s">
              <input id="hr-leave-wanted-days" inputMode="numeric" value={wantedDays} onChange={(e) => setWantedDays(e.target.value)} />
            </Field>
            <div className="lf-btn-row">
              <Button
                variant="secondary"
                size="sm"
                disabled={busy || values.date_from === '' || !Number.isInteger(wanted) || wanted < 1 || wanted > 366}
                onClick={() => action.mutate('propose')}
                data-testid="hr-leave-propose"
              >
                {t('hr.leave.application.propose')}
              </Button>
            </div>
          </>
        )}
        {application && state === 'draft' && !stale && <LeavePreviewLines preview={application} />}
        {stale && (
          <p className="lf-hint" id="hr-leave-recount" data-testid="hr-leave-recount">
            {t('hr.leave.application.recount')}
          </p>
        )}
        {state === 'approved' && (
          <p data-testid="hr-leave-approved">{t('hr.leave.application.approved', { days: application?.counted_days ?? 0 })}</p>
        )}
        {state === 'not_needed' && <p data-testid="hr-leave-not-needed-done">{t('hr.leave.application.notNeededDone')}</p>}
        {!done && !(notNeeded ? reason.trim() !== '' : datesReady) && (
          <p className="lf-hint" id="hr-leave-form-hint">
            {t(notNeeded ? 'hr.leave.application.needReason' : 'hr.leave.application.needDates')}
          </p>
        )}
        {done && !datesReady && notNeeded && <p className="lf-hint">{t('hr.leave.application.needDates')}</p>}
        <div className="lf-btn-row">
          {done ? (
            <Button
              variant="primary"
              loading={busy}
              disabled={notNeeded && !datesReady}
              onClick={() => action.mutate('order')}
              data-testid="hr-leave-create-order"
            >
              {t('hr.leave.application.createOrder')}
            </Button>
          ) : notNeeded ? (
            <Button
              variant="primary"
              loading={busy}
              disabled={reason.trim() === ''}
              onClick={() => action.mutate('notNeeded')}
              data-testid="hr-leave-mark-not-needed"
            >
              {t('hr.leave.application.markNotNeeded')}
            </Button>
          ) : (
            <>
              <Button
                variant={application ? 'secondary' : 'primary'}
                loading={busy}
                disabled={!datesReady}
                onClick={() => action.mutate('save')}
                data-testid="hr-leave-save"
              >
                {t('hr.leave.application.save')}
              </Button>
              {application && (
                <>
                  <Button variant="primary" loading={busy} disabled={stale} onClick={() => action.mutate('approve')} data-testid="hr-leave-approve">
                    {t('hr.leave.application.approve')}
                  </Button>
                  <Button variant="ghost" disabled={busy} onClick={() => action.mutate('delete')} data-testid="hr-leave-delete">
                    {t('hr.leave.application.delete')}
                  </Button>
                </>
              )}
            </>
          )}
          {(!application || done) && (
            <Button variant="ghost" disabled={busy} onClick={onClose}>
              {t('hr.leave.application.close')}
            </Button>
          )}
        </div>
      </div>
    </section>
  )
}

/** The correction of the balance (R7): a signed number of days and a reason. */
function CorrectionForm({ cardId, onDone }: { cardId: string; onDone: () => void }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const toast = useToast()
  const queryClient = useQueryClient()
  const keys = useHrQueryKeys()
  const [days, setDays] = useState('')
  const [reason, setReason] = useState('')
  const save = useMutation({
    mutationFn: () => hrLeaveApi.correct(cardId, { days: days.trim().replace(',', '.'), reason }),
    onSuccess: () => {
      toast.success(t('hr.leave.correction.saved'))
      void queryClient.invalidateQueries({ queryKey: keys.leaveBalance(cardId) })
      onDone()
    },
  })
  return (
    <div className="lf-form" data-testid="hr-leave-correction">
      {save.isError && <Banner tone="danger">{t(leaveRefusalId(save.error))}</Banner>}
      <Field label={t('hr.leave.correction.days')} hint={t('hr.leave.correction.daysHint')} width="s">
        <input id="hr-leave-correction-days" value={days} onChange={(e) => setDays(e.target.value)} />
      </Field>
      <Field label={t('hr.leave.correction.reason')} width="m">
        <input id="hr-leave-correction-reason" value={reason} onChange={(e) => setReason(e.target.value)} />
      </Field>
      <div className="lf-btn-row">
        <Button variant="primary" loading={save.isPending} onClick={() => save.mutate()} data-testid="hr-leave-correction-save">
          {t('hr.leave.correction.save')}
        </Button>
        <Button variant="ghost" disabled={save.isPending} onClick={onDone}>
          {t('hr.leave.correction.cancel')}
        </Button>
      </div>
    </div>
  )
}

export function HrLeaveTab({
  cardId,
  working,
  readOnly = false,
}: {
  cardId: string
  working: boolean
  /** A dismissed card (H4 design D5): the balance is shown and nothing is written from it. */
  readOnly?: boolean
}) {
  const intl = useIntl()
  const locale = useUiLocale()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const keys = useHrQueryKeys()
  const [form, setForm] = useState<'application' | 'correction' | null>(null)
  const balance = useQuery({
    queryKey: keys.leaveBalance(cardId),
    queryFn: () => hrLeaveApi.balance(cardId),
    retry: false,
  })
  /** A caller without the HR access is refused by the server: the tab shows the notice of the SPA. */
  const status = (balance.error as { status?: number } | null | undefined)?.status
  const forbidden = balance.isError && (status === 401 || status === 403)

  return (
    <>
      {form === 'application' && <LeaveApplicationForm cardId={cardId} onClose={() => setForm(null)} />}
      <section className="lf-card" aria-labelledby="hr-leave-balance-title">
        <div className="lf-card__head">
          <h3 className="lf-card__title" id="hr-leave-balance-title">
            {t('hr.leave.balance.title')}
          </h3>
          {working && form === null && (
            <Button variant="primary" size="sm" onClick={() => setForm('application')} data-testid="hr-leave-start">
              {t('hr.leave.start')}
            </Button>
          )}
        </div>
        <div className="lf-card__body">
          {!working && <p className="lf-hint" data-testid="hr-leave-not-working">{t('hr.leave.refusal.employee_not_working')}</p>}
          <QueryStateBoundary
            state={balance.isLoading ? 'loading' : forbidden ? 'permission-denied' : 'success'}
            onRetry={() => void balance.refetch()}
          >
            {balance.isError && (
              <Banner
                tone="danger"
                action={
                  <Button variant="secondary" size="sm" onClick={() => void balance.refetch()}>
                    {t('hr.employees.retry')}
                  </Button>
                }
              >
                {t('hr.leave.balance.loadError')}
              </Banner>
            )}
            {balance.data && (
              <>
                <p data-testid="hr-leave-balance">{t('hr.leave.balance.sum', { days: balance.data.balance })}</p>
                <p className="lf-hint">{t('hr.leave.balance.hint')}</p>
                {/* The balance of the employee is the earned days plus the recorded movements.
                    The server computes both on the read (nothing is stored): a card with no
                    assignment has no earned days, so no earned-days line is drawn. */}
                <dl className="lf-dl" data-testid="hr-leave-balance-facts">
                  <dt>{t('hr.leave.balance.recalculated')}</dt>
                  <dd className="mono" data-testid="hr-leave-recalculated">
                    {balance.data.recalculated_balance}
                  </dd>
                  {balance.data.earned !== null && (
                    <>
                      <dt>{t('hr.leave.balance.earned')}</dt>
                      <dd className="mono" data-testid="hr-leave-earned">
                        {balance.data.earned}
                      </dd>
                    </>
                  )}
                  <dt>{t('hr.leave.balance.asOf')}</dt>
                  <dd className="mono" data-testid="hr-leave-as-of">
                    {formatDate(balance.data.as_of, undefined, locale)}
                  </dd>
                </dl>
                <h4 className="lf-card__title">{t('hr.leave.accrual.title')}</h4>
                <DataTable
                  data={balance.data.accrual ?? []}
                  getRowId={(row: LeaveAccrualLine) => row.date}
                  emptyMessage={t('hr.leave.accrual.empty')}
                  tableProps={{ 'data-testid': 'hr-leave-accrual' }}
                  columns={[
                    {
                      key: 'date',
                      label: t('hr.leave.accrual.date'),
                      mono: true,
                      render: (row: LeaveAccrualLine) => formatDate(row.date, undefined, locale),
                    },
                    { key: 'days', label: t('hr.leave.accrual.days'), mono: true, render: (row: LeaveAccrualLine) => row.days },
                  ]}
                />
                <DataTable
                  data={balance.data.movements}
                  getRowId={(row: LeaveMovement) => row.id}
                  emptyMessage={t('hr.leave.movements.empty.title')}
                  emptyText={t('hr.leave.movements.empty.text')}
                  tableProps={{ 'data-testid': 'hr-leave-movements' }}
                  columns={[
                    { key: 'date', label: t('hr.leave.movements.date'), mono: true, render: (row: LeaveMovement) => formatDate(row.date, undefined, locale) },
                    { key: 'kind', label: t('hr.leave.movements.kind'), render: (row: LeaveMovement) => t(`hr.leave.movement.${row.kind}`) },
                    { key: 'days', label: t('hr.leave.movements.days'), mono: true, render: (row: LeaveMovement) => row.days },
                    { key: 'reason', label: t('hr.leave.movements.reason'), render: (row: LeaveMovement) => row.reason ?? '—' },
                  ]}
                />
                {readOnly ? null : form === 'correction' ? (
                  <CorrectionForm cardId={cardId} onDone={() => setForm(null)} />
                ) : (
                  form === null && (
                    <div className="lf-btn-row">
                      <Button variant="secondary" size="sm" onClick={() => setForm('correction')} data-testid="hr-leave-correct">
                        {t('hr.leave.correction.open')}
                      </Button>
                    </div>
                  )
                )}
              </>
            )}
          </QueryStateBoundary>
        </div>
      </section>
    </>
  )
}
