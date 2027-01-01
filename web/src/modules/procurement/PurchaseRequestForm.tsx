/** PurchaseRequestForm — BP-PROCUREMENT-15. The form a requester raises a purchase request with, and the draft it
 *  submits for approval. Practice: a purchase requisition with line items, released after a check (D-251:
 *  Monczka/Handfield/Giunipero/Patterson, the requisition-approval-ordering sequence; ISO 9001 clause 8.4 on
 *  controlling what is bought before it is ordered). CORE: the form, the exact totals the server calculates, the
 *  submit of the draft. TENANT: the priority and kind lists, the units and the departments, the approval path (a
 *  process definition owns it). The revise of an issued request is the second part of this item: it needs the
 *  content of the request, which no route returns today.
 *
 *  The form is the detail pane of the list of the requests (the rule 2a of the design system: one record is
 *  written in the pane of the list, never on a page of its own). The address `admin/procurement/requests/new`
 *  opens it in that pane; the list stays on the screen while it is open.
 *
 *  REQ-970 slice E: the department and the unit of measure are the shared search-and-choose picker
 *  (web/src/components/ui/RefPicker.tsx): the name and the code of the record apart, the search of the name and
 *  of the code in the field itself, never an id. The priority and the kind of a line keep the plain list: they
 *  hold a FIXED WORD, which has no name and no code to show. */
import { useEffect, useState } from 'react'
import { useMutation, useQuery } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { CheckCircle2, Trash2 } from 'lucide-react'
import { useAuth } from '@/auth/AuthContext'
import { Button } from '@/components/ui/Button'
import { DateField } from '@/components/ui/DateField'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { Field } from '@/components/ui/Field'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { RefPicker } from '@/components/ui/RefPicker'
import { Select } from '@/components/ui/Select'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { useToast } from '@/hooks/useToast'
import { MAX_ROWS } from '@/lib/entities/fetchAllRecords'
import { anyPickerTruncated, loadPickerOptions } from '@/lib/entities/pickerOptions'
import type { ReferenceType } from '@/lib/references/referenceLabel'
import { classifyError } from '@/utils/classifyError'
import { ProcurementIntlProvider } from './procurementMessages'
import { refOptions, DEPARTMENT_DISPLAY, UNIT_DISPLAY } from './procurementPickers'
import { procurementApi, procurementQueryKeys, type PurchaseRequestAnswer, type PurchaseRequestBody, type PurchaseRequestFormLine } from './procurement.api'

const PRIORITIES = ['low', 'normal', 'high', 'urgent']
const KINDS = ['material', 'work', 'service']
/** The codes the server answers a wrong field with, and the word of each (Letflow.Modules.Procurement.PurchaseRequest.build/3). */
const CODE_WORD: Record<string, string> = { required: 'required', invalid: 'invalid', unknown: 'unavailable', retired: 'unavailable', mismatch: 'mismatch' }
/** One field of the form: the key is the name the server uses, the label the message id of the field.
 *  `picker` is a field that holds a RECORD: it is the shared search-and-choose picker (REQ-970). */
type Spec = { key: string; label: string; type: 'text' | 'area' | 'date' | 'select' | 'picker'; options?: string; width?: 's' | 'm' | 'l'; extra?: boolean; mono?: boolean }
const HEADER: Spec[] = [
  { key: 'department_id', label: 'department', type: 'picker', options: 'departments', width: 'm' },
  { key: 'priority', label: 'priority', type: 'select', options: 'priorities', width: 's' },
  { key: 'justification', label: 'justification', type: 'area', width: 'l' },
  { key: 'required_date', label: 'requiredDate', type: 'date', width: 's' },
]
const LINE: Spec[] = [
  { key: 'kind', label: 'kind', type: 'select', options: 'kinds', width: 's' },
  { key: 'description', label: 'description', type: 'text', width: 'l' },
  { key: 'quantity', label: 'quantity', type: 'text', width: 's', mono: true },
  { key: 'unit_id', label: 'unit', type: 'picker', options: 'units', width: 's' },
  { key: 'estimated_unit_cost', label: 'unitCost', type: 'text', width: 's', mono: true },
  { key: 'scope', label: 'scope', type: 'area', width: 'l', extra: true },
  { key: 'deliverables', label: 'deliverables', type: 'area', width: 'l', extra: true },
  { key: 'completion_date', label: 'completionDate', type: 'date', width: 's', extra: true },
]
/** The label of a field of the server, taken from the same list the form renders. */
const LABEL_OF: Record<string, string> = Object.fromEntries([...HEADER, ...LINE].map((s) => [s.key, `procurement.form.${s.label}`]))
type Line = PurchaseRequestFormLine
type Problem = { field: string; code: string }
const EMPTY: Line = { kind: 'material', description: '', quantity: '', unit_id: '', estimated_unit_cost: '' }
const newKey = (): string => globalThis.crypto?.randomUUID?.() ?? `k-${Date.now()}-${Math.random().toString(36).slice(2)}`
/** The problems of a refusal: the 422 of the server carries the field and the code of every wrong value. */
function problemsOf(err: unknown): Problem[] {
  const details = (err as { details?: unknown } | null)?.details
  return Array.isArray(details) ? (details as Problem[]) : []
}
/** The problems without the line at the position `n` (the lines are numbered from 1 by the server): the refusal of the
 *  removed line goes with it and the lines after it are renumbered, so a refusal never sits next to another field. */
