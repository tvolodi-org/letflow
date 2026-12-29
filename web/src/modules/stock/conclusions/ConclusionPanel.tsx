/** ConclusionPanel — BP-STOCK-57 slice S5 (design `docs/bp/stock/conclusions.md` sections 4 and 5): the form of a new
 *  conclusion, of a draft and of the two texts a registered one keeps editable; the actions of a registered or cancelled
 *  conclusion; the History tab. The rules are the server's: a refusal is shown at the field it names. No print (D-285). */
import { useEffect, useState } from 'react'
import { useIntl } from 'react-intl'
import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { DataTable } from '@/components/ui/DataTable'
import { DateField } from '@/components/ui/DateField'
import { Dialog } from '@/components/ui/Dialog'
import { Field } from '@/components/ui/Field'
import { FormActions, FormRow, FormSection } from '@/components/ui/FormSection'
import { Select } from '@/components/ui/Select'
import { useToast } from '@/hooks/useToast'
import { RefPicker } from '@/components/ui/RefPicker'
import { stockQueryKeys } from '../register/stockQueryKeys'
import { formatStockDateTime } from '../register/stockRegisterModel'
import { refOptions, type PickerOption } from '../register/stockPickers'
import { conclusionsApi, type ConclusionDraft, type ConclusionItem, type ConclusionView } from './conclusions.api'

type Refusal = { field: string; message: string }

/** The message id of a refused write and the field it belongs to ('' = the whole form). */
export function refusalOf(error: unknown, writesItems: boolean): Refusal {
  const e = error as { status?: unknown; details?: { reason?: string; field?: string } } | null
  const { reason = '', field = '' } = e?.details ?? {}
  if (e?.status === 422) {
    if (['validity_order', 'item_duplicate', 'no_items', 'reason_required', 'reason_too_long'].includes(reason)) return { field, message: reason }
    if (['conclusion_date', 'valid_from', 'valid_to'].includes(field)) return { field, message: 'date' }
    if (['number', 'kind', 'tnved_code', 'items'].includes(field)) return { field, message: field }
    if (['issued_by', 'note', 'reason'].includes(field)) return { field, message: 'text' }
  }
  if (e?.status === 404) return writesItems ? { field: 'items', message: 'item_gone' } : { field: '', message: 'gone' }
  if (e?.status === 409) {
    if (reason === 'conclusion_duplicate') return { field: 'number', message: reason }
    if (reason === 'definition_not_active') return { field: '', message: reason }
    return { field: '', message: 'changed' }
  }
  return { field: '', message: e?.status === 403 ? 'forbidden' : 'generic' }
}

const EMPTY: ConclusionDraft = { number: '', conclusion_date: '', kind: '', tnved_code: '', valid_from: '', valid_to: '', issued_by: '', note: '', items: [] }

function valuesOf(c: ConclusionView): ConclusionDraft {
  const { number, conclusion_date, kind, tnved_code, valid_from, valid_to, issued_by, note, items } = c
  return { number, conclusion_date, kind, tnved_code, valid_from, valid_to, issued_by: issued_by ?? '', note: note ?? '', items }
}

/** What a write sends of the form: two drafts with the same key hold nothing unsaved between them. */
const draftKey = (d: ConclusionDraft) => JSON.stringify({ ...d, items: d.items.map((i) => i.id) })

/** Tells the page that Escape is taken (a dialog is open, or the form holds unsaved input), so the record stays open. */
function useEscapeTaken(taken: boolean, report?: (taken: boolean) => void) {
  useEffect(() => {
    report?.(taken)
    return () => report?.(false)
  }, [taken, report])
}

function useT() {
  const intl = useIntl()
  return (id: string) => intl.formatMessage({ id: `stock.concl.${id}` })
}

function useRefresh() {
  const qc = useQueryClient()
  const tenantId = useAuth().session?.tenant_id ?? ''
  return (id?: string) => {
    if (id) void qc.invalidateQueries({ queryKey: stockQueryKeys.conclusion(tenantId, id) })
    return qc.invalidateQueries({ queryKey: stockQueryKeys.conclusions(tenantId, '').slice(0, 3) })
  }
}

interface FormProps {
  /** Absent = a new draft. A registered one shows only its two editable texts. */
  conclusion?: ConclusionView
  /** Values a new draft starts from (Copy). */
  copy?: ConclusionDraft
  items: PickerOption[]
  onOpen: (id: string | null) => void
  onDone?: () => void
  initialDialog?: string
  onEscapeTaken?: (taken: boolean) => void
}

