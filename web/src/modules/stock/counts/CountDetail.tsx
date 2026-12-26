/** CountDetail — GH 3735 / REQ-702. One count in the detail panel: the order facts, the actions its status and the
 *  user's atoms allow (issue, cancel, close after a confirm dialog; open straight away), the edit form for a draft,
 *  and from status counting on the count sheet. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { Link } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { X } from 'lucide-react'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access/useAccess'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { DocumentRecord, DocumentSingle } from '@/components/ui/doc/DocumentWorkspace'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { StatusPill } from '@/components/ui/StatusPill'
import { useToast } from '@/hooks/useToast'
import { classifyError } from '@/utils/classifyError'
import { useNames } from '../register/stockNames'
import { countsApi, type CountOrder } from './counts.api'
import { CountOrderForm } from './CountOrderForm'
import { CountPostingPanel } from './CountPostingPanel'
import { CountSheet } from './CountSheet'
import { DifferencesPanel } from './DifferencesPanel'
import { PaperworkButtons } from './PaperworkButtons'
import { ScanField } from './ScanField'
import { countsQueryKeys } from './countsQueryKeys'
import { canCancel, canClose, canEdit, canIssue, canOpen, canScan, formatInZone, freezeState, hasSheet, reasonMessageId, statusTone, STOCK_COUNT_RECORD } from './countsModel'
import { useCountsWrite } from './useCountsWrite'

type Confirm = 'issue' | 'cancel' | 'close'

/** REQ-766: the reason the server gives for an ended freeze. Its domain is posted, cancelled and expired
 *  (Letflow.Modules.Stock.FreezeState.state/3), so the banner reads the reason the order carries. */
function freezeReasonId(reason: CountOrder['freeze_end_reason']): string {
  if (reason === 'cancelled') return 'counts.freeze.reason.cancelled'
  if (reason === 'expired') return 'counts.freeze.reason.expired'
  return 'counts.freeze.reason.posted'
}

/** REQ-766: the freeze of the counted locations, as the server computed it: active until the end time, expired
 *  with its time, ended with the reason. No banner for an order that does not ask for the freeze. */
function FreezeBanner({ order }: { order: CountOrder }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const state = freezeState(order)
  if (state === 'none') return null
  const text =
    state === 'active'
      ? intl.formatMessage({ id: 'counts.freeze.banner.active' }, { time: formatInZone(order.freeze_until) })
      : state === 'expired'
        ? intl.formatMessage({ id: 'counts.freeze.banner.expired' }, { time: formatInZone(order.freeze_until) })
        : intl.formatMessage({ id: 'counts.freeze.banner.ended' }, { reason: t(freezeReasonId(order.freeze_end_reason)) })
  return (
    <div data-testid="count-freeze-banner">
      <Banner tone={state === 'expired' ? 'warning' : 'info'} title={t('counts.detail.freeze')}>
        {text}
      </Banner>
    </div>
  )
}

function Facts({ order }: { order: CountOrder }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const ids = (o: CountOrder) => ({
    org_unit: [o.org_unit_id],
    org_employee: [...(o.chair_employee_id ? [o.chair_employee_id] : []), ...o.member_employee_ids],
    location_node: o.location_ids,
  })
  const name = useNames([ids(order)])
  const dash = t('stock.common.dash')
  const list = (type: 'org_employee' | 'location_node', xs: string[]) => (xs.length === 0 ? t('counts.detail.none') : xs.map((x) => name(type, x)).join(', '))
  return (
    <dl className="lf-dl" data-testid="count-facts">
      <dt>{t('counts.col.orgUnit')}</dt>
      <dd>{name('org_unit', order.org_unit_id)}</dd>
      <dt>{t('counts.col.kind')}</dt>
      <dd>{t(`counts.kind.${order.kind}`)}</dd>
      <dt>{t('counts.col.plannedStart')}</dt>
      <dd>{formatInZone(order.planned_start) || dash}</dd>
      <dt>{t('counts.detail.plannedEnd')}</dt>
      <dd>{formatInZone(order.planned_end) || dash}</dd>
      <dt>{t('counts.col.chair')}</dt>
      <dd>{name('org_employee', order.chair_employee_id) || dash}</dd>
      <dt>{t('counts.detail.members')}</dt>
      <dd>{list('org_employee', order.member_employee_ids)}</dd>
      <dt>{t('counts.detail.locations')}</dt>
      <dd>{list('location_node', order.location_ids)}</dd>
      <dt>{t('counts.detail.note')}</dt>
      <dd>{order.note ?? dash}</dd>
      {order.issued_at && (
        <>
          <dt>{t('counts.detail.issuedAt')}</dt>
          <dd>{formatInZone(order.issued_at)}</dd>
        </>
      )}
    </dl>
  )
}

