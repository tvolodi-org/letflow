/** HrDismissal — the tab "Dismissal" of the employee card and the fields of the dismissal order (HR slice
 *  H4, build row H4-4; design `docs/bp/hr/h4-dismissal.md` section 1; BP-HR-41).
 *
 *  The officer chooses the type, writes the basis document (the employee's application, or the employer's
 *  notice of a negative probation result), approves it and makes the draft of the dismissal order, which
 *  opens in the order screen. These are plain documents: nothing here changes the card (the effects of an
 *  approved order are build row H4-2), and the screen claims no such effect. Every rule (R1 to R6) is the
 *  server's; the screen shows its answer. */
import { useEffect, useRef, useState, type ReactElement } from 'react'
import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useNavigate } from 'react-router-dom'
import { useHrQueryKeys } from './hrQueryKeys'
import { useAuth } from '@/auth/AuthContext'
import { useTenantSettings } from '@/hooks/useTenantSettings'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { DateField } from '@/components/ui/DateField'
import { Field } from '@/components/ui/Field'
import { Select } from '@/components/ui/Select'
import { Skeleton } from '@/components/ui/Skeleton'
import { dayIsoInZone, formatDate } from '@/i18n/format'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { hrApi } from './hr.api'
import { HrSignerField } from './HrSignerField'
import {
  DISMISSAL_TYPES,
  dismissalBody,
  dismissalRefusalId,
  hrDismissalApi,
  openDismissal,
  readDismissalValues,
  type DismissalDocument,
  type DismissalOrderValues,
  type DismissalType,
} from './hrDismissal.api'

/** The day of the tenant, not the day of the server: between 00:00 and the offset of the zone of the
 *  tenant the UTC day is the day before, and the order of that day is refused by the server. The day of
 *  the browser is the fallback: a zone the browser does not know is no reason to refuse the screen. */
