/** PurchaseRequestForm — BP-PROCUREMENT-15. The form a requester raises a purchase request with, and the draft it
 *  submits for approval. Practice: a purchase requisition with line items, released after a check (D-251:
 *  Monczka/Handfield/Giunipero/Patterson, the requisition-approval-ordering sequence; ISO 9001 clause 8.4 on
 *  controlling what is bought before it is ordered). CORE: the form, the exact totals the server calculates, the
 *  submit of the draft. TENANT: the priority and kind lists, the units and the departments, the approval path (a
 *  process definition owns it). The revise of an issued request is the second part of this item: it needs the
 *  content of the request, which no route returns today. */
import { useState } from 'react'
import { useMutation, useQuery } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useAuth } from '@/auth/AuthContext'
import { Button } from '@/components/ui/Button'
import { DateField } from '@/components/ui/DateField'
import { Field } from '@/components/ui/Field'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { useToast } from '@/hooks/useToast'
import { loadPickerOptions } from '@/lib/entities/pickerOptions'
import type { ReferenceType } from '@/lib/references/referenceLabel'
import { classifyError } from '@/utils/classifyError'
import { ProcurementIntlProvider } from './procurementMessages'
import { procurementApi, procurementQueryKeys, type PurchaseRequestBody, type PurchaseRequestLine } from './procurement.api'