export function ConclusionForm({ conclusion, copy, items, onOpen, onDone, initialDialog, onEscapeTaken }: FormProps) {
  const t = useT()
  const toast = useToast()
  const refresh = useRefresh()
  const [values, setValues] = useState(() => (conclusion ? valuesOf(conclusion) : (copy ?? EMPTY)))
  const [refused, setRefused] = useState<Refusal | null>(null)
  const [deleting, setDeleting] = useState(initialDialog === 'delete')
  useEscapeTaken(deleting || draftKey(values) !== draftKey(conclusion ? valuesOf(conclusion) : (copy ?? EMPTY)), onEscapeTaken)
  const registered = conclusion?.state === 'registered'
  const set = (patch: Partial<ConclusionDraft>) => setValues({ ...values, ...patch })
  const error = (field: string) => (refused?.field === field ? t(`err.${refused.message}`) : undefined)

  const write = useMutation({
    mutationFn: async (action: 'save' | 'register' | 'delete') => {
      const id = conclusion?.id
      if (id && action === 'delete') return conclusionsApi.remove(id).then(() => null)
      const { items: chosen, ...header } = values
      const body = registered
        ? { issued_by: values.issued_by, note: values.note }
        : { ...header, items: chosen.map((i) => i.id) }
      const saved = id ? await conclusionsApi.update(id, body) : await conclusionsApi.create(body)
      if (action === 'register') await conclusionsApi.register(saved.id)
      return saved.id
    },
    onMutate: () => setRefused(null),
    onSuccess: async (id, action) => {
      toast.success(t(`done.${action}`))
      await refresh(id ?? undefined)
      if (onDone) onDone()
      else if (id !== (conclusion?.id ?? '')) onOpen(id)
    },
    onError: (e, action) => {
      setDeleting(false)
      // the PUT before a refused Register is committed: the Items tab and History have new data
      if (action === 'register' && conclusion) void refresh(conclusion.id)
      setRefused(refusalOf(e, !registered && action !== 'delete'))
    },
  })

  const text = (key: 'number' | 'tnved_code' | 'issued_by', label: string, mono = false, hint?: string) => (
    <Field label={t(label)} error={error(key)} hint={hint} mono={mono} width="m" optional={key === 'issued_by'}>
      <input name={key} value={values[key]} onChange={(e) => set({ [key]: e.target.value })} />
    </Field>
  )
  const date = (key: 'conclusion_date' | 'valid_from' | 'valid_to', label: string) => (
    <DateField label={t(label)} value={values[key]} error={error(key)} onChange={(value) => setValues((v) => ({ ...v, [key]: value }))} />
  )
  const chosen = new Set(values.items.map((i) => i.id))
  const add = (id: string) => {
    const option = items.find((o) => o.value === id)
    // REQ-965: the row of the draft carries the code and the name of the item APART, so the table of the
    // draft draws the display of the kind of the record (the item of a conclusion is CODE - Title, rule 17):
    // the same words the picker above it shows.
    if (option) set({ items: [...values.items, { id, code: option.code ?? null, name: option.name || null, unit: null, active: true }] })
  }

  return (
    <form className="lf-form" data-testid="conclusion-form" onSubmit={(e) => { e.preventDefault(); write.mutate('save') }}>
      {refused?.field === '' && <Banner tone="danger">{t(`err.${refused.message}`)}</Banner>}
      {!registered && (
        <FormSection>
          <FormRow>
            {text('number', 'col.number')}
            {date('conclusion_date', 'col.date')}
          </FormRow>
          <FormRow>
            <Select label={t('field.kind')} width="m" error={error('kind')} value={values.kind} onChange={(kind) => set({ kind })} placeholder={t('choose')} options={['import', 'export'].map((value) => ({ value, label: t(`kind.${value}`) }))} />
            {text('tnved_code', 'col.tnved', true, t('tnvedHint'))}
          </FormRow>
          <FormRow>
            {date('valid_from', 'col.from')}
            {date('valid_to', 'col.to')}
          </FormRow>
        </FormSection>
      )}
      <FormSection>
        <FormRow>{text('issued_by', 'field.issuedBy')}</FormRow>
        <FormRow>
          <Field label={t('field.note')} error={error('note')} optional>
            <textarea name="note" rows={3} value={values.note} onChange={(e) => set({ note: e.target.value })} />
          </Field>
        </FormRow>
      </FormSection>
      {!registered && (
        <FormSection>
          <RefPicker label={t('item.add')} error={error('items')} value="" onChange={(id) => { if (id !== null) add(id) }} options={refOptions(items.filter((o) => !chosen.has(o.value)))} display="codeName" data-testid="stock-picker-conclusion-item" />
          <DataTable
            data={values.items}
            getRowId={(i: ConclusionItem) => i.id}
            emptyMessage={t('items.empty')}
            columns={[
              { key: 'name', label: t('item.name'), render: (i) => [i.code && i.name ? `${i.code} – ${i.name}` : (i.code ?? i.name ?? '—'), !i.active && `(${t('item.inactive')})`].filter(Boolean).join(' ') },
              {
                key: 'remove',
                label: '',
                align: 'end',
                render: (i) => <Button variant="secondary" size="sm" onClick={() => set({ items: values.items.filter((x) => x.id !== i.id) })}>{t('item.remove')}</Button>,
              },
            ]}
          />
        </FormSection>
      )}
      <FormActions
        saving={write.isPending}
        primary={<Button variant="primary" type="submit" loading={write.isPending}>{t(registered ? 'action.save' : 'action.saveDraft')}</Button>}
        secondary={
          conclusion?.state === 'draft' ? (
            <>
              <Button variant="secondary" disabled={write.isPending} onClick={() => write.mutate('register')}>{t('action.register')}</Button>
              <Button variant="danger" disabled={write.isPending} onClick={() => setDeleting(true)}>{t('action.delete')}</Button>
            </>
          ) : (
            <Button variant="secondary" onClick={() => (onDone ? onDone() : onOpen(null))}>{t('action.close')}</Button>
          )
        }
      />
      <ConfirmDialog
        open={deleting}
        title={t('delete.title')}
        body={t('delete.body')}
        confirmText={t('action.delete')}
        cancelText={t('action.close')}
        confirmVariant="danger"
        isLoading={write.isPending}
        onConfirm={() => write.mutate('delete')}
        onCancel={() => setDeleting(false)}
      />
    </form>
  )
}

