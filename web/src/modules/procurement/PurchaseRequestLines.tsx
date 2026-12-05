/** PurchaseRequestLines — BP-PROCUREMENT-17. The line actions of an approved request: the officer, the supplier,
 *  the order or contract reference, and cancel with a reason. Each action is one POST of one line event with its own
 *  idempotency key (kept until the write succeeds, so a retry is the same event). Shown only to a holder of
 *  ProcurementLineRecord; the server refuses the rest, and this screen says why in words. */
import { useRef, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { useToast } from '@/hooks/useToast'
import type { ApiError } from '@/types/api'
import { classifyError } from '@/utils/classifyError'
import { procurementApi, procurementQueryKeys, type LineAction, type LineEventItem, type PurchaseRequestLine } from './procurement.api'

export const PROCUREMENT_LINE_RECORD = 'ProcurementLineRecord'

const ACTIONS: LineAction[] = ['officer', 'supplier', 'reference', 'cancel']
// The body fields of each action, in the order of the form. Every field is required by the server.
const FIELDS: Record<LineAction, string[]> = {
  officer: ['officer_id'],
  supplier: ['source_system', 'identifier', 'display_name'],
  reference: ['source_system', 'identifier', 'kind'],
  cancel: ['reason'],
}
const LABEL: Record<string, string> = {
  officer_id: 'fOfficer', source_system: 'fSystem', identifier: 'fIdentifier', display_name: 'fName', kind: 'fKind', reason: 'fReason',
}
const KINDS = ['purchase_order', 'contract'] as const
const newKey = (): string => globalThis.crypto?.randomUUID?.() ?? `k-${Date.now()}-${Math.random().toString(36).slice(2)}`
const initial = (a: LineAction): Record<string, string> => (a === 'reference' ? { kind: 'purchase_order' } : {})

type Translate = (id: string, values?: Record<string, string | number>) => string

// The value an event carries, in words: the officer id, the supplier, the reference or the cancel reason.
const eventValue = (kind: LineAction | 'procurement_document', e: LineEventItem, kindName: (k: string | null | undefined) => string): string => {
  if (kind === 'officer') return e.user_id ?? ''
  if (kind === 'supplier') return e.display_name ?? e.identifier ?? ''
  if (kind === 'procurement_document') return `${kindName(e.kind)} ${e.identifier ?? ''}`.trim()
  return e.reason ?? ''
}
const stamp = (iso: string) => (Number.isNaN(new Date(iso).getTime()) ? iso : iso.slice(0, 16).replace('T', ' '))
// Every recorded event of the line, kind by kind in the order each kind was recorded (the cancel is the single event `cancelled` carries).
const historyRows = (l: PurchaseRequestLine) => {
  const kinds = ['officer', 'supplier', 'procurement_document'] as const
  const rows = kinds.flatMap((k) => l.history[k].map((event, i) => ({ key: `${k}-${i}`, kind: k as LineAction | 'procurement_document', event })))
  return l.cancelled ? [...rows, { key: 'cancel', kind: 'cancel' as const, event: l.cancelled }] : rows
}

export function PurchaseRequestLines({ documentId, lineCount, closed }: { documentId: string; lineCount: number; closed: boolean }) {
  const access = useAccess()
  if (!access.can(PROCUREMENT_LINE_RECORD) || lineCount < 1) return null
  return <LineSection documentId={documentId} lineCount={lineCount} closed={closed} />
}

function LineSection({ documentId, lineCount, closed }: { documentId: string; lineCount: number; closed: boolean }) {
  const intl = useIntl()
  const t: Translate = (id, values) => intl.formatMessage({ id }, values)
  const dash = t('procurement.dash')
  // A reference kind is shown as its translated name; a kind the catalog does not know is the dash, never the raw code.
  const kindName = (k: string | null | undefined) => (k === 'contract' ? t('procurement.line.kindContract') : k === 'purchase_order' ? t('procurement.line.kindPo') : dash)
  const tenantId = useAuth().session?.tenant_id ?? ''
  const qc = useQueryClient()
  const toast = useToast()
  const [lineNo, setLineNo] = useState(1)
  const [action, setAction] = useState<LineAction>('officer')
  const [vals, setVals] = useState<Record<string, string>>({})
  const key = useRef<string | null>(null)

  const line = useQuery({
    queryKey: procurementQueryKeys.line(tenantId, documentId, lineNo),
    queryFn: () => procurementApi.line(documentId, lineNo),
    retry: false,
  })
  const write = useMutation({
    mutationFn: () => {
      if (key.current === null) key.current = newKey()
      return procurementApi.lineAction(documentId, lineNo, action, { ...vals, idempotency_key: key.current })
    },
    onSuccess: () => {
      key.current = null
      setVals(initial(action))
      toast.success(t('procurement.line.saved'))
      void qc.invalidateQueries({ queryKey: procurementQueryKeys.line(tenantId, documentId, lineNo) })
    },
  })

  const change = (name: string, value: string) => {
    key.current = null
    setVals({ ...vals, [name]: value })
  }
  const pick = (a: LineAction) => {
    key.current = null
    setAction(a)
    setVals(initial(a))
  }
  const complete = FIELDS[action].every((f) => (vals[f] ?? '').trim() !== '')

  // Each refusal the server names gets its own sentence; anything else is the generic failure.
  const failure = (err: unknown): string => {
    const e = err as ApiError
    const reason = e.details?.['reason']
    if (reason === 'not_approved') return t('procurement.line.errNotApproved')
    if (reason === 'request_closed') return t('procurement.line.errClosed')
    if (e.serverBusy) return t('procurement.line.errBusy')
    if (e.status === 422) return t('procurement.line.errCheck')
    return t('procurement.line.errOther')
  }

  const l: PurchaseRequestLine | undefined = line.data
  return (
    <section data-testid="pr-line-section">
      <div className="lf-card__body">
        <Select
          name="line"
          label={t('procurement.line.pick')}
          width="s"
          value={String(lineNo)}
          options={Array.from({ length: lineCount }, (_, i) => ({ value: String(i + 1), label: String(i + 1) }))}
          onChange={(v) => setLineNo(Number(v))}
        />
      </div>
      <QueryStateBoundary state={line.isPending ? 'loading' : line.isError ? classifyError(line.error) : 'success'} onRetry={() => void line.refetch()}>
        {l ? (
          <div className="lf-card__body">
            <dl className="lf-dl" data-testid="pr-line-current">
              <dt>{t('procurement.line.officer')}</dt>
              <dd className="mono">{l.officer?.user_id ?? dash}</dd>
              <dt>{t('procurement.line.supplier')}</dt>
              <dd>{l.supplier ? (l.supplier.display_name ?? l.supplier.identifier ?? dash) : dash}</dd>
              <dt>{t('procurement.line.reference')}</dt>
              <dd className="mono">{l.procurement_document ? `${kindName(l.procurement_document.kind)} ${l.procurement_document.identifier ?? ''}`.trim() : dash}</dd>
              <dt>{t('procurement.line.cancelled')}</dt>
              <dd>{l.cancelled ? (l.cancelled.reason ?? t('procurement.line.cancelled')) : dash}</dd>
            </dl>
          </div>
        ) : null}
        {l ? (
          <div className="lf-card__body" data-testid="pr-line-history">
            <h4>{t('procurement.line.history')}</h4>
            {historyRows(l).length === 0 ? (
              <p data-testid="pr-line-history-none">{t('procurement.line.historyNone')}</p>
            ) : (
              <ul>
                {historyRows(l).map((h) => (
                  <li key={h.key} className="mono">
                    {`${t(`procurement.line.${h.kind === 'procurement_document' ? 'reference' : h.kind}`)} · ${t('procurement.versionShort', { n: h.event.version_no })} · ${h.event.performer} · ${stamp(h.event.recorded_at)} · ${eventValue(h.kind, h.event, kindName)}`}
                  </li>
                ))}
              </ul>
            )}
          </div>
        ) : null}
      </QueryStateBoundary>
      <div className="lf-card__body">
        {closed ? <p data-testid="pr-line-closed">{t('procurement.line.closed')}</p> : null}
        <div className="lf-toolbar">
          {ACTIONS.map((a) => (
            <Button key={a} variant={a === action ? 'primary' : 'secondary'} size="sm" disabled={closed} onClick={() => pick(a)}>
              {t(`procurement.line.${a}`)}
            </Button>
          ))}
        </div>
        <form
          onSubmit={(e) => {
            e.preventDefault()
            if (complete) write.mutate()
          }}
        >
          {FIELDS[action].map((f) =>
            f === 'kind' ? (
              <Select
                key={f}
                name={f}
                label={t(`procurement.line.${LABEL[f]}`)}
                width="m"
                value={vals[f] ?? 'purchase_order'}
                options={KINDS.map((k) => ({ value: k, label: kindName(k) }))}
                onChange={(v) => change(f, v)}
                disabled={closed}
              />
            ) : (
              <Field key={f} label={t(`procurement.line.${LABEL[f]}`)} width="m">
                <input name={f} value={vals[f] ?? ''} disabled={closed} maxLength={f === 'reason' ? 500 : undefined} onChange={(e) => change(f, e.target.value)} />
              </Field>
            ),
          )}
          <Button type="submit" variant="primary" disabled={closed || !complete || write.isPending}>
            {t('procurement.line.save')}
          </Button>
        </form>
        {write.isError ? <p role="alert" data-testid="pr-line-error">{failure(write.error)}</p> : null}
      </div>
    </section>
  )
}