function withoutLine(problems: Problem[], n: number): Problem[] {
  const removed = `lines[${n + 1}]`
  return problems
    .filter((p) => p.field !== removed && !p.field.startsWith(`${removed}.`))
    .map((p) => {
      const hit = /^lines\[(\d+)\](?:\.(.+))?$/.exec(p.field)
      if (!hit || Number(hit[1]) <= n + 1) return p
      return { ...p, field: hit[2] ? `lines[${Number(hit[1]) - 1}].${hit[2]}` : `lines[${Number(hit[1]) - 1}]` }
    })
}
/** The totals the server calculated for the draft it answered with (exact decimals, never computed here). */
function totalsOf(answer: PurchaseRequestAnswer): { total: string; lines: string[] } {
  const content = (answer.content ?? {}) as { total?: string; lines?: { line_total?: string }[] }
  return { total: content.total ?? '', lines: (content.lines ?? []).map((l) => l.line_total ?? '') }
}
export default function PurchaseRequestForm({
  onCancel,
  onDirtyChange,
}: {
  /** The pane closes: the form is the pane of the list, so Cancel closes the pane and not a page. */
  onCancel?: () => void
  /** True while the form holds an unsaved change: the pane keeps the Escape key then (a close would drop
   *  what the user wrote). */
  onDirtyChange?: (dirty: boolean) => void
} = {}) {
  return <ProcurementIntlProvider><RequestForm onCancel={onCancel} onDirtyChange={onDirtyChange} /></ProcurementIntlProvider>
}
function RequestForm({ onCancel, onDirtyChange }: { onCancel?: () => void; onDirtyChange?: (dirty: boolean) => void }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const tenantId = useAuth().session?.tenant_id ?? ''
  const [head, setHead] = useState<Record<string, string>>({ priority: 'normal' })
  const [lines, setLines] = useState<Line[]>([{ ...EMPTY }])
  const [problems, setProblems] = useState<Problem[]>([])
  const [draft, setDraft] = useState<{ id: string; version_no: number } | null>(null)
  /** The totals the server calculated for the saved draft (exact decimals, never computed here). */
  const [totals, setTotals] = useState<{ total: string; lines: string[] } | null>(null)
  const [issued, setIssued] = useState<{ number: string | null; version_no: number } | null>(null)
  // The key of this attempt stays the same when the submit is retried, so a retry cannot issue twice.
  const [submitKey] = useState(newKey)
  const departments = useOptions('org_unit', tenantId)
  const units = useOptions('catalog_uom', tenantId)
  /** The list of a kind was cut at the cap of the loader: the screen says so (the truncated notice). */
  const cut = anyPickerTruncated(departments.data, units.data)
  const raise = useMutation({ mutationFn: (b: PurchaseRequestBody) => procurementApi.create(b) })
  const send = useMutation({ mutationFn: (a: { id: string; version_no: number }) => procurementApi.submit(a.id, { version_no: a.version_no, content_hash: null, idempotency_key: submitKey }) })
  /** The options of the fixed-word lists (the priority, the kind of a line): a word has no name and no code. */
  const optionsOf = (name: string) =>
    name === 'kinds' ? KINDS.map((k) => ({ value: k, label: t(`procurement.form.kind.${k}`) }))
    : PRIORITIES.map((p) => ({ value: p, label: t(`procurement.form.priority.${p}`) }))
  /** The options of the two record pickers: the name and the code apart (REQ-970). */
  const departmentOptions = refOptions(departments.data ?? [])
  const unitOptions = refOptions(units.data ?? [])
  /** A raised draft is locked here: this screen raises a draft and submits it; a draft is changed on its own page
   *  (BP-PROCUREMENT-19, the draft-edit route). */
  const locked = draft != null
  /** The word of the code the server refuses a value with. */
  const wordOf = (code: string): string => {
    const word = CODE_WORD[code]
    return word ? t(`procurement.form.code.${word}`) : code
  }
  /** The words of the field the server refused, next to that field. */
  const errorFor = (path: string): string | undefined => {
    const hit = problems.find((p) => p.field === path)
    if (!hit) return undefined
    const key = path.slice(path.lastIndexOf('.') + 1)
    return `${t(LABEL_OF[key] ?? key)}: ${wordOf(hit.code)}`
  }
  /** A refusal the server names without a field of its own (the whole block of the lines). */
  const blockProblem = problems.find((p) => p.field === 'lines' || /^lines\[\d+\]$/.test(p.field))
  const blockError = blockProblem ? `${t('procurement.lines')}: ${wordOf(blockProblem.code)}` : undefined
  const field = (spec: Spec, value: string, onChange: (v: string) => void, error?: string, testId?: string) => {
    const label = t(`procurement.form.${spec.label}`)
    if (spec.type === 'picker') {
      // The department and the unit of measure are records: the shared search-and-choose picker, the name and
      // the code of the record apart, the search of the name and of the code in the field itself. The server
      // refuses a request without a department and a line without a unit, so the field is required: it has
      // no cross, and another value replaces the old one.
      const isDepartment = spec.options === 'departments'
      return (
        <RefPicker
          key={spec.key}
          name={spec.key}
          data-testid={testId}
          label={label}
          width={spec.width}
          value={value === '' ? null : value}
          options={isDepartment ? departmentOptions : unitOptions}
          display={isDepartment ? DEPARTMENT_DISPLAY : UNIT_DISPLAY}
          // A unit is chosen from a short list, so its narrow field does not carry the long hint of a
          // search ("Search by name or code"): it says "Choose", as the stock form says (the design of
          // 1 Jan 2027). The department has a long list and keeps the hint of the search.
          placeholder={isDepartment ? undefined : t('procurement.pickers.choose')}
          required
          error={error}
          disabled={locked}
          onChange={(v) => onChange(v ?? '')}
        />
      )
    }
    if (spec.type === 'select') {
      return <Select key={spec.key} name={spec.key} label={label} width={spec.width} value={value} options={optionsOf(spec.options ?? '')} onChange={onChange} error={error} disabled={locked} />
    }
    if (spec.type === 'date') {
      return <DateField key={spec.key} label={label} value={value} onChange={onChange} error={error} disabled={locked} />
    }
    const control = spec.type === 'area'
      ? <textarea name={spec.key} rows={2} value={value} onChange={(e) => onChange(e.target.value)} />
      : <input name={spec.key} type="text" value={value} onChange={(e) => onChange(e.target.value)} />
    return <Field key={spec.key} label={label} width={spec.width} error={error} mono={spec.mono} readOnly={locked}>{control}</Field>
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
    if (locked) return
    setProblems([])
    try {
      const saved = await raise.mutateAsync(body())
      setDraft({ id: saved.document_id, version_no: saved.version_no })
      setTotals(totalsOf(saved))
    } catch (err) {
      refuse(err)
    }
  }
  const onSubmit = async () => {
    if (!draft || issued) return
    setProblems([])
    try {
      // A draft was never issued: it carries no content hash, and the submit issues that exact version.
      const done = await send.mutateAsync({ id: draft.id, version_no: draft.version_no })
      setIssued({ number: done.number ?? null, version_no: done.version_no })
    } catch (err) {
      refuse(err)
    }
  }
  const setLine = (n: number, patch: Partial<Line>) => setLines((all) => all.map((l, i) => (i === n ? { ...l, ...patch } : l)))
  /** The word that says why the actions of the row are closed: a disabled action always says why (owner checklist 13 and 23).
   *  After the submit the request is issued, so it cannot be submitted again. */
  const hint = issued ? t('procurement.form.issuedHint') : locked ? t('procurement.form.locked') : t('procurement.form.saveFirst')
  /** The state of the reference lists: pending while they load, refused when the server cannot answer them. */
  const failed = departments.isError ? departments.error : units.isError ? units.error : null
  const optionsState = departments.isPending || units.isPending ? 'loading' : failed ? classifyError(failed) : 'success'
  /** The form holds a change while a field of the header or of a line differs from the value it started with:
   *  the pane of the list keeps the Escape key then, so a close does not drop what the user wrote. A raised
   *  draft is on the server and the fields are locked, so the form is clean from then on. */
  const headerDirty = Object.entries(head).some(([key, value]) => value !== (key === 'priority' ? 'normal' : ''))
  const linesDirty = lines.some(
    (l) =>
      l.kind !== 'material' ||
      l.description !== '' ||
      l.quantity !== '' ||
      l.unit_id !== '' ||
      l.estimated_unit_cost !== '',
  )
  const dirty = !locked && (headerDirty || linesDirty)
  useEffect(() => {
    onDirtyChange?.(dirty)
    return () => onDirtyChange?.(false)
  }, [dirty, onDirtyChange])
  return (
    <>
      <DetailHeader title={t('procurement.form.title')} />
      <QueryStateBoundary state={optionsState} onRetry={() => { void departments.refetch(); void units.refetch() }}>
        <form className="lf-card__body lf-procurement" onSubmit={(e) => { e.preventDefault(); void onRaise() }}>
          {/* The header of the form is a section of its own: the lede and the fields of the header get the room
              the design system gives a section (the same section the lines of the request are in). */}
          <section className="lf-form__section">
            <p className="lf-hint">{t('procurement.form.lede')}</p>
            {cut ? <TruncatedNotice messageId="procurement.pickers.truncated" count={MAX_ROWS} /> : null}
            <div className="lf-form__row">
              {HEADER.map((s) => field(s, head[s.key] ?? '', (v) => setHead((h) => ({ ...h, [s.key]: v })), errorFor(s.key), `pr-${s.key}`))}
            </div>
          </section>
          {/* The lines are a titled section of the form (the design system's own markup: the title inside a
              lf-form__section, which gives it the room above it and the rule that separates it from the fields). */}
          <section className="lf-form__section">
            <h2 className="lf-form__title">{t('procurement.lines')}</h2>
            {blockError ? <p className="lf-error" data-testid="pr-lines-error">{blockError}</p> : null}
            {lines.map((line, n) => (
              <fieldset key={n} className="lf-form__section">
                <legend>{t('procurement.form.lineNo', { n: n + 1 })}</legend>
                <div className="lf-form__row">
                  {LINE.filter((s) => !s.extra || line.kind !== 'material').map((s) =>
                    field(s, line[s.key as keyof Line] ?? '', (v) => setLine(n, { [s.key]: v }), errorFor(`lines[${n + 1}].${s.key}`), `pr-line-${n}-${s.key}`),
                  )}
                </div>
                {totals?.lines[n] ? <p className="lf-hint mono" data-testid={`pr-line-total-${n}`}>{t('procurement.form.lineTotal', { total: totals.lines[n] })}</p> : null}
                <Button variant="ghost" size="sm" iconOnly icon={<Trash2 className="lf-icon" aria-hidden="true" />} label={t('procurement.form.removeLineNo', { n: n + 1 })} disabled={locked} onClick={() => {
                  setProblems((all) => withoutLine(all, n))
                  setLines((all) => (all.length > 1 ? all.filter((_, i) => i !== n) : all))
                }} />
              </fieldset>
            ))}
            {/* The button keeps its own width inside the grid of the section (a row of the form). */}
            <div className="lf-form__row">
              <Button variant="secondary" size="sm" disabled={locked} onClick={() => setLines((all) => [...all, { ...EMPTY }])}>
                {t('procurement.form.addLine')}
              </Button>
            </div>
            {totals?.total ? <p className="lf-hint mono" data-testid="pr-total">{t('procurement.form.total', { total: totals.total })}</p> : null}
          </section>
          <div className="lf-form__actions">
            <Button type="submit" variant="primary" loading={raise.isPending} disabled={locked} data-testid="pr-save">{t('procurement.form.save')}</Button>
            <Button variant="secondary" disabled={draft == null || issued != null} loading={send.isPending} onClick={() => void onSubmit()} data-testid="pr-submit" aria-describedby="pr-hint">
              {t('procurement.form.submit')}
            </Button>
            {/* The way out of the pane: the form is the pane of the list, and the list shows no close
                button on a wide host, so the form carries the Cancel the two maintenance forms have. */}
            {onCancel != null ? (
              <Button variant="ghost" onClick={onCancel} data-testid="pr-cancel">{t('procurement.form.cancel')}</Button>
            ) : null}
            <span className="lf-hint" id="pr-hint" data-testid="pr-hint">{hint}</span>
          </div>
          {draft ? <p className="lf-hint" data-testid="pr-draft">{t('procurement.form.draft', { n: draft.version_no })}</p> : null}
          {issued ? (
            <div className="lf-banner lf-banner--success" data-testid="pr-issued">
              <CheckCircle2 className="lf-icon" aria-hidden="true" />
              <span>{t('procurement.form.issued', { number: issued.number ?? '-', n: issued.version_no })}</span>
            </div>
          ) : null}
        </form>
      </QueryStateBoundary>
    </>
  )
}
/** The options of a picker: the active records of the type. A failed read leaves the list empty. */
function useOptions(type: ReferenceType, tenantId: string) {
  return useQuery({
    queryKey: procurementQueryKeys.options(tenantId, type),
    queryFn: () => loadPickerOptions(type, []),
    // the list carries a `truncated` flag on the array itself; structural sharing would copy it away
    structuralSharing: false,
    retry: false,
  })
}
