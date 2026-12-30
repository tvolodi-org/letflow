/** HrOrderPage — one order (HR slice H2, build row W1; design `docs/bp/hr/h2-order-engine.md` 5 and 6,
 *  BP-HR-21 and BP-HR-22). The same component is the draft form of a new order and the record of a saved
 *  one: the order register opens it in its detail pane (the rule 2a of the design system: one record is
 *  read and written in the pane of the list, never on a page of its own).
 *
 *  A draft can be changed and deleted; "Execute and approve" gives it the number of its series and
 *  moves it to `approved`; an approved, printed or closed order is cancelled by another order (the
 *  officer writes the reason and the basis of the cancellation, the server creates the cancelling
 *  draft). An order that is not a draft is fixed text (T-5393): every field of its form is closed and
 *  the controls that add or remove a line or a date are not shown. A hiring order shows its employee
 *  the same way, without an amount. The order of a kind `cancellation` keeps the employees of the
 *  order it cancels: once it is not a draft they are shown, never changed.
 *
 *  "Print" (format and language) gives the filled form of an approved or printed order; the server moves
 *  the order to `printed`. When the order cannot be printed the button is disabled and says why.
 *
 *  The section "History" under the order shows the facts of its life (T-4829, the gap analysis P-03,
 *  BP-HR-23): what happened, who did it and when, oldest first. The route is the one of the gap
 *  analysis P-02 (`GET /orders/:id/history`).
 */
import { useEffect, useRef, useState, type ReactNode } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useNavigate } from 'react-router-dom'
import { useHrQueryKeys } from './hrQueryKeys'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable } from '@/components/ui/DataTable'
import { DateField } from '@/components/ui/DateField'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { Field } from '@/components/ui/Field'
import { FormRow, FormSection } from '@/components/ui/FormSection'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { StatusPill, type StatusTone } from '@/components/ui/StatusPill'
import { formatDateTime } from '@/i18n/format'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { useTenantSettings } from '@/hooks/useTenantSettings'
import { usePdfDownload } from '@/hooks/usePdfDownload'
import { useToast } from '@/hooks/useToast'
import { parseFilename } from '@/lib/parseFilename'
import { hrApi, type HrOrder } from './hr.api'
import {
  HrOrderForms,
  HrTransferForm,
  bodyOfKind,
  bodyOfTransfer,
  hasMissingDate,
  hasMissingTransferDate,
  isTimeOrderKind,
  readTimeBody,
  readTransferBody,
  type TimeOrderBody,
  type TransferBody,
} from './HrOrderForms'
import { EMPTY_LEAVE, LeaveFields, LeaveOrderEmployee, LeavePreviewLines, leaveAttrs, readLeaveValues, type LeaveValues } from './HrLeaveForms'
import { leaveRefusalId, leaveRefusalYear } from './hrLeave.api'
import { DismissalOrderFields, todayIn } from './HrDismissal'
import { dismissalBody, dismissalRefusalId, readDismissalValues } from './hrDismissal.api'
import { HrEmployeePicker } from './HrEmployeePicker'
import { formatDate } from '@/i18n/format'
import { HrPrintMenu } from './HrPrintMenu'
import { expiredSince, HrSignerField, outOfPeriod, isForeignSigner, useSignerChoices } from './HrSignerField'
import { printBlockedReason, printErrorId, type PrintFormat, type PrintLang } from './hrPrint'

/** The states of an order (design 5.1) and the tone of their pill. */
const TONES: Record<string, StatusTone> = {
  draft: 'neutral',
  executed: 'info',
  approved: 'success',
  printed: 'current',
  closed: 'neutral',
  cancelled: 'danger',
}

/** One line of a bonus order: the card of an employee and the amount in tenge. */
interface Line {
  employee_id: string
  amount: string
}

const EMPTY_LINE: Line = { employee_id: '', amount: '' }