export function todayIn(timeZone?: string | null): string {
  const browserDay = (): string => {
    const now = new Date()
    const pad = (n: number): string => String(n).padStart(2, '0')
    return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`
  }
  if (!timeZone) return browserDay()
  return dayIsoInZone(new Date(), timeZone) || browserDay()
}

/** The typed fields of a dismissal order; the tab and the order screen share them. */
export function DismissalOrderFields({
  values,
  onChange,
  disabled,
  withReason,
}: {
  values: DismissalOrderValues
  onChange: (values: DismissalOrderValues) => void
  disabled?: boolean
  /** The order rests on no application: the reason why none is needed is a field of the order. */
  withReason?: boolean
}): ReactElement {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const text = (key: keyof DismissalOrderValues, label: string, width: 's' | 'm', hint?: string) => (
    <Field label={t(label)} hint={hint && t(hint)} width={width} disabled={disabled}>
      <input
        id={`hr-dismissal-${key}`}
        value={values[key]}
        disabled={disabled}
        onChange={(e) => onChange({ ...values, [key]: e.target.value })}
      />
    </Field>
  )
  return (
    <>
      {withReason && text('application_not_needed_reason', 'hr.dismissal.field.notNeededReason', 'm')}
      <DateField
        label={t('hr.dismissal.field.lastDay')}
        value={values.last_working_day}
        disabled={disabled}
        onChange={(last_working_day) => onChange({ ...values, last_working_day })}
      />
      {text('compensation_days', 'hr.dismissal.field.days', 's', 'hr.dismissal.field.daysHint')}
      {text('compensation_amount', 'hr.dismissal.field.amount', 's', 'hr.dismissal.field.amountHint')}
    </>
  )
}

const DOC_FIELDS = {
  application: ['place', 'free_text'],
  notice: ['place', 'title', 'legal_basis', 'grounds', 'postal_address', 'personal_email', 'free_text'],
} as const

export function HrDismissalTab({
  cardId,
  initialType = 'agreement',
  initialDocument = null,
  onDirtyChange,
}: {
  cardId: string
  /** Tells the card that the tab holds typed text which closing the pane would drop. */
  onDirtyChange?: (dirty: boolean) => void
  /** The type and the basis document the tab starts with (the harness states of the screen). */
  initialType?: DismissalType
  initialDocument?: DismissalDocument | null
}): ReactElement {
  const intl = useIntl()
  const locale = useUiLocale()
  const t = (id: string, values?: Record<string, string>) => intl.formatMessage({ id }, values)
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const keys = useHrQueryKeys()

  const { session } = useAuth()
  const tenant = session?.tenant_id ?? null
  const [type, setType] = useState<DismissalType>(initialType)
  const [notNeeded, setNotNeeded] = useState(false)
  const [documentDate, setDocumentDate] = useState(() => todayIn(null))
  const [fields, setFields] = useState<Record<string, string>>({})
  /** The chosen signer of a notice; empty follows the company's Signers list (T-5366). */
  const [signerId, setSignerId] = useState('')
  const [doc, setDoc] = useState<DismissalDocument | null>(initialDocument)
  const [orderDate, setOrderDate] = useState(() => todayIn(null))
  // Both dates start as the day of the tenant, once its zone is known; a typed or a stored date stays.
  const timezone = useTenantSettings().data?.timezone ?? null
  const documentDateSet = useRef(false)
  const orderDateSet = useRef(false)
  useEffect(() => {
    if (!timezone) return
    if (!documentDateSet.current) setDocumentDate(todayIn(timezone))
    if (!orderDateSet.current) setOrderDate(todayIn(timezone))
  }, [timezone])

  // A draft or an approved document this card was left with is read again, so it can still be approved,
  // deleted or made the basis of the order. Until the read answers, no second document is offered.
  const [restore, setRestore] = useState<'loading' | 'failed' | null>(() =>
    initialDocument === null && openDismissal(tenant, cardId).get() ? 'loading' : null,
  )
  const [attempt, setAttempt] = useState(0)
  useEffect(() => {
    const memory = openDismissal(tenant, cardId)
    const left = memory.get()
    if (initialDocument !== null || !left) return
    let stale = false
    setRestore('loading')
    hrDismissalApi.read(left.id).then(
      (found) => {
        if (stale) return
        if ((found.state === 'draft' || found.state === 'approved') && found.employee_id === cardId) {
          const texts: Record<string, string> = {}
          for (const key of [...DOC_FIELDS.application, ...DOC_FIELDS.notice]) {
            const value = found[key]
            if (typeof value === 'string') texts[key] = value
            else if (Array.isArray(value)) texts[key] = value.join('\n')
          }
          documentDateSet.current = true
          setType(left.type)
          setFields(texts)
          setDocumentDate(found.document_date)
          setSignerId(found.signer_id ?? '')
          setDoc(found)
        } else memory.set(null)
        setRestore(null)
      },
      (err: { status?: number } | null) => {
        if (stale) return
        if (err?.status === 404) memory.set(null)
        setRestore(err?.status === 404 ? null : 'failed')
      },
    )
    return () => {
      stale = true
    }
  }, [tenant, cardId, initialDocument, attempt])
  /** The basis line of the order: the screen proposes it from the document until the officer types one. */
  const [typedBasis, setTypedBasis] = useState<string | null>(null)
  const [order, setOrder] = useState(() => readDismissalValues(undefined))

  const dirty =
    (doc === null && Object.values(fields).some((value) => value.trim() !== '')) ||
    typedBasis !== null ||
    Object.values(order).some((value) => value.trim() !== '')
  useEffect(() => {
    onDirtyChange?.(dirty)
    return () => onDirtyChange?.(false)
  }, [dirty, onDirtyChange])

  const kind = type === 'agreement' ? 'application' : 'notice'
  const skip = kind === 'application' && notNeeded
  const approved = doc?.state === 'approved'
  const reason = order.application_not_needed_reason.trim()

  const action = useMutation({
    mutationFn: async (what: 'save' | 'approve' | 'delete' | 'order') => {
      if (what === 'save') {
        const typed: Record<string, unknown> = {}
        for (const key of DOC_FIELDS[kind]) {
          const value = (fields[key] ?? '').trim()
          if (key === 'grounds') typed.grounds = value.split('\n').map((l) => l.trim()).filter(Boolean)
          else if (value !== '') typed[key] = value
        }
        if (kind === 'notice' && signerId) typed.signer_id = signerId
        const created = await hrDismissalApi.create({ kind, employee_id: cardId, document_date: documentDate, ...typed })
        openDismissal(tenant, cardId).set({ type, id: created.record_id })
        setDoc(created)
      } else if (what === 'approve' && doc) {
        setDoc(await hrDismissalApi.approve(doc.record_id))
      } else if (what === 'delete' && doc) {
        await hrDismissalApi.remove(doc.record_id)
        openDismissal(tenant, cardId).set(null)
        setDoc(null)
      } else if (what === 'order') {
        const created = await hrApi.createOrder({
          kind: 'dismissal',
          order_date: orderDate,
          basis,
          employees: [cardId],
          body: dismissalBody(type, doc ? { [`${kind}_id`]: doc.record_id } : {}, order),
        })
        openDismissal(tenant, cardId).set(null)
        void queryClient.invalidateQueries({ queryKey: keys.all() })
        navigate(`/admin/hr/orders/${encodeURIComponent(created.record_id)}`)
      }
    },
  })

  const date = formatDate(documentDate, undefined, locale)
  const proposed = skip
    ? reason
    : doc?.number
      ? t('hr.dismissal.basis.notice', { number: doc.number, date })
      : t(`hr.dismissal.basis.${kind}NoNumber`, { date })
  const basis = typedBasis ?? proposed
  const busy = action.isPending
  const locked = doc !== null
  const set = (key: string) => (value: string) => setFields({ ...fields, [key]: value })

  if (restore !== null)
    return (
      <section className="lf-card" aria-labelledby="hr-dismissal-title">
        <div className="lf-card__head">
          <h3 className="lf-card__title" id="hr-dismissal-title">
            {t('hr.dismissal.title')}
          </h3>
        </div>
        <div className="lf-card__body lf-form" aria-busy={restore === 'loading'}>
          {restore === 'loading' ? (
            <Skeleton />
          ) : (
            <>
              <Banner tone="danger">{t('hr.dismissal.loadFailed')}</Banner>
              <div className="lf-btn-row">
                <Button variant="secondary" onClick={() => setAttempt(attempt + 1)}>
                  {t('hr.employees.retry')}
                </Button>
              </div>
            </>
          )}
        </div>
      </section>
    )

  return (
    <section className="lf-card" aria-labelledby="hr-dismissal-title">
      <div className="lf-card__head">
        <h3 className="lf-card__title" id="hr-dismissal-title">
          {t('hr.dismissal.title')}
        </h3>
      </div>
      <div className="lf-card__body lf-form">
        <p className="lf-hint" data-testid="hr-dismissal-no-effect">{t('hr.dismissal.noEffect')}</p>
        {action.isError && <Banner tone="danger">{t(dismissalRefusalId(action.error))}</Banner>}
        <Select
          label={t('hr.dismissal.field.type')}
          width="m"
          name="hr-dismissal-type"
          value={type}
          disabled={locked || busy}
          options={DISMISSAL_TYPES.map((value) => ({ value, label: t(`hr.dismissal.type.${value}`) }))}
          onChange={(value) => {
            setType(value as DismissalType)
            setTypedBasis(null)
            action.reset()
          }}
        />
        {kind === 'application' && !locked && (
          <Checkbox label={t('hr.dismissal.notNeeded')} checked={notNeeded} onChange={setNotNeeded} />
        )}
        {!skip && (
          <>
            <h4 className="lf-card__title">{t(`hr.dismissal.${kind}.title`)}</h4>
            <DateField
              label={t('hr.dismissal.field.documentDate')}
              value={documentDate}
              disabled={locked}
              onChange={(value) => {
                documentDateSet.current = true
                setDocumentDate(value)
              }}
            />
            {DOC_FIELDS[kind].map((key) => (
              <Field
                key={key}
                label={t(`hr.dismissal.field.${key}`)}
                hint={key === 'grounds' ? t('hr.dismissal.field.groundsHint') : undefined}
                width="m"
              >
                {key === 'grounds' ? (
                  <textarea
                    id={`hr-dismissal-${key}`}
                    rows={3}
                    value={fields[key] ?? ''}
                    disabled={locked}
                    onChange={(e) => set(key)(e.target.value)}
                  />
                ) : (
                  <input
                    id={`hr-dismissal-${key}`}
                    value={fields[key] ?? ''}
                    disabled={locked}
                    onChange={(e) => set(key)(e.target.value)}
                  />
                )}
              </Field>
            ))}
            {kind === 'notice' && (
              <HrSignerField
                cardId={cardId}
                date={documentDate}
                author={doc ? (doc.drafted_by ?? '') : undefined}
                value={signerId}
                onChange={setSignerId}
                approved={approved}
                disabled={locked}
                stored={doc?.signer_snapshot}
                storedName={doc?.signer_name}
              />
            )}
            {doc?.state === 'draft' && (
              <p className="lf-hint">{t('hr.dismissal.draftSaved')}</p>
            )}
            {approved && (
              <p data-testid="hr-dismissal-approved">
                {doc.number
                  ? t('hr.dismissal.approvedNumber', { number: doc.number })
                  : t('hr.dismissal.approved')}
              </p>
            )}
            <div className="lf-btn-row">
              {!doc && (
                <Button variant="primary" loading={busy} onClick={() => action.mutate('save')} data-testid="hr-dismissal-save">
                  {t(`hr.dismissal.${kind}.save`)}
                </Button>
              )}
              {doc?.state === 'draft' && (
                <>
                  <Button variant="primary" loading={busy} onClick={() => action.mutate('approve')} data-testid="hr-dismissal-approve">
                    {t('hr.dismissal.approve')}
                  </Button>
                  <Button variant="ghost" disabled={busy} onClick={() => action.mutate('delete')} data-testid="hr-dismissal-delete">
                    {t('hr.dismissal.delete')}
                  </Button>
                </>
              )}
            </div>
          </>
        )}
        {(skip || approved) && (
          <>
            <h4 className="lf-card__title">{t('hr.dismissal.order.title')}</h4>
            <DateField label={t('hr.order.field.date')} value={orderDate}
              disabled={busy}
              onChange={(value) => {
                orderDateSet.current = true
                setOrderDate(value)
              }}
            />
            <DismissalOrderFields values={order} onChange={setOrder} disabled={busy} withReason={skip} />
            <Field label={t('hr.order.field.basis')} width="m">
              <input id="hr-dismissal-basis" value={basis} disabled={busy} onChange={(e) => setTypedBasis(e.target.value)} />
            </Field>
            {(order.last_working_day === '' || basis.trim() === '' || (skip && reason === '')) && (
              <p className="lf-hint" id="hr-dismissal-order-hint" data-testid="hr-dismissal-order-hint">
                {t(skip && reason === '' ? 'hr.dismissal.order.needReason' : 'hr.dismissal.order.needFields')}
              </p>
            )}
            <div className="lf-btn-row">
              <Button
                variant="primary"
                loading={busy}
                disabled={order.last_working_day === '' || basis.trim() === '' || (skip && reason === '')}
                aria-describedby={
                  order.last_working_day === '' || basis.trim() === '' || (skip && reason === '')
                    ? 'hr-dismissal-order-hint'
                    : undefined
                }
                onClick={() => action.mutate('order')}
                data-testid="hr-dismissal-create-order"
              >
                {t('hr.dismissal.order.create')}
              </Button>
            </div>
          </>
        )}
      </div>
    </section>
  )
}