const PRIORITIES = ['low', 'normal', 'high', 'urgent']
const KINDS = ['material', 'work', 'service']
/** The codes the server answers a wrong field with, and the word of each (Letflow.Modules.Procurement.PurchaseRequest.build/3). */
const CODE_WORD: Record<string, string> = { required: 'required', invalid: 'invalid', unknown: 'unavailable', retired: 'unavailable', mismatch: 'mismatch' }
/** One field of the form: the key is the name the server uses, the label the message id of the field. */
type Spec = { key: string; label: string; type: 'text' | 'area' | 'date' | 'select'; options?: string; width?: 's' | 'm' | 'l'; extra?: boolean }
const HEADER: Spec[] = [
  { key: 'department_id', label: 'department', type: 'select', options: 'departments', width: 'm' },
  { key: 'priority', label: 'priority', type: 'select', options: 'priorities', width: 's' },
  { key: 'justification', label: 'justification', type: 'area', width: 'l' },
  { key: 'required_date', label: 'requiredDate', type: 'date', width: 's' },
]
const LINE: Spec[] = [
  { key: 'kind', label: 'kind', type: 'select', options: 'kinds', width: 's' },
  { key: 'description', label: 'description', type: 'text', width: 'l' },
  { key: 'quantity', label: 'quantity', type: 'text', width: 's' },
  { key: 'unit_id', label: 'unit', type: 'select', options: 'units', width: 's' },
  { key: 'estimated_unit_cost', label: 'unitCost', type: 'text', width: 's' },
  { key: 'scope', label: 'scope', type: 'area', width: 'l', extra: true },
  { key: 'deliverables', label: 'deliverables', type: 'area', width: 'l', extra: true },
  { key: 'completion_date', label: 'completionDate', type: 'date', width: 's', extra: true },
]
/** The label of a field of the server, taken from the same list the form renders. */
const LABEL_OF: Record<string, string> = Object.fromEntries([...HEADER, ...LINE].map((s) => [s.key, `procurement.form.${s.label}`]))
type Line = PurchaseRequestLine
type Problem = { field: string; code: string }
const EMPTY: Line = { kind: 'material', description: '', quantity: '', unit_id: '', estimated_unit_cost: '' }
const newKey = (): string => globalThis.crypto?.randomUUID?.() ?? `k-${Date.now()}-${Math.random().toString(36).slice(2)}`
/** The problems of a refusal: the 422 of the server carries the field and the code of every wrong value. */
function problemsOf(err: unknown): Problem[] {
  const details = (err as { details?: unknown } | null)?.details
  return Array.isArray(details) ? (details as Problem[]) : []
}
export default function PurchaseRequestForm() {
  return <ProcurementIntlProvider><RequestForm /></ProcurementIntlProvider>
}
function RequestForm() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const tenantId = useAuth().session?.tenant_id ?? ''
  const [head, setHead] = useState<Record<string, string>>({ priority: 'normal' })
  const [lines, setLines] = useState<Line[]>([{ ...EMPTY }])
  const [problems, setProblems] = useState<Problem[]>([])
  const [draft, setDraft] = useState<{ id: string; version_no: number; content_hash: string | null } | null>(null)
  const [issued, setIssued] = useState<{ number: string | null; version_no: number } | null>(null)
  // The key of this attempt stays the same when the submit is retried, so a retry cannot issue twice.
  const [submitKey] = useState(newKey)
  const departments = useOptions('org_unit', tenantId)
  const units = useOptions('catalog_uom', tenantId)
  const raise = useMutation({ mutationFn: (b: PurchaseRequestBody) => procurementApi.create(b) })
  const send = useMutation({ mutationFn: (a: { id: string; version_no: number; content_hash: string | null }) => procurementApi.submit(a.id, { version_no: a.version_no, content_hash: a.content_hash, idempotency_key: submitKey }) })
  const optionsOf = (name: string) =>
    name === 'departments' ? (departments.data ?? [])
    : name === 'units' ? (units.data ?? [])
    : name === 'kinds' ? KINDS.map((k) => ({ value: k, label: t(`procurement.form.kind.${k}`) }))
    : PRIORITIES.map((p) => ({ value: p, label: t(`procurement.form.priority.${p}`) }))
  /** The words of the field the server refused, next to that field. */
  const errorFor = (path: string): string | undefined => {
    const hit = problems.find((p) => p.field === path)
    if (!hit) return undefined
    const key = path.includes('.') ? path.slice(path.lastIndexOf('.') + 1) : path
    const word = CODE_WORD[hit.code]
    return `${t(LABEL_OF[key] ?? key)}: ${word ? t(`procurement.form.code.${word}`) : hit.code}`
  }
  const field = (spec: Spec, value: string, onChange: (v: string) => void, error?: string) => {
    const label = t(`procurement.form.${spec.label}`)
    if (spec.type === 'select') {
      const picker = spec.options === 'departments' || spec.options === 'units'
      return <Select name={spec.key} label={label} width={spec.width} value={value} options={optionsOf(spec.options ?? '')} placeholder={picker ? t('procurement.form.pick') : undefined} onChange={onChange} error={error} />
    }
    if (spec.type === 'date') {
      return <DateField label={label} value={value} onChange={onChange} error={error} />
    }
    const control = spec.type === 'area'
      ? <textarea name={spec.key} rows={2} value={value} onChange={(e) => onChange(e.target.value)} />
      : <input name={spec.key} type="text" value={value} onChange={(e) => onChange(e.target.value)} />
    return <Field label={label} width={spec.width} error={error}>{control}</Field>
  }
  const body = (): PurchaseRequestBody => ({
    department_id: head['department_id'] ?? '',
    justification: head['justification'] ?? '',
    required_date: head['required_date'] ?? '',
    priority: head['priority'] ?? 'normal',
    lines: lines.map((l) => {
      const base = { kind: l.kind, description: l.description, quantity: l.quantity, unit_id: l.unit_id, estimated_unit_cost: l.estimated_unit_cost }
      return l.kind === 'material' ? base : { ...base, scope: l.scope ?? '', deliverables: l.deliverables ?? '', completion_date: l.completion_date ?? '' }
    }),
  })
  const refuse = (err: unknown) => {
    const status = (err as { status?: number } | null)?.status
    setProblems(problemsOf(err))
    if (status === 503) toast.warning(t('procurement.form.busy'))
    else if (status === 404) toast.error(t('procurement.form.gone'))
    else toast.error(t('procurement.form.failed'))
  }
  const onRaise = async () => {
    setProblems([])
    try {
      const saved = await raise.mutateAsync(body())
      setDraft({ id: saved.document_id, version_no: saved.version_no, content_hash: null })
      // The hash the server holds is what the submit must carry; a draft changed in the meantime is refused.
      const detail = await procurementApi.get(saved.document_id)
      setDraft({ id: saved.document_id, version_no: saved.version_no, content_hash: detail.content_hash ?? null })
    } catch (err) {
      refuse(err)
    }
  }
  const onSubmit = async () => {
    if (!draft) return
    setProblems([])
    try {
      const done = await send.mutateAsync({ id: draft.id, version_no: draft.version_no, content_hash: draft.content_hash })
      setIssued({ number: done.number ?? null, version_no: done.version_no })
    } catch (err) {
      refuse(err)
    }
  }
  const setLine = (n: number, patch: Partial<Line>) => setLines((all) => all.map((l, i) => (i === n ? { ...l, ...patch } : l)))
  /** The state of the reference lists: pending while they load, refused when the server cannot answer them. */
  const failed = departments.isError ? departments.error : units.isError ? units.error : null
  const optionsState = departments.isPending || units.isPending ? 'loading' : failed ? classifyError(failed) : 'success'
  return (
    <>
      <PageHeader eyebrow={t('procurement.eyebrow')} title={t('procurement.form.title')} />
      <QueryStateBoundary state={optionsState} onRetry={() => { void departments.refetch(); void units.refetch() }}>
        <form className="lf-card__body" onSubmit={(e) => { e.preventDefault(); void onRaise() }}>
          <div className="lf-form__row">
            {HEADER.map((s) => field(s, head[s.key] ?? '', (v) => setHead((h) => ({ ...h, [s.key]: v })), errorFor(s.key)))}
          </div>
          <h2 className="lf-form__title">{t('procurement.lines')}</h2>
          {lines.map((line, n) => (
            <fieldset key={n} className="lf-form__section">
              <legend>{t('procurement.form.lineNo', { n: n + 1 })}</legend>
              <div className="lf-form__row">
                {LINE.filter((s) => !s.extra || line.kind !== 'material').map((s) =>
                  field(s, line[s.key as keyof Line] ?? '', (v) => setLine(n, { [s.key]: v }), errorFor(`lines[${n}].${s.key}`)),
                )}
              </div>
              <Button variant="ghost" size="sm" onClick={() => setLines((all) => (all.length > 1 ? all.filter((_, i) => i !== n) : all))}>
                {t('procurement.form.removeLine')}
              </Button>
            </fieldset>
          ))}
          <Button variant="secondary" size="sm" onClick={() => setLines((all) => [...all, { ...EMPTY }])}>
            {t('procurement.form.addLine')}
          </Button>
          <div className="lf-form__actions">
            <Button type="submit" variant="primary" loading={raise.isPending}>{t('procurement.form.save')}</Button>
            <Button variant="secondary" disabled={draft == null} loading={send.isPending} onClick={() => void onSubmit()} data-testid="pr-submit">
              {t('procurement.form.submit')}
            </Button>
          </div>
          {draft ? <p className="lf-form__note" data-testid="pr-draft">{t('procurement.form.draft', { n: draft.version_no })}</p> : null}
          {issued ? <p className="lf-form__note" data-testid="pr-issued">{t('procurement.form.issued', { number: issued.number ?? '-', n: issued.version_no })}</p> : null}
        </form>
      </QueryStateBoundary>
    </>
  )
}
/** The options of a picker: the active records of the type. A failed read leaves the list empty. */
function useOptions(type: ReferenceType, tenantId: string) {
  return useQuery({ queryKey: procurementQueryKeys.options(tenantId, type), queryFn: () => loadPickerOptions(type, []), retry: false })
}