export function CountDetail({ id, onClose }: { id: string; onClose: () => void }) {
  const intl = useIntl()
  const t = (mid: string) => intl.formatMessage({ id: mid })
  const toast = useToast()
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const [editing, setEditing] = useState(false)
  const [confirm, setConfirm] = useState<Confirm | null>(null)
  const [highlight, setHighlight] = useState<number | null>(null)

  const query = useQuery({
    queryKey: countsQueryKeys.detail(tenantId, id),
    queryFn: () => countsApi.get(id),
    retry: false,
  })
  const run = useCountsWrite((kind: Confirm | 'open') => countsApi[kind](id))
  const order = query.data

  async function act(kind: Confirm | 'open') {
    const res = await run.submit(kind)
    if (res.ok) {
      toast.success(t(`counts.toast.${{ issue: 'issued', cancel: 'cancelled', open: 'opened', close: 'closed' }[kind]}`))
      setConfirm(null)
    }
  }

  const closeButton = (
    <Button variant="ghost" size="sm" iconOnly label={t('counts.action.closePanel')} icon={<X className="lf-icon" aria-hidden="true" />} onClick={onClose} data-testid="count-detail-close" />
  )

  if (query.isError && (query.error as { status?: number } | null)?.status === 404) {
    return (
      <DocumentSingle onClose={onClose}>
        <DetailHeader title={t('counts.title')} actions={closeButton} />
        <div className="lf-card__body">
          <Banner tone="info" action={<Link to="/admin/stock/counts" className="lf-btn lf-btn--ghost lf-btn--sm lf-not-found-back" data-testid="register-not-found-back">{t('stock.doc.back')}</Link>}>{t('counts.error.notFound')}</Banner>
        </div>
      </DocumentSingle>
    )
  }
  const state = query.isPending ? 'loading' : query.isError ? classifyError(query.error) : 'success'
  if (state !== 'success') return <DocumentSingle onClose={onClose}><QueryStateBoundary state={state} onRetry={() => void query.refetch()}>{null}</QueryStateBoundary></DocumentSingle>
  return (
    <QueryStateBoundary state={state} onRetry={() => void query.refetch()}>
      {order && editing ? (
        <DocumentSingle onClose={() => setEditing(false)}><CountOrderForm order={order} onSaved={() => setEditing(false)} onDiscard={() => setEditing(false)} /></DocumentSingle>
      ) : order ? (
        <>
          <DocumentRecord
            title={order.number ?? t('counts.title')}
            status={<StatusPill tone={statusTone(order.status)}>{t(`counts.status.${order.status}`)}</StatusPill>}
            onClose={onClose}
            actions={
              <>
                {canEdit(order, can) && <Button variant="secondary" size="sm" onClick={() => setEditing(true)} data-testid="count-edit">{t('counts.action.edit')}</Button>}
                {canIssue(order, can) && <Button variant="primary" size="sm" onClick={() => setConfirm('issue')} data-testid="count-issue">{t('counts.action.issue')}</Button>}
                {canOpen(order, can) && <Button variant="primary" size="sm" loading={run.isPending} onClick={() => void act('open')} data-testid="count-open">{t('counts.action.open')}</Button>}
                {canClose(order, can) && <Button variant="primary" size="sm" onClick={() => setConfirm('close')} data-testid="count-close">{t('counts.action.close')}</Button>}
                {canCancel(order, can) && <Button variant="danger" size="sm" onClick={() => setConfirm('cancel')} data-testid="count-cancel">{t('counts.action.cancel')}</Button>}
                {closeButton}
              </>
            }
            header={<Facts order={order} />}
            lines={
              <>
                <FreezeBanner order={order} />
                {run.error !== null && confirm === null && <Banner tone="danger">{t(reasonMessageId(run.error))}</Banner>}
                <PaperworkButtons order={order} />
                {canScan(order, can) && <ScanField orderId={order.id} locationIds={order.location_ids} onLine={setHighlight} />}
                {!hasSheet(order) && <p className="lf-hint">{t('counts.sheet.emptyText')}</p>}
                {hasSheet(order) && (
                  <CountSheet orderId={order.id} status={order.status} canRecord={can(STOCK_COUNT_RECORD)} highlightLine={highlight} />
                )}
                <DifferencesPanel order={order} />
                <CountPostingPanel order={order} />
              </>
            }
          />
          {confirm !== null && (
            <ConfirmDialog
              open
              title={t(`counts.confirm.${confirm}.title`)}
              body={t(`counts.confirm.${confirm}.body`)}
              confirmText={t(`counts.confirm.${confirm}.ok`)}
              cancelText={t('counts.confirm.keep')}
              confirmVariant={confirm === 'cancel' ? 'danger' : 'primary'}
              isLoading={run.isPending}
              error={run.error !== null ? t(reasonMessageId(run.error)) : null}
              onConfirm={() => void act(confirm)}
              onCancel={() => {
                setConfirm(null)
                run.reset()
              }}
            />
          )}
        </>
      ) : null}
    </QueryStateBoundary>
  )
}