/** The refusal the server names in the problem detail; the code is its own word. */
function refusalId(err: unknown): string {
  const e = err as { status?: number; details?: { detail?: string } } | null | undefined
  if (e?.status === 403) return 'hr.order.refusal.failed'
  const detail = e?.details?.detail
  const known = [
    'order_not_draft',
    'order_date_outside_period',
    'order_not_cancellable',
    'employees_invalid',
    'field_invalid',
    // The three time kinds (HR slice H6, row H6-6): the body of the order of the working time.
    'dates_required',
    'date_is_working_day',
    'hours_invalid',
    'consent_required',
    'period_invalid',
    'destination_required',
    // The transfer order (the gap analysis P-10, BP-HR-81): the data checks of the placement.
    'unit_inactive',
    'position_inactive',
    'position_not_in_unit',
    'transfer_no_change',
  ]
  if (detail && known.includes(detail)) return `hr.order.refusal.${detail}`
  const dismissalId = dismissalRefusalId(err)
  if (dismissalId !== 'hr.dismissal.refusal.failed') return dismissalId
  const leaveId = leaveRefusalId(err)
  return leaveId === 'hr.leave.refusal.failed' ? 'hr.order.refusal.failed' : leaveId
}

export default function HrOrderPage({
  orderId,
  kind,
  prefillEmployee,
  openCancel,
}: {
  orderId?: string
  /** The kind of the new draft (HR slice H7, build row H7-3): the "New document" menu of the employee card
   *  names it in the address of the draft form. The server is the guard of the kind. */
  kind?: string
  /** The card of the employee the draft starts with (HR slice H7, build row H7-3): the officer of the card
   *  opens the draft of a bonus order with that employee already in the first line. */
  prefillEmployee?: string
  /** True when the address asks for the cancelling section of the order (T-4750: the "New order" menu
   *  of the register opens the cancel of the order the officer chose). */
  openCancel?: boolean
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const keys = useHrQueryKeys()
  const queryClient = useQueryClient()
  const navigate = useNavigate()
  const toast = useToast()
  const locale = useUiLocale()

  const order = useQuery({
    queryKey: keys.order(orderId ?? 'new'),
    queryFn: () => hrApi.order(orderId as string),
    enabled: Boolean(orderId),
    retry: false,
  })

  // The history of the order (T-4826, the gap analysis P-02; the web half, the gap analysis P-03):
  // the facts of the life of the order, oldest first. A draft that is not saved yet has no history:
  // the route reads the history of a saved order.
  const history = useQuery({
    queryKey: keys.orderHistory(orderId ?? 'new'),
    queryFn: () => hrApi.orderHistory(orderId as string),
    enabled: Boolean(orderId),
    retry: false,
  })

  // A new draft is dated today in the zone of the tenant; the officer changes it only when the order is
  // of another day. The zone arrives with the settings of the tenant, so the day of the browser is the
  // first answer and the day of the tenant replaces it as soon as the zone is known.
  const settings = useTenantSettings()
  const timezone = settings.data?.timezone ?? null
  const isNew = !orderId
  /** The kind of a new draft: the one the "New document" menu of the employee card names in the address
   *  (HR slice H7, build row H7-3) or the "New order" menu of the register; without one it is a bonus order. */
  const newKind = kind ?? 'bonus'
  const [orderDate, setOrderDate] = useState(() => todayIn(null))
  const dateTouched = useRef(false)
  const [title, setTitle] = useState('')
  const [place, setPlace] = useState('')
  const [legalBasis, setLegalBasis] = useState('')
  const [basis, setBasis] = useState('')
  const [reason, setReason] = useState('')
  /** The chosen signer; empty follows the company's Signers list (T-5366). */
  const [signerId, setSignerId] = useState('')
  const [lines, setLines] = useState<Line[]>([
    // A draft that starts from the employee card carries that employee in the first line (HR slice H7,
    // build row H7-3): the officer adds the other employees and the amounts.
    { ...EMPTY_LINE, employee_id: isNew ? (prefillEmployee ?? '') : '' },
  ])
  const [basisError, setBasisError] = useState<string | null>(null)
  /** True after a save or an approval was tried: the form names its empty required dates. */
  const [showMissingDates, setShowMissingDates] = useState(false)
  /** True after a save or an approval was tried: the transfer names its empty date under its field. */
  const [showMissingTransferDate, setShowMissingTransferDate] = useState(false)
  /** The body of the three time kinds (HR slice H6, row H6-6): the fields of the kind of the order. */
  const [timeBody, setTimeBody] = useState<TimeOrderBody>(() => readTimeBody(undefined))
  /** The fields of a leave order (HR slice H5, row H5-6); the application it cites stays as loaded. */
  const [leave, setLeave] = useState<LeaveValues>(EMPTY_LEAVE)
  /** The typed fields of a dismissal order (HR slice H4, row H4-4); the type and the basis stay as loaded. */
  const [dismissal, setDismissal] = useState(() => readDismissalValues(undefined))
  /** The body of a transfer order (the gap analysis P-10, BP-HR-81): the new unit, the new position
   *  and the date the move begins. */
  const [transfer, setTransfer] = useState<TransferBody>(() => readTransferBody(undefined))
  const [cancelling, setCancelling] = useState(false)
  const [cancelReason, setCancelReason] = useState('')
  const [cancelBasis, setCancelBasis] = useState('')
  /** True while the form holds edits that the server has not taken yet. */
  const [dirty, setDirty] = useState(false)

  useEffect(() => {
    if (!isNew || !timezone || dateTouched.current) return
    setOrderDate(todayIn(timezone))
  }, [isNew, timezone])

  const loaded = order.data
  useEffect(() => {
    if (!loaded) return
    setOrderDate(loaded.order_date ?? '')
    setTitle(loaded.title ?? '')
    setPlace(loaded.place ?? '')
    setLegalBasis(loaded.legal_basis ?? '')
    setBasis(loaded.basis ?? '')
    setReason(String(loaded.body?.reason ?? ''))
    setSignerId(loaded.signer_id ?? '')
    const loadedLines = loaded.body?.lines
    setLines(
      Array.isArray(loadedLines) && loadedLines.length > 0
        ? loadedLines.map((l) => ({ employee_id: String(l.employee_id ?? ''), amount: String(l.amount ?? '') }))
        : isTimeOrderKind(loaded.kind)
          ? // The time kinds name their employees in the order itself, not in the lines of the body.
            (loaded.employees ?? []).map((id) => ({ employee_id: id, amount: '' }))
          : loaded.kind === 'leave' ||
              loaded.kind === 'dismissal' ||
              loaded.kind === 'transfer' ||
              (loaded.state !== 'draft' && (loaded.kind === 'hiring' || loaded.kind === 'cancellation'))
            ? // The leave, the dismissal and the transfer name their employees in the order itself,
              // not in the lines of the body. So do a hiring and a cancelling order, which show them
              // once they are not a draft.
              (loaded.employees ?? []).map((id) => ({ employee_id: id, amount: '' }))
            : [{ ...EMPTY_LINE }],
    )
    setTimeBody(readTimeBody(loaded.body))
    setLeave(readLeaveValues(loaded.body))
    setDismissal(readDismissalValues(loaded.body))
    setTransfer(readTransferBody(loaded.body))
    setDirty(false)
  }, [loaded])

  /** The server cancels an approved, a printed or a closed order, never a cancelling one
   *  (`Letflow.Modules.Hr.Orders`, `cancellable/1`). */
  const canCancel =
    loaded !== undefined &&
    ['approved', 'printed', 'closed'].includes(loaded.state) &&
    loaded.kind !== 'cancellation'

  // The cancelling section opens when the address asks for it and the order can be cancelled (T-4750).
  useEffect(() => {
    if (openCancel && canCancel) setCancelling(true)
  }, [openCancel, canCancel, loaded])

  const isDraft = isNew || loaded?.state === 'draft'
  const isCancellation = loaded?.kind === 'cancellation'
  /** The kind of the order that is open: the one of the loaded order, the one of the new draft. */
  const orderKind = loaded?.kind ?? newKind
  /** One of the three kinds of the working time (HR slice H6, row H6-6): its own form and its own body. */
  const isTimeKind = isTimeOrderKind(orderKind)
  /** A leave order (HR slice H5, row H5-6): one employee, the fields of the leave as its body. */
  const isLeave = orderKind === 'leave'
  /** A dismissal order (HR slice H4, row H4-4): one employee, the last working day and the compensation. */
  const isDismissal = orderKind === 'dismissal'
  /** A transfer order (the gap analysis P-10, BP-HR-81): one employee, the new unit, the new position
   *  and the date the move begins. */
  const isTransfer = orderKind === 'transfer'
  /** A hiring order that is not a draft names its employee and has no amount (T-5393). */
  const isFixedHiring = orderKind === 'hiring' && !isDraft
  /** The kinds whose employee comes from the card that made the draft: shown, never edited. */
  const fixedEmployee = isLeave || isDismissal
  /** The overtime order: the consent of the employee is its basis. */
  const isOvertime = orderKind === 'overtime'
  /** The overtime order names one employee; the work on a day off names many. */
  const oneEmployee = fixedEmployee || isTransfer || (isTimeKind && orderKind !== 'weekend_work')
  const employees = lines.map((l) => l.employee_id).filter((id) => id !== '')
  /** The signers are those of the company of the first employee of the order. */
  const signerCard = employees[0] ?? loaded?.employees?.[0] ?? ''
  const signerApproved = loaded !== undefined && !['draft', 'executed'].includes(loaded.state)
  const signerChoices = useSignerChoices(
    signerCard,
    orderDate,
    loaded ? (loaded.drafted_by ?? '') : undefined,
    !signerApproved,
  )
  const foreignSigner = isForeignSigner(signerId, signerChoices.data)

  const body = isCancellation
    ? { reason }
    : isTimeKind
      ? bodyOfKind(orderKind, timeBody)
      : isLeave
        ? // An empty pay month is sent as null: a missing key is filled from the application again.
          {
            application_id: loaded?.body?.application_id,
            ...(leave.leave_type === 'annual_leave' ? { pay_month: null } : {}),
            ...leaveAttrs(leave),
          }
        : isDismissal
          ? dismissalBody(String(loaded?.body?.type ?? ''), loaded?.body ?? {}, dismissal)
          : isTransfer
            ? // The body of a transfer names three keys and nothing else: the server refuses a body
              // with a key it does not know (`field_invalid`).
              bodyOfTransfer(transfer)
            : { reason, lines: lines.filter((l) => l.employee_id !== '') }
  const attrs = {
    order_date: orderDate,
    place,
    title,
    legal_basis: legalBasis,
    basis,
    body,
    ...(isCancellation ? {} : { employees }),
    ...(signerId && !foreignSigner ? { signer_id: signerId } : {}),
  }
  const signerExpired = expiredSince(loaded?.signer_snapshot, loaded?.order_date ?? '')
  const signerOutOfPeriod = outOfPeriod(loaded?.signer_snapshot, loaded?.order_date ?? '')

  const save = useMutation({
    mutationFn: () =>
      isNew ? hrApi.createOrder({ kind: newKind, ...attrs }) : hrApi.updateOrder(orderId as string, attrs),
    onSuccess: (saved: HrOrder) => {
      setDirty(false)
      toast.success(t('hr.order.saved'))
      void queryClient.invalidateQueries({ queryKey: keys.all() })
      if (isNew) navigate(`/admin/hr/orders/${saved.record_id}`)
    },
  })

  /** What the screen refuses before a request, each under its field: a blank basis, an empty required date. */
  const checkForm = (): boolean => {
    const noBasis = basis.trim() === ''
    setBasisError(
      noBasis ? t(isOvertime ? 'hr.order.refusal.consent_required' : 'hr.order.refusal.basisRequired') : null,
    )
    const missingDate = isTimeOrderKind(orderKind) && hasMissingDate(orderKind, timeBody)
    setShowMissingDates(missingDate)
    // The transfer names the date the move begins (the server refuses it: `field_invalid`).
    const missingTransferDate = isTransfer && hasMissingTransferDate(transfer)
    setShowMissingTransferDate(missingTransferDate)
    return !noBasis && !missingDate && !missingTransferDate
  }

  /** The basis is required (design 4.4): the screen refuses it under the field, without a request.
   *  The basis of an overtime order is the consent of the employee (HR slice H6, row H6-6: the server
   *  refuses a blank basis of that kind with `consent_required`). */
  const saveOrder = (): void => {
    if (!checkForm()) return
    save.mutate()
  }

  const remove = useMutation({
    mutationFn: () => hrApi.deleteOrder(orderId as string),
    onSuccess: () => {
      void queryClient.invalidateQueries({ queryKey: keys.all() })
      navigate('/admin/hr/orders')
    },
  })

  const approve = useMutation({
    mutationFn: () => hrApi.approveOrder(orderId as string),
    onSuccess: () => {
      toast.success(t('hr.order.approved'))
      void queryClient.invalidateQueries({ queryKey: keys.all() })
    },
  })

  /** "Execute and approve" approves the order as the server holds it. The edits of the officer that were
   *  not saved yet are saved first, so that the approval never drops them. */
  const approveOrder = async (): Promise<void> => {
    if (!checkForm()) return
    try {
      if (dirty) await save.mutateAsync()
      await approve.mutateAsync()
    } catch {
      // the banner of the screen shows the refusal of the save or of the approval
    }
  }

  const cancel = useMutation({
    mutationFn: () => hrApi.cancelOrder(orderId as string, { reason: cancelReason, basis: cancelBasis }),
    onSuccess: (created: HrOrder) => {
      toast.success(t('hr.order.cancelCreated'))
      void queryClient.invalidateQueries({ queryKey: keys.all() })
      navigate(`/admin/hr/orders/${created.record_id}`)
    },
  })

  const pdf = usePdfDownload(parseFilename)
  /** The order whose print was refused: the refusal is not shown on another order the reader opens. */
  const [printedId, setPrintedId] = useState<string | null>(null)
  const printOrder = (of: HrOrder, format: PrintFormat, lang: PrintLang): void => {
    setPrintedId(of.record_id)
    void pdf.run(
      `${of.record_id}-${format}-${lang}`,
      async () => {
        const file = await hrApi.printOrder(of.record_id, format, lang)
        // the server has moved the order to `printed`
        void queryClient.invalidateQueries({ queryKey: keys.all() })
        return file
      },
      `${of.record_id}.${format}`,
      printErrorId,
      // the refused PDF did not move the order; the Word file does, as every print of it
      format === 'pdf'
        ? {
            fetch: async () => {
              const file = await hrApi.printOrder(of.record_id, 'docx', lang)
              void queryClient.invalidateQueries({ queryKey: keys.all() })
              return file
            },
            fallbackName: `${of.record_id}.docx`,
          }
        : undefined,
    )
  }

  const status = (order.error as { status?: number } | null | undefined)?.status
  const notFound = order.isError && status === 404
  const forbidden = order.isError && (status === 401 || status === 403)
  const rendererState: 'loading' | 'success' | 'permission-denied' = order.isLoading
    ? 'loading'
    : forbidden
      ? 'permission-denied'
      : 'success'

  /** The word of one fact of the history: the state the order reached, or the name of the fact
   *  (created, changed, deleted). A fact the screen does not know keeps its key in the mono style,
   *  never a missing message. */
  const historyFact = (event: string): ReactNode => {
    if (event in TONES) return t(`hr.orders.state.${event}`)
    const id = `hr.orderHistory.event.${event}`
    return id in intl.messages ? t(id) : <span className="mono">{event}</span>
  }

  // The facts of the life of the order. The answer of the server is a list of facts; an answer that
  // carries no list is a broken answer and the section says it could not be loaded (the body of the
  // order reads its lines the same way, `loadedLines` above).
  const facts = Array.isArray(history.data?.items) ? history.data.items : null
  /** The section failed: the server refused the history, or it answered something else. */
  const historyFailed = !history.isLoading && facts === null

  return (
    <>
      <DetailHeader
        title={t('hr.order.title')}
        path={loaded ? t(`hr.orders.series.${loaded.series}`) : undefined}
        status={
          loaded ? (
            <StatusPill tone={TONES[loaded.state] ?? 'neutral'} data-testid="hr-order-state">
              {t(`hr.orders.state.${loaded.state}`)}
            </StatusPill>
          ) : undefined
        }
        actions={
          <>
            {loaded && (
              <HrPrintMenu
                key={loaded.record_id}
                label={t('hr.print.card')}
                testId="hr-order-print"
                groups={[{ id: 'filled' }]}
                busy={pdf.busyKey !== null}
                wordOnly={printedId === loaded.record_id ? pdf.wordOnly : null}
                blockedReasonId={printBlockedReason(loaded.kind, loaded.state)}
                onPick={(_group, format, lang) => printOrder(loaded, format, lang)}
              />
            )}
            {isDraft && !isNew && (
              <Button
                variant="ghost"
                size="sm"
                onClick={() => remove.mutate()}
                loading={remove.isPending}
                data-testid="hr-order-delete"
              >
                {t('hr.order.delete')}
              </Button>
            )}
            {isDraft && (
              <Button
                variant="secondary"
                size="sm"
                onClick={saveOrder}
                loading={save.isPending}
                data-testid="hr-order-save"
              >
                {t('hr.order.save')}
              </Button>
            )}
          </>
        }
      />
      <QueryStateBoundary state={rendererState} onRetry={() => void order.refetch()}>
        {notFound && <Banner tone="info">{t('hr.order.loadError')}</Banner>}
        {order.isError && !notFound && <Banner tone="danger">{t('hr.order.loadError')}</Banner>}
        {save.isError && <Banner tone="danger">{t(refusalId(save.error), { year: leaveRefusalYear(save.error) })}</Banner>}
        {approve.isError && <Banner tone="danger">{t(refusalId(approve.error), { year: leaveRefusalYear(approve.error) })}</Banner>}
        {cancel.isError && <Banner tone="danger">{t(refusalId(cancel.error))}</Banner>}
        {pdf.error !== null && printedId === loaded?.record_id && <Banner tone="danger">{t(pdf.error)}</Banner>}
        {loaded !== undefined && printedId === loaded.record_id && (signerExpired || signerOutOfPeriod) && (
          <Banner tone="warning">
            {signerOutOfPeriod && <span data-testid="hr-signer-period-print">{t('hr.signer.periodPrint')} </span>}
            {signerExpired && (
              <span data-testid="hr-signer-expired-print">
                {t(signerOutOfPeriod ? 'hr.signer.expired' : 'hr.signer.expiredPrint', {
                  date: formatDate(signerExpired, undefined, locale),
                })}
              </span>
            )}
          </Banner>
        )}

        <section className="lf-card">
          <div className="lf-card__body lf-form">
            {loaded && (
              <p className="lf-hint">
                <span data-testid="hr-order-kind">{t(`hr.orders.kind.${loaded.kind}`)}</span>
                {loaded.number && (
                  <>
                    {' · '}
                    <span data-testid="hr-order-number" className="mono">
                      {loaded.number}
                    </span>
                  </>
                )}
              </p>
            )}
            <DateField
              label={t('hr.order.field.date')}
              value={orderDate}
              disabled={!isDraft}
              onChange={(value: string) => {
                dateTouched.current = true
                setOrderDate(value)
                setDirty(true)
              }}
            />
            <Field label={t('hr.order.field.title')} width="m" disabled={!isDraft}>
              <input
                id="hr-order-title"
                value={title}
                onChange={(e) => {
                  setTitle(e.target.value)
                  setDirty(true)
                }}
              />
            </Field>
            <Field label={t('hr.order.field.place')} width="m" disabled={!isDraft}>
              <input
                id="hr-order-place"
                value={place}
                onChange={(e) => {
                  setPlace(e.target.value)
                  setDirty(true)
                }}
              />
            </Field>
            <Field label={t('hr.order.field.legalBasis')} width="m" disabled={!isDraft}>
              <input
                id="hr-order-legal-basis"
                value={legalBasis}
                onChange={(e) => {
                  setLegalBasis(e.target.value)
                  setDirty(true)
                }}
              />
            </Field>
            <Field
              label={t(isOvertime ? 'hr.order.field.consentBasis' : 'hr.order.field.basis')}
              error={basisError ?? undefined}
              width="m"
              disabled={!isDraft}
            >
              <input
                id="hr-order-basis"
                value={basis}
                onChange={(e) => {
                  setBasis(e.target.value)
                  setDirty(true)
                }}
              />
            </Field>
            {!isTimeKind && !fixedEmployee && !isTransfer && (
              <Field label={t('hr.order.field.reason')} width="m" disabled={!isDraft}>
                <input
                  id="hr-order-reason"
                  value={reason}
                  onChange={(e) => {
                    setReason(e.target.value)
                    setDirty(true)
                  }}
                />
              </Field>
            )}

            {isTimeKind && (
              <HrOrderForms
                showMissingDates={showMissingDates}
                kind={orderKind}
                body={timeBody}
                disabled={!isDraft}
                onChange={(next) => {
                  setTimeBody(next)
                  setDirty(true)
                }}
              />
            )}

            {isTransfer && (
              <HrTransferForm
                showMissingDate={showMissingTransferDate}
                body={transfer}
                disabled={!isDraft}
                onChange={(next) => {
                  setTransfer(next)
                  setDirty(true)
                }}
              />
            )}

            {isLeave && loaded && (
              <FormSection title={t('hr.leave.order.section')}>
                <LeaveFields
                  values={leave}
                  disabled={!isDraft}
                  onChange={(next) => {
                    setLeave(next)
                    setDirty(true)
                  }}
                />
                {isDraft ? (
                  <LeavePreviewLines preview={loaded} />
                ) : (
                  typeof loaded.body?.counted_days === 'number' && (
                    <p data-testid="hr-leave-order-stored">
                      {t('hr.leave.order.stored', {
                        days: loaded.body.counted_days,
                        holidays: Number(loaded.body?.excluded_holidays ?? 0),
                      })}
                    </p>
                  )
                )}
              </FormSection>
            )}

            {isDismissal && loaded && (
              <FormSection title={t(`hr.dismissal.type.${String(loaded.body?.type ?? 'agreement')}`)}>
                <DismissalOrderFields
                  values={dismissal}
                  disabled={!isDraft}
                  withReason={!loaded.body?.application_id && !loaded.body?.notice_id}
                  onChange={(next) => {
                    setDismissal(next)
                    setDirty(true)
                  }}
                />
              </FormSection>
            )}

            <HrSignerField
              cardId={signerCard}
              date={orderDate}
              author={loaded ? (loaded.drafted_by ?? '') : undefined}
              value={signerId}
              onChange={(id) => {
                setSignerId(id)
                setDirty(true)
              }}
              approved={signerApproved}
              disabled={!isDraft}
              stored={loaded?.signer_snapshot}
              storedName={signerId === (loaded?.signer_id ?? '') ? loaded?.signer_name : undefined}
            />

            {(!isCancellation || !isDraft) && (
              <FormSection title={t('hr.orders.column.employees')}>
                {lines.map((line, index) =>
                  fixedEmployee && loaded ? (
                    // before the loaded employees reach the lines the one line is empty: no card to read
                    line.employee_id !== '' && <LeaveOrderEmployee key={line.employee_id} cardId={line.employee_id} />
                  ) : (
                  <FormRow key={index}>
                    <HrEmployeePicker
                      name={`hr-order-employee-${index}`}
                      label={t('hr.order.field.card')}
                      disabled={!isDraft}
                      value={line.employee_id}
                      onChange={(id) => {
                        setLines(lines.map((l, i) => (i === index ? { ...l, employee_id: id } : l)))
                        setDirty(true)
                      }}
                    />
                    {!isTimeKind && !fixedEmployee && !isTransfer && !isFixedHiring && !isCancellation && (
                      <Field label={t('hr.order.field.amount')} width="s" disabled={!isDraft}>
                        <input
                          name={`hr-order-amount-${index}`}
                          value={line.amount}
                          onChange={(e) => {
                            setLines(lines.map((l, i) => (i === index ? { ...l, amount: e.target.value } : l)))
                            setDirty(true)
                          }}
                        />
                      </Field>
                    )}
                    {isDraft && !oneEmployee && (
                      <Button
                        variant="ghost"
                        size="sm"
                        onClick={() => {
                          setLines(lines.filter((_, i) => i !== index))
                          setDirty(true)
                        }}
                        data-testid={`hr-order-remove-line-${index}`}
                      >
                        <span aria-hidden="true">{t('hr.order.removeLine')}</span>
                        <span className="sr-only">{t('hr.order.removeLineOf', { n: index + 1 })}</span>
                      </Button>
                    )}
                  </FormRow>
                  ),
                )}
                {isDraft && !oneEmployee && (
                  <div className="lf-btn-row">
                    <Button
                      variant="secondary"
                      size="sm"
                      onClick={() => {
                        setLines([...lines, { ...EMPTY_LINE }])
                        setDirty(true)
                      }}
                      data-testid="hr-order-add-line"
                    >
                      {t('hr.order.addLine')}
                    </Button>
                  </div>
                )}
              </FormSection>
            )}

            {isDraft && !isNew && (
              <div className="lf-btn-row">
                <Button
                  variant="primary"
                  onClick={() => {
                    void approveOrder()
                  }}
                  loading={approve.isPending || save.isPending}
                  data-testid="hr-order-approve"
                >
                  {t('hr.order.approve')}
                </Button>
              </div>
            )}

            {loaded && !isDraft && (
              <p className="lf-hint" data-testid="hr-order-fixed">
                {t(canCancel ? 'hr.order.fixedCancel' : 'hr.order.fixed')}
              </p>
            )}

            {canCancel && (
              <div className="lf-btn-row">
                <Button
                  variant="secondary"
                  onClick={() => setCancelling(!cancelling)}
                  aria-expanded={cancelling}
                  aria-controls={cancelling ? 'hr-order-cancel-section' : undefined}
                  data-testid="hr-order-cancel"
                >
                  {t('hr.order.cancel')}
                </Button>
              </div>
            )}

            {cancelling && (
              <div id="hr-order-cancel-section">
                <FormSection title={t('hr.order.cancelSection')}>
                  {/* T-4913: the two fields of this section carry a label of their own. The label of
                   *  the order's own form ("Reason", "Basis") stands twice on the screen otherwise, and
                   *  the browser run looks a field up by its visible label and takes the FIRST match
                   *  (web/tests/e2e/uat-browser/driver.ts, field/1): the run wrote into the order's own
                   *  fields and the cancellation carried no reason and no basis. */}
                  <Field label={t('hr.order.field.cancelReason')} width="m">
                    <input
                      id="hr-order-cancel-reason"
                      value={cancelReason}
                      onChange={(e) => setCancelReason(e.target.value)}
                    />
                  </Field>
                  <Field label={t('hr.order.field.cancelBasis')} width="m">
                    <input
                      id="hr-order-cancel-basis"
                      value={cancelBasis}
                      onChange={(e) => setCancelBasis(e.target.value)}
                    />
                  </Field>
                  <div className="lf-btn-row">
                    <Button
                      variant="primary"
                      onClick={() => cancel.mutate()}
                      loading={cancel.isPending}
                      data-testid="hr-order-cancel-save"
                    >
                      {t('hr.order.confirmCancel')}
                    </Button>
                  </div>
                </FormSection>
              </div>
            )}
          </div>
        </section>

        {loaded && (
          <section className="lf-card" aria-labelledby="hr-order-history-title">
            <div className="lf-card__head">
              <h3 className="lf-card__title" id="hr-order-history-title">
                {t('hr.orderHistory.title')}
              </h3>
            </div>
            <div className="lf-card__body">
              <QueryStateBoundary
                state={history.isLoading ? 'loading' : 'success'}
                onRetry={() => void history.refetch()}
              >
                {historyFailed && (
                  <Banner
                    tone="danger"
                    action={
                      <Button variant="secondary" size="sm" onClick={() => void history.refetch()}>
                        {t('hr.orderHistory.retry')}
                      </Button>
                    }
                  >
                    {t('hr.orderHistory.loadError')}
                  </Banner>
                )}
                {facts && (
                  <>
                    <DataTable
                      data={facts.map((row, index) => ({ ...row, key: `${index}` }))}
                      getRowId={row => row.key}
                      emptyMessage={t('hr.orderHistory.empty')}
                      columns={[
                        {
                          key: 'event',
                          label: t('hr.orderHistory.column.event'),
                          render: row => historyFact(row.event),
                        },
                        {
                          key: 'actor_display_name',
                          label: t('hr.orderHistory.column.actor'),
                          // a system write and a user that is gone have no name: the screen shows
                          // nothing, never a raw id
                          render: row => row.actor_display_name ?? '—',
                        },
                        {
                          key: 'at',
                          label: t('hr.orderHistory.column.at'),
                          mono: true,
                          // the minute, not the second (the way the three languages of the catalogue
                          // read it): the cell of a phone is narrow and its value never wraps
                          render: row => formatDateTime(row.at, { second: undefined }, locale),
                        },
                      ]}
                    />
                    {history.data?.truncated && (
                      <p className="lf-hint">{t('hr.orderHistory.truncated')}</p>
                    )}
                  </>
                )}
              </QueryStateBoundary>
            </div>
          </section>
        )}
      </QueryStateBoundary>
    </>
  )
}