interface ActionsProps {
  conclusion: ConclusionView
  canPost: boolean
  canReverse: boolean
  onEdit: () => void
  onCopy: (values: ConclusionDraft) => void
  initialDialog?: string
  onEscapeTaken?: (taken: boolean) => void
}

/** Header actions of a conclusion that is no longer a draft. */
export function ConclusionActions({ conclusion, canPost, canReverse, onEdit, onCopy, initialDialog, onEscapeTaken }: ActionsProps) {
  const t = useT()
  const toast = useToast()
  const refresh = useRefresh()
  const [open, setOpen] = useState(initialDialog === 'cancel')
  const [reason, setReason] = useState('')
  const [refused, setRefused] = useState<Refusal | null>(null)
  useEscapeTaken(open, onEscapeTaken)
  const cancel = useMutation({
    mutationFn: () => conclusionsApi.cancel(conclusion.id, reason),
    onMutate: () => setRefused(null),
    onSuccess: async () => {
      setOpen(false)
      toast.success(t('done.cancel'))
      await refresh(conclusion.id)
    },
    onError: (e) => setRefused(refusalOf(e, false)),
  })
  const registered = conclusion.state === 'registered'
  return (
    <>
      {canPost && registered && <Button variant="secondary" size="sm" onClick={onEdit}>{t('action.editTexts')}</Button>}
      {/* an item made inactive since is left out: the server refuses it on a new draft */}
      {canPost && <Button variant="secondary" size="sm" onClick={() => onCopy({ ...valuesOf(conclusion), items: conclusion.items.filter((i) => i.active) })}>{t('action.copy')}</Button>}
      {canReverse && registered && <Button variant="danger" size="sm" data-testid={`conclusion-cancel-${conclusion.number}`} onClick={() => setOpen(true)}>{t('action.cancel')}</Button>}
      <Dialog
        open={open}
        title={t('cancel.title')}
        subtitle={t('cancel.body')}
        confirmText={t('action.cancel')}
        cancelText={t('action.close')}
        confirmVariant="danger"
        isLoading={cancel.isPending}
        error={refused?.field === '' ? t(`err.${refused.message}`) : null}
        onConfirm={() => cancel.mutate()}
        onCancel={() => setOpen(false)}
      >
        <Field label={t('field.cancelReason')} error={refused?.field === 'reason' ? t(`err.${refused.message}`) : undefined}>
          <textarea name="reason" rows={3} value={reason} onChange={(e) => setReason(e.target.value)} />
        </Field>
      </Dialog>
    </>
  )
}

export function ConclusionHistory({ conclusion }: { conclusion: ConclusionView }) {
  const t = useT()
  const { locale } = useIntl()
  return (
    <>
      {conclusion.history_truncated && <p className="caption">{t('history.truncated')}</p>}
      <DataTable
        data={conclusion.history ?? []}
        getRowId={(h) => `${h.at}:${h.action}`}
        emptyMessage={t('history.empty')}
        columns={[
          { key: 'at', label: t('history.at'), mono: true, render: (h) => formatStockDateTime(h.at, { locale }) },
          { key: 'action', label: t('history.action'), render: (h) => t(`history.${h.action}`) },
          { key: 'who', label: t('history.who'), render: (h) => h.actor_name ?? '—' },
        ]}
      />
    </>
  )
}
