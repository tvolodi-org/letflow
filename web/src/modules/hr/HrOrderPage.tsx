/** HrOrderPage — one order (HR slice H2, build row W1; design `docs/bp/hr/h2-order-engine.md` 5 and 6,
 *  BP-HR-21 and BP-HR-22). The same screen is the draft form of a new order and the screen of a saved
 *  one: the route without an id is "new order", the route with an id is that order.
 *
 *  A draft can be changed and deleted; "Execute and approve" gives it the number of its series and
 *  moves it to `approved`; an approved, printed or closed order is cancelled by another order (the
 *  officer writes the reason and the basis of the cancellation, the server creates the cancelling
 *  draft). The order of a kind `cancellation` keeps the employees of the order it cancels: they are
 *  shown, never changed.
 */
import { useEffect, useRef, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useNavigate } from 'react-router-dom'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DateField } from '@/components/ui/DateField'
import { Field } from '@/components/ui/Field'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { StatusPill, type StatusTone } from '@/components/ui/StatusPill'
import { useTenantSettings } from '@/hooks/useTenantSettings'
import { useToast } from '@/hooks/useToast'
import { hrApi, type HrOrder } from './hr.api'
import { HrIntlProvider } from './hrMessages'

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

/** The day of the tenant, not the day of the server: between 00:00 and the offset of the zone of the
 *  tenant the UTC day is the day before, and the order of that day is refused by the server. The parts
 *  are read one by one (the format of a locale is not a contract), so the answer is always YYYY-MM-DD. */
