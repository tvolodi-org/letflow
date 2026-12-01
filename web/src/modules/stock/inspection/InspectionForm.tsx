/** InspectionForm — T-3454 (owner D-222 option B). The form of an inspection of one issued receipt: choose the
 *  receipt, write the damaged quantity of every receipt line (0 included) and save it; the call saves AND issues
 *  the inspection document in one go, so there is no draft and no second step.
 *
 *  The receipt owns everything else (the org unit, the item, the unit, the lot, the received quantity); the body
 *  carries the receipt id, an optional note and the damaged quantity per line. The server stays the authority;
 *  its refusals are shown next to the line they name, else in a banner. */
import { useMemo, useState } from 'react'
import { useIntl } from 'react-intl'
import { useMutation, useQueries, useQueryClient } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access/useAccess'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import { PermissionDenied } from '@/components/ui/PermissionDenied'
import { Select } from '@/components/ui/Select'
import { DocBar, DocCard, DocEdit, DocFields } from '@/components/ui/doc/DocLayout'
import { useFocusFirstInvalid } from '@/components/ui/doc/useFocusFirstInvalid'
import { formatQuantity } from '@/lib/formatQuantity'
import { stockQueryKeys } from '../register/stockQueryKeys'
import { useNames } from '../register/stockNames'
import { STOCK_INSPECT } from '../stockPermissions'
import { documentsApi, type StockDocument } from '../documents/documents.api'
import { creatableKinds, documentErrorInfo, documentErrorMessageId, type DocKind } from '../documents/documentsModel'
import { inspectionsApi } from './inspection.api'
import {
  buildInspectionBody,
  emptyInspectionForm,
  inspectionLines,
  validateInspection,
  type InspectionFormState,
} from './inspectionModel'

export interface InspectionFormProps {
  title: string
  /** Called with the saved (and issued) inspection document. */
  onDone: (saved: StockDocument) => void
  onCancel: () => void
  /** Narrow screens: back to the list. */
  onBack?: () => void
  /** The kind select: the inspection is one kind of the stock document screen. */
  onKindChange?: (kind: DocKind) => void
}

/** The message of a refusal of the inspection route. The server's `quantity_invalid` is about the damaged quantity
 *  here (0 is a number on this route), not about the quantity of a document line, so it has its own message. */
function inspectionMessageId(err: unknown): string {
  const id = documentErrorMessageId(err)
  return id === 'stock.doc.error.quantity_invalid' ? 'stock.doc.error.damaged_quantity_invalid' : id
}

