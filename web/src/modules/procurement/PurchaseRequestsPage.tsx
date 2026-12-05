/** PurchaseRequestsPage — BP-PROCUREMENT-14. The purchase requests (list, newest first) with the record in the
 *  detail pane (skill rule 2a). Read only: the list route filters by requester on the server, so a requester sees
 *  their own requests and a holder of ProcurementRequestDecide the whole queue. The status filter is server-side. */
import { useRef, useState } from 'react'
import { useInfiniteQuery, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access/useAccess'
import { Button } from '@/components/ui/Button'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { EmptyState } from '@/components/ui/EmptyState'
import { ListDetail } from '@/components/ui/listDetail'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { StatusPill, type StatusTone } from '@/components/ui/StatusPill'
import { useToast } from '@/hooks/useToast'
import { classifyError } from '@/utils/classifyError'
import { ProcurementIntlProvider } from './procurementMessages'
import { PROCUREMENT_REQUEST_WRITE } from './procurementPermissions'
import { procurementApi, procurementQueryKeys, REQUEST_STATUSES, type DecisionKind, type PurchaseRequestRow } from './procurement.api'
import { PurchaseRequestLines } from './PurchaseRequestLines'

export const PROCUREMENT_REQUEST_DECIDE = 'ProcurementRequestDecide'
const newKey = (): string => globalThis.crypto?.randomUUID?.() ?? `k-${Date.now()}-${Math.random().toString(36).slice(2)}`

const TONES: Record<string, StatusTone> = {
  draft: 'neutral', submitted: 'info', approved: 'success', rejected: 'danger', returned: 'warning', cancelled: 'neutral',
}
const tone = (s: string): StatusTone => TONES[s] ?? 'neutral'
/** The words for a refused decision, by the server's `details.reason`; the self-decision gets its own sentence. */
const REFUSALS = ['self_decision', 'version_closed', 'idempotency_key_reused'] as const
const DECISIONS: DecisionKind[] = ['approve', 'reject', 'return']
const when = (iso: string) => (Number.isNaN(new Date(iso).getTime()) ? iso : iso.slice(0, 16).replace('T', ' '))

export default function PurchaseRequestsPage() {
  return (
    <ProcurementIntlProvider>
      <PurchaseRequestsScreen />
    </ProcurementIntlProvider>
  )
}

function PurchaseRequestsScreen() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  // A status the server sends that the catalog does not know is shown as the dash, never as a raw code.
  const known = (prefix: string, v: string | null) => (v != null && intl.messages[`${prefix}.${v}`] ? t(`${prefix}.${v}`) : t('procurement.dash'))
  const qc = useQueryClient()
  const toast = useToast()
  // One key per (request, version, decision): a retry after a lost answer is the same event, replayed by the server.
  const attempt = useRef<{ sig: string; key: string } | null>(null)
  const canDecide = useAccess().can(PROCUREMENT_REQUEST_DECIDE)
  const tenantId = useAuth().session?.tenant_id ?? ''
  const { can } = useAccess()
  const navigate = useNavigate()
  const params = useParams<{ id?: string }>()
  const [search, setSearch] = useSearchParams()
  const [picked, setPicked] = useState<string | null>(params.id ?? null)
  const selectedId = params.id ?? picked
  const status = search.get('status') ?? ''

  const list = useInfiniteQuery({
    queryKey: procurementQueryKeys.list(tenantId, status),
    queryFn: ({ pageParam }) => procurementApi.list(status, pageParam as string | undefined),
    initialPageParam: '' as string,
    getNextPageParam: (last) => last.next_cursor ?? undefined,
    retry: false,
  })
  const rows = list.data?.pages.flatMap((p) => p.items) ?? []
  const row = rows.find((r) => r.document_id === selectedId)
  const record = useQuery({
    queryKey: procurementQueryKeys.request(tenantId, selectedId ?? ''),
    queryFn: () => procurementApi.get(selectedId as string),
    enabled: selectedId != null,
    retry: false,
  })

  const d = record.data
  const [refusal, setRefusal] = useState<string | null>(null)
  const decide = useMutation({
    mutationFn: (v: { kind: DecisionKind; version_no: number; content_hash: string }) => {
      const sig = `${selectedId}:${v.version_no}:${v.kind}`
      if (attempt.current?.sig !== sig) attempt.current = { sig, key: newKey() }
      return procurementApi.decide(selectedId as string, {
        version_no: v.version_no,
        content_hash: v.content_hash,
        decision: v.kind,
        idempotency_key: attempt.current.key,
      })
    },
    onSuccess: (_r, v) => {
      attempt.current = null
      setRefusal(null)
      toast.success(t(`procurement.decided.${v.kind}`))
      void qc.invalidateQueries({ queryKey: procurementQueryKeys.all(tenantId) })
    },
    onError: (err) => {
      // Show the true state of the record next to the refusal (a closed version stops offering the buttons).
      void qc.invalidateQueries({ queryKey: procurementQueryKeys.all(tenantId) })
      const r = (err as { details?: { reason?: unknown } } | null)?.details?.reason
      const status = (err as { status?: number } | null)?.status
      setRefusal(
        typeof r === 'string' && (REFUSALS as readonly string[]).includes(r)
          ? t(`procurement.refusal.${r}`)
          : status === 403 || status === 404 ? t('procurement.refusal.forbidden') : t('procurement.refusal.failed'),
      )
    },
  })

  const open = (id: string) => {
    setPicked(id)
    setRefusal(null)
    navigate({ pathname: `/admin/procurement/requests/${id}`, search: search.toString() })
  }
  const close = () => {
    setPicked(null)
    setRefusal(null)
    navigate({ pathname: '/admin/procurement/requests', search: search.toString() })
  }
  const setStatus = (value: string) => {
    const next = new URLSearchParams(search)
    if (value === '') next.delete('status')
    else next.set('status', value)
    setSearch(next, { replace: true })
  }

  const columns: DataTableColumn<PurchaseRequestRow>[] = [
    { key: 'number', label: t('procurement.number'), mono: true, render: (r) => r.number ?? t('procurement.dash') },
    { key: 'requester', label: t('procurement.requester'), render: (r) => r.requester ?? t('procurement.dash') },
    { key: 'lines', label: t('procurement.lines'), mono: true, render: (r) => r.line_count },
    {
      key: 'status',
      label: t('procurement.status'),
      render: (r) => (
        <StatusPill tone={tone(r.status)} data-testid={`pr-row-status-${r.document_id}`}>
          {known('procurement.status', r.status)}
        </StatusPill>
      ),
    },
    { key: 'updated', label: t('procurement.updated'), mono: true, render: (r) => when(r.updated_at) },
  ]

  const detail = selectedId ? (
    <QueryStateBoundary
      state={record.isPending ? 'loading' : record.isError ? classifyError(record.error) : 'success'}
      onRetry={() => void record.refetch()}
    >
      {d ? (
        <div data-testid="pr-detail">
          <DetailHeader
            title={row?.number ?? t('procurement.dash')}
            path={row?.requester ?? undefined}
            status={<StatusPill tone={tone(d.state)}>{known('procurement.status', d.state)}</StatusPill>}
          />
          <div className="lf-card__body">
            <dl className="lf-dl">
              <dt>{t('procurement.version')}</dt>
              <dd className="mono">{d.current_version_no}</dd>
              <dt>{t('procurement.fulfilment')}</dt>
              <dd data-testid="pr-fulfilment">{known('procurement.fulfilment', d.fulfilment_status)}</dd>
              <dt>{t('procurement.decisions')}</dt>
              <dd>
                {d.decisions.length === 0 ? (
                  <span data-testid="pr-no-decisions">{t('procurement.noDecisions')}</span>
                ) : (
                  <ul>
                    {d.decisions.map((x) => (
                      <li key={`${x.version_no}-${x.decided_at}`} className="mono">
                        {`${t('procurement.versionShort', { n: x.version_no })} · ${known('procurement.decision', x.decision)} · ${x.performer} · ${when(x.decided_at)}`}
                      </li>
                    ))}
                  </ul>
                )}
              </dd>
            </dl>
            {canDecide && d.state === 'submitted' && d.content_hash != null ? (
              <div className="lf-btn-row lf-decide" data-testid="pr-decide">
                {DECISIONS.map((kind) => (
                  <Button
                    key={kind}
                    variant={kind === 'approve' ? 'primary' : kind === 'reject' ? 'danger' : 'secondary'}
                    size="sm"
                    disabled={decide.isPending}
                    loading={decide.isPending && decide.variables?.kind === kind}
                    onClick={() => decide.mutate({ kind, version_no: d.current_version_no, content_hash: d.content_hash as string })}
                    data-testid={`pr-decide-${kind}`}
                  >
                    {t(`procurement.action.${kind}`, { n: d.current_version_no })}
                  </Button>
                ))}
              </div>
            ) : null}
            {refusal ? <p className="lf-error lf-decide__refusal" role="alert" data-testid="pr-refusal">{refusal}</p> : null}
          </div>
          {row ? <PurchaseRequestLines documentId={d.document_id} lineCount={row.line_count} closed={d.fulfilment_status === 'closed' || d.fulfilment_status === 'cancelled'} /> : null}
        </div>
      ) : null}
    </QueryStateBoundary>
  ) : null

  return (
    <>
      <PageHeader
        eyebrow={t('procurement.eyebrow')}
        title={t('procurement.title')}
        lede={t('procurement.lede')}
        actions={can(PROCUREMENT_REQUEST_WRITE) ? (
          <Button variant="primary" size="sm" onClick={() => navigate('/admin/procurement/requests/new')}>{t('procurement.form.title')}</Button>
        ) : undefined}
      />
      <QueryStateBoundary state={list.isError ? classifyError(list.error) : 'success'} onRetry={() => void list.refetch()}>
        <ListDetail
          screen="procurement.requests"
          listLabel={t('procurement.listPane')}
          listDefault={50}
          listMin={320}
          defaultSelectId={rows.length > 0 ? rows[0]!.document_id : null}
          onDefaultSelect={(id) => setPicked(id)}
          detailOpen={selectedId != null}
          onClose={close}
          list={
            <DataTable
              columns={columns}
              data={rows}
              isLoading={list.isPending}
              emptyMessage={t('procurement.empty.title')}
              emptyText={t('procurement.empty.text')}
              onRowClick={(r) => open(r.document_id)}
              selectedId={selectedId}
              getRowId={(r) => r.document_id}
              error={list.isError ? t('procurement.loadError') : undefined}
              onRetry={() => void list.refetch()}
              labels={{ loading: t('procurement.loading'), retry: t('procurement.retry') }}
            />
          }
          listFooter={
            list.hasNextPage ? (
              <Button variant="secondary" size="sm" onClick={() => void list.fetchNextPage()} data-testid="pr-load-more">
                {t('procurement.loadMore')}
              </Button>
            ) : undefined
          }
          tools={
            <div className="lf-toolbar">
              <Select
                name="status"
                label={t('procurement.filter')}
                width="s"
                value={status}
                options={REQUEST_STATUSES.map((s) => ({ value: s, label: t(`procurement.status.${s}`) }))}
                placeholder={t('procurement.filterAll')}
                onChange={setStatus}
              />
            </div>
          }
          detail={detail}
          empty={
            <div className="lf-card__body">
              <EmptyState title={t('procurement.pick.title')} text={t('procurement.pick.text')} />
            </div>
          }
        />
      </QueryStateBoundary>
    </>
  )
}