function todayIn(timeZone?: string | null): string {
  const now = new Date()
  try {
    const parts = new Intl.DateTimeFormat('en-US', {
      ...(timeZone ? { timeZone } : {}),
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
    }).formatToParts(now)
    const part = (type: string): string => parts.find((p) => p.type === type)?.value ?? ''
    return `${part('year')}-${part('month')}-${part('day')}`
  } catch {
    // an unknown zone of the tenant is no reason to refuse the screen: the day of the browser is used
    const pad = (n: number): string => String(n).padStart(2, '0')
    return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`
  }
}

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
  ]
  if (detail && known.includes(detail)) return `hr.order.refusal.${detail}`
  return 'hr.order.refusal.failed'
}

function HrOrderInner({ orderId }: { orderId?: string }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const keys = useTenantScopedQueryKeys()
  const queryClient = useQueryClient()
  const navigate = useNavigate()
  const toast = useToast()

  const order = useQuery({
    queryKey: keys.hr.order(orderId ?? 'new'),
    queryFn: () => hrApi.order(orderId as string),
    enabled: Boolean(orderId),
    retry: false,
  })

  // A new draft is dated today in the zone of the tenant; the officer changes it only when the order is
  // of another day. The zone arrives with the settings of the tenant, so the day of the browser is the
  // first answer and the day of the tenant replaces it as soon as the zone is known.
  const settings = useTenantSettings()
  const timezone = settings.data?.timezone ?? null
  const isNew = !orderId
  const [orderDate, setOrderDate] = useState(() => todayIn(null))
  const dateTouched = useRef(false)
  const [title, setTitle] = useState('')
  const [place, setPlace] = useState('')
  const [legalBasis, setLegalBasis] = useState('')
  const [basis, setBasis] = useState('')
  const [reason, setReason] = useState('')
  const [lines, setLines] = useState<Line[]>([{ ...EMPTY_LINE }])
  const [basisError, setBasisError] = useState<string | null>(null)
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
    const loadedLines = loaded.body?.lines
    setLines(
      Array.isArray(loadedLines) && loadedLines.length > 0
        ? loadedLines.map((l) => ({ employee_id: String(l.employee_id ?? ''), amount: String(l.amount ?? '') }))
        : [{ ...EMPTY_LINE }],
    )
    setDirty(false)
  }, [loaded])

  const isDraft = isNew || loaded?.state === 'draft'
  const isCancellation = loaded?.kind === 'cancellation'
  const employees = lines.map((l) => l.employee_id).filter((id) => id !== '')

  const body = isCancellation ? { reason } : { reason, lines: lines.filter((l) => l.employee_id !== '') }
  const attrs = {
    order_date: orderDate,
    place,
    title,
    legal_basis: legalBasis,
    basis,
    body,
    ...(isCancellation ? {} : { employees }),
  }

  const save = useMutation({
    mutationFn: () =>
      isNew ? hrApi.createOrder({ kind: 'bonus', ...attrs }) : hrApi.updateOrder(orderId as string, attrs),
    onSuccess: (saved: HrOrder) => {
      setDirty(false)
      toast.success(t('hr.order.saved'))
      void queryClient.invalidateQueries({ queryKey: keys.hr.all() })
      if (isNew) navigate(`/admin/hr/orders/${saved.record_id}`)
    },
  })

  /** The basis is required (design 4.4): the screen refuses it under the field, without a request. */
  const saveOrder = (): void => {
    if (basis.trim() === '') {
      setBasisError(t('hr.order.refusal.basisRequired'))
      return
    }
    setBasisError(null)
    save.mutate()
  }

  const remove = useMutation({
    mutationFn: () => hrApi.deleteOrder(orderId as string),
    onSuccess: () => {
      void queryClient.invalidateQueries({ queryKey: keys.hr.all() })
      navigate('/admin/hr/orders')
    },
  })

  const approve = useMutation({
    mutationFn: () => hrApi.approveOrder(orderId as string),
    onSuccess: () => {
      toast.success(t('hr.order.approved'))
      void queryClient.invalidateQueries({ queryKey: keys.hr.all() })
    },
  })

  /** "Execute and approve" approves the order as the server holds it. The edits of the officer that were
   *  not saved yet are saved first, so that the approval never drops them. */
  const approveOrder = async (): Promise<void> => {
    if (basis.trim() === '') {
      setBasisError(t('hr.order.refusal.basisRequired'))
      return
    }
    setBasisError(null)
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
      void queryClient.invalidateQueries({ queryKey: keys.hr.all() })
      navigate(`/admin/hr/orders/${created.record_id}`)
    },
  })

  const status = (order.error as { status?: number } | null | undefined)?.status
  const notFound = order.isError && status === 404
  const forbidden = order.isError && (status === 401 || status === 403)
  const rendererState: 'loading' | 'success' | 'permission-denied' = order.isLoading
    ? 'loading'
    : forbidden
      ? 'permission-denied'
      : 'success'

  return (
    <>
      <PageHeader
        eyebrow={t('hr.eyebrow')}
        title={t('hr.order.title')}
        lede={t('hr.order.lede')}
        actions={
          <>
            {isDraft && !isNew && (
              <Button
                variant="secondary"
                onClick={() => remove.mutate()}
                loading={remove.isPending}
                data-testid="hr-order-delete"
              >
                {t('hr.order.delete')}
              </Button>
            )}
            {isDraft && (
              <Button
                variant="primary"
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
        {save.isError && <Banner tone="danger">{t(refusalId(save.error))}</Banner>}
        {approve.isError && <Banner tone="danger">{t(refusalId(approve.error))}</Banner>}
        {cancel.isError && <Banner tone="danger">{t(refusalId(cancel.error))}</Banner>}

        <section className="lf-card">
          <div className="lf-card__body lf-form">
            {loaded && (
              <p className="lf-hint">
                <span data-testid="hr-order-kind">{t(`hr.orders.kind.${loaded.kind}`)}</span> ·{' '}
                <StatusPill tone={TONES[loaded.state] ?? 'neutral'} data-testid="hr-order-state">
                  {t(`hr.orders.state.${loaded.state}`)}
                </StatusPill>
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
              onChange={(value: string) => {
                dateTouched.current = true
                setOrderDate(value)
                setDirty(true)
              }}
            />
            <Field label={t('hr.order.field.title')} width="m">
              <input
                id="hr-order-title"
                value={title}
                onChange={(e) => {
                  setTitle(e.target.value)
                  setDirty(true)
                }}
              />
            </Field>
            <Field label={t('hr.order.field.place')} width="m">
              <input
                id="hr-order-place"
                value={place}
                onChange={(e) => {
                  setPlace(e.target.value)
                  setDirty(true)
                }}
              />
            </Field>
            <Field label={t('hr.order.field.legalBasis')} width="m">
              <input
                id="hr-order-legal-basis"
                value={legalBasis}
                onChange={(e) => {
                  setLegalBasis(e.target.value)
                  setDirty(true)
                }}
              />
            </Field>
            <Field label={t('hr.order.field.basis')} error={basisError ?? undefined} width="m">
              <input
                id="hr-order-basis"
                value={basis}
                onChange={(e) => {
                  setBasis(e.target.value)
                  setDirty(true)
                }}
              />
            </Field>
            <Field label={t('hr.order.field.reason')} width="m">
              <input
                id="hr-order-reason"
                value={reason}
                onChange={(e) => {
                  setReason(e.target.value)
                  setDirty(true)
                }}
              />
            </Field>

            {!isCancellation && (
              <fieldset className="lf-form">
                <legend>{t('hr.orders.column.employees')}</legend>
                {lines.map((line, index) => (
                  <div className="lf-form__row" key={index}>
                    <Field label={t('hr.order.field.card')} width="m">
                      <input
                        name={`hr-order-employee-${index}`}
                        value={line.employee_id}
                        onChange={(e) => {
                          setLines(lines.map((l, i) => (i === index ? { ...l, employee_id: e.target.value } : l)))
                          setDirty(true)
                        }}
                      />
                    </Field>
                    <Field label={t('hr.order.field.amount')} width="s">
                      <input
                        name={`hr-order-amount-${index}`}
                        value={line.amount}
                        onChange={(e) => {
                          setLines(lines.map((l, i) => (i === index ? { ...l, amount: e.target.value } : l)))
                          setDirty(true)
                        }}
                      />
                    </Field>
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
                  </div>
                ))}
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
              </fieldset>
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

            {loaded && !isDraft && loaded.state !== 'cancelled' && loaded.kind !== 'cancellation' && (
              <div className="lf-btn-row">
                <Button
                  variant="secondary"
                  onClick={() => setCancelling(!cancelling)}
                  aria-expanded={cancelling}
                  aria-controls="hr-order-cancel-section"
                  data-testid="hr-order-cancel"
                >
                  {t('hr.order.cancel')}
                </Button>
              </div>
            )}

            {cancelling && (
              <fieldset className="lf-form" id="hr-order-cancel-section">
                <legend>{t('hr.order.cancelSection')}</legend>
                <Field label={t('hr.order.field.reason')} width="m">
                  <input
                    id="hr-order-cancel-reason"
                    value={cancelReason}
                    onChange={(e) => setCancelReason(e.target.value)}
                  />
                </Field>
                <Field label={t('hr.order.field.basis')} width="m">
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
              </fieldset>
            )}
          </div>
        </section>
      </QueryStateBoundary>
    </>
  )
}

export default function HrOrderPage({ orderId }: { orderId?: string }) {
  return (
    <HrIntlProvider>
      <HrOrderInner orderId={orderId} />
    </HrIntlProvider>
  )
}