export function InspectionForm({ title, onDone, onCancel, onBack, onKindChange }: InspectionFormProps) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const qc = useQueryClient()
  const focusInvalid = useFocusFirstInvalid()
  const [form, setForm] = useState<InspectionFormState>(emptyInspectionForm)
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [banner, setBanner] = useState<string | null>(null)
  const [attempted, setAttempted] = useState(false)

  // The picker lists the issued receipts; only an issued or a posted receipt can be inspected.
  // useQueries with one entry, like the stock pickers and the document pane: the form draws its own loading and
  // error states (the empty picker, the loading lines, the error banner), so these reads are auxiliary lookups.
  const [receipts] = useQueries({ queries: [{
    queryKey: stockQueryKeys.documents(tenantId, 'inspection:receipts'),
    queryFn: () => inspectionsApi.issuedReceipts(),
    retry: false,
  }] })
  const [receipt] = useQueries({ queries: [{
    queryKey: stockQueryKeys.document(tenantId, form.receiptId),
    queryFn: () => documentsApi.get(form.receiptId),
    enabled: form.receiptId !== '',
    retry: false,
  }] })
  const lines = useMemo(() => inspectionLines(receipt.data, form.damaged), [receipt.data, form.damaged])
  const names = useNames(
    receipt.data
      ? [{
          catalog_item: receipt.data.lines.map((l) => l.catalog_item_id),
          catalog_lot: receipt.data.lines.map((l) => l.catalog_lot_id ?? '').filter((x) => x !== ''),
        }]
      : [],
  )

  const save = useMutation({
    mutationFn: (body: Record<string, unknown>) => inspectionsApi.create(body),
    onSuccess: async (saved) => {
      await qc.invalidateQueries({ queryKey: stockQueryKeys.documentsAll(tenantId) })
      onDone(saved)
    },
    onError: (e) => {
      const info = documentErrorInfo(e)
      const messageId = inspectionMessageId(e)
      // A refusal that names a line is shown on that line; the rest goes to the banner. The line is looked up by
      // its number (the number of the receipt line), never by a position: the server may name a line the form does
      // not show (the receipt changed between the read and the write), and then the banner carries the refusal.
      if (info.lineNo !== undefined) {
        const index = lines.findIndex((l) => l.lineNo === info.lineNo)
        if (index >= 0) {
          setErrors({ [`lines.${index}.damagedQuantity`]: messageId })
          focusInvalid()
          return
        }
      }
      setBanner(t(messageId))
    },
  })

  // The route of the inspection asks for `StockInspect` (the storekeeper holds `StockPost` but not it).
  if (!can(STOCK_INSPECT)) return <PermissionDenied />

  const patch = (p: Partial<InspectionFormState>) => setForm((f) => ({ ...f, ...p }))
  const setDamaged = (lineNo: number, value: string) =>
    setForm((f) => ({ ...f, damaged: { ...f.damaged, [String(lineNo)]: value } }))

  const submit = () => {
    setBanner(null)
    setAttempted(true)
    const check = validateInspection(lines, form)
    setErrors(check)
    if (Object.keys(check).length > 0) {
      focusInvalid()
      return
    }
    save.mutate(buildInspectionBody(lines, form))
  }
  const err = (key: string) => (errors[key] ? t(errors[key]) : undefined)

  const receiptOptions = (receipts.data?.rows ?? []).map((r) => ({
    value: r.id,
    label: r.number ?? r.id,
  }))
  const dash = t('stock.common.dash')

  return (
    <>
      <DocBar
        editing
        title={<span>{title}</span>}
        onBack={onBack}
        backLabel={t('stock.doc.back')}
        actions={
          <>
            <Button variant="primary" loading={save.isPending} onClick={submit} data-testid="inspection-save">
              {t('stock.doc.inspection.save')}
            </Button>
            <Button variant="ghost" onClick={onCancel}>
              {t('stock.doc.dialog.back')}
            </Button>
          </>
        }
      >
        {banner && <Banner tone="danger">{banner}</Banner>}
        {receipts.isError && (
          <Banner tone="danger" action={
            <Button variant="ghost" size="sm" onClick={() => void receipts.refetch()}>
              {t('stock.common.retry')}
            </Button>
          }>
            {t('stock.doc.error.generic')}
          </Banner>
        )}
      </DocBar>
      <DocCard area="header" title={t('stock.doc.header')} data-testid="inspection-form">
        <DocFields editing>
          {onKindChange && (
            <DocEdit full>
              <Select
                label={t('stock.doc.col.kind')}
                value="inspection"
                onChange={(k) => onKindChange(k as DocKind)}
                options={creatableKinds(can).map((k) => ({ value: k, label: t(`stock.doc.kind.${k}`) }))}
              />
            </DocEdit>
          )}
          <DocEdit full>
            <Select
              label={t('stock.doc.inspection.receipt')}
              value={form.receiptId}
              onChange={(receiptId) => patch({ receiptId, damaged: {} })}
              options={receiptOptions}
              placeholder={t('stock.doc.inspection.pickReceipt')}
              error={err('receiptId')}
              data-testid="inspection-receipt"
            />
          </DocEdit>
          <DocEdit full>
            <Field label={t('stock.doc.field.note')} error={err('note')} optional>
              <textarea rows={2} value={form.note} onChange={(e) => patch({ note: e.target.value })} data-testid="inspection-note" />
            </Field>
          </DocEdit>
        </DocFields>
      </DocCard>
      <DocCard area="lines" title={t('stock.doc.inspection.lines')} count={lines.length} data-testid="inspection-lines">
        {form.receiptId === '' ? (
          <div className="lf-doc__empty">
            <div className="lf-empty">
              <p className="lf-empty__title">{t('stock.doc.inspection.pickReceipt')}</p>
              <p className="lf-empty__text">{t('stock.doc.inspection.receiptEmpty')}</p>
            </div>
          </div>
        ) : receipt.isPending ? (
          <p className="lf-faint" aria-busy="true">{t('stock.common.loading')}</p>
        ) : receipt.isError ? (
          <Banner tone="danger">{t('stock.doc.error.generic')}</Banner>
        ) : lines.length === 0 ? (
          <div className="lf-doc__empty">
            <div className="lf-empty">
              <p className="lf-empty__title">{t('stock.doc.inspection.receiptEmpty')}</p>
            </div>
          </div>
        ) : (
          <DocFields editing>
            {lines.map((l, i) => (
              <DocEdit full key={l.lineNo}>
                <Field
                  label={`${t('stock.doc.inspection.line', { line: l.lineNo })} · ${
                    names('catalog_item', receipt.data?.lines.find((x) => x.line_no === l.lineNo)?.catalog_item_id ?? '') || dash
                  }`}
                  hint={`${t('stock.doc.inspection.receivedQuantityFull')}: ${formatQuantity(l.receivedQuantity, intl.locale) || dash}`}
                  error={attempted ? err(`lines.${i}.damagedQuantity`) : undefined}
                  width="m"
                  mono
                >
                  <input
                    type="text"
                    inputMode="decimal"
                    autoComplete="off"
                    value={l.damagedQuantity}
                    onChange={(e) => setDamaged(l.lineNo, e.target.value)}
                    data-testid={`inspection-damaged-${l.lineNo}`}
                  />
                </Field>
              </DocEdit>
            ))}
          </DocFields>
        )}
      </DocCard>
    </>
  )
}
