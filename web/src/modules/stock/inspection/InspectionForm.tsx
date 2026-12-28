/** InspectionForm — REQ-949 (BP-STOCK-46). The form of the inspection of an issued receipt: pick the receipt
 *  the server accepts for an inspection (the issued ones and the posted ones), write the damaged quantity of
 *  every line of that receipt, take an optional note and save and issue in ONE call (`POST /inspections`).
 *
 *  There is no draft: the standard document form never sends an inspection (it refuses the kind), so the
 *  form has its own body (`buildInspectionBody`) and its own atom (`StockInspect`). The pure logic is
 *  `inspectionModel` (the authority of the client); the server stays the authority of the truth
 *  (`InspectionShape` and `Checks.inspection`). */
import { useMemo, useState } from 'react'
import { useIntl } from 'react-intl'
import { Link } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access/useAccess'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { FetchError } from '@/components/ui/FetchError'
import { Field } from '@/components/ui/Field'
import { EmptyState } from '@/components/ui/EmptyState'
import { PermissionDenied } from '@/components/ui/PermissionDenied'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { Skeleton } from '@/components/ui/Skeleton'
import { DocBar, DocCard, DocEdit, DocFields } from '@/components/ui/doc/DocLayout'
import { DocLinesTable, type DocColumn } from '@/components/ui/doc/DocLines'
import { problemsByPane } from '@/components/ui/doc/docLayouts'
import { useNames } from '../register/stockNames'
import { stockQueryKeys } from '../register/stockQueryKeys'
import { STOCK_INSPECT } from '../stockPermissions'
import { documentsApi, type StockDocument } from '../documents/documents.api'
import { documentErrorMessageId } from '../documents/documentsModel'
import { DocumentTabs } from '../documents/DocumentTabs'
import { DOCUMENTS_PATH } from '../documents/DocumentList'
import { classifyError, type RendererState } from '@/utils/classifyError'
import { inspectionsApi } from './inspection.api'
import {
  buildInspectionBody,
  emptyInspectionForm,
  inspectionLines,
  validateInspection,
  type InspectionFormState,
} from './inspectionModel'

export interface InspectionFormProps {
  /** Called with the saved and issued inspection. */
  onDone: (saved: StockDocument) => void
  onCancel: () => void
  /** Narrow screens: back to the list. */
  onBack?: () => void
}

export function InspectionForm({ onDone, onCancel, onBack }: InspectionFormProps) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const { session } = useAuth()
  const { can } = useAccess()
  const tenantId = session?.tenant_id ?? ''
  const qc = useQueryClient()
  const [form, setForm] = useState<InspectionFormState>(() => emptyInspectionForm())
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [banner, setBanner] = useState<string | null>(null)

  /** The receipts the picker offers: the issued ones and the posted ones. The list is cut at the hundred
   *  newest receipts of each state (a known limit of the picker, `inspectionsApi.issuedReceipts`). */
  const receipts = useQuery({
    queryKey: stockQueryKeys.inspectionReceipts(tenantId),
    queryFn: () => inspectionsApi.issuedReceipts(),
    retry: false,
  })
  /** The receipt the person picked: its lines are the rows of the form. */
  const receipt = useQuery({
    queryKey: stockQueryKeys.document(tenantId, form.receiptId),
    queryFn: () => documentsApi.get(form.receiptId),
    enabled: form.receiptId !== '',
    retry: false,
  })
  const lines = useMemo(() => inspectionLines(receipt.data, form.damaged), [receipt.data, form.damaged])
  /** The state of the read of the chosen receipt (the shared boundary draws it). No receipt chosen yet: the
   *  read has not started, so the lines card is empty and not loading. */
  const receiptState: RendererState =
    form.receiptId === ''
      ? 'success'
      : receipt.isPending
        ? 'loading'
        : receipt.isError
          ? classifyError(receipt.error)
          : 'success'
  const itemIds = useMemo(() => (receipt.data?.lines ?? []).map((l) => l.catalog_item_id), [receipt.data])
  const name = useNames([{ catalog_item: itemIds }])
  /** The receipts the picker offers, every one of them once and by its number. The client asks the list of the
   *  issued receipts and of the posted ones and joins the two answers, so a receipt that both of them carry is
   *  offered once. */
  const receiptOptions = useMemo(() => {
    const byId = new Map<string, { value: string; label: string }>()
    for (const r of receipts.data?.rows ?? []) {
      if (!byId.has(r.id)) byId.set(r.id, { value: r.id, label: r.number ?? '' })
    }
    return [...byId.values()]
  }, [receipts.data])

  const patch = (p: Partial<InspectionFormState>) => setForm((f) => ({ ...f, ...p }))
  /** Another receipt means other lines: the damaged quantities of the previous one do not carry over. */
  const pickReceipt = (receiptId: string) => {
    setForm((f) => ({ ...f, receiptId, damaged: {} }))
    setErrors((e) => {
      const rest = { ...e }
      delete rest['receiptId']
      return rest
    })
  }
  const setDamaged = (lineNo: number, value: string) =>
    setForm((f) => ({ ...f, damaged: { ...f.damaged, [String(lineNo)]: value } }))

  const save = useMutation({
    mutationFn: (body: Record<string, unknown>) => inspectionsApi.create(body),
    onSuccess: (saved) => {
      void qc.invalidateQueries({ queryKey: stockQueryKeys.documentsAll(tenantId) })
      onDone(saved)
    },
    onError: (e) => setBanner(t(documentErrorMessageId(e))),
  })

  /** The checks of the form before the call: an invalid form is never an inert button and never a call. */
  const submit = () => {
    setBanner(null)
    const check = validateInspection(lines, form)
    setErrors(check)
    if (Object.keys(check).length > 0) return
    save.mutate(buildInspectionBody(lines, form))
  }

  if (!can(STOCK_INSPECT)) return <PermissionDenied />

  const err = (key: string) => (errors[key] ? t(errors[key]) : undefined)
  const lineLabel = (n: number) => intl.formatMessage({ id: 'stock.doc.inspection.line' }, { line: String(n) })
  const columns: DocColumn[] = [
    { key: 'item', label: t('stock.col.item'), cls: 'item' },
    { key: 'received', label: t('stock.doc.inspection.receivedQuantity'), num: true, cls: 'received' },
    { key: 'damaged', label: t('stock.doc.inspection.damagedQuantity'), num: true, cls: 'damaged' },
  ]
  const receiptEmpty = {
    text: t('stock.doc.inspection.receiptEmpty'),
    link: <Link to={DOCUMENTS_PATH}>{t('stock.doc.title')}</Link>,
  }
  /** The two empty states of the lines card: no receipt is chosen yet, and the chosen receipt has no lines
   *  (nothing to inspect — the server refuses an inspection without lines). */
  const linesEmpty =
    form.receiptId === '' ? t('stock.doc.inspection.pickReceipt') : t('stock.doc.inspection.noLines')
  /** REQ-959 criterion 9, the rule of the standard document form: the Save is never silently inert. Where the
   *  form cannot be saved yet, the Save is blocked and the block says why: the reason stands in the card it
   *  belongs to (the lines card of the receipt). */
  const blockedTexts: string[] = []
  if (form.receiptId === '') blockedTexts.push(t('stock.doc.inspection.pickReceipt'))
  else if (receipt.isPending) blockedTexts.push(t('stock.common.loading'))
  else if (lines.length === 0) blockedTexts.push(t('stock.doc.inspection.noLines'))
  const saveBlocked = blockedTexts.length > 0
  const E = DocEdit
  return (
    <>
      <DocBar
        editing
        title={<span>{t('stock.doc.kind.inspection')}</span>}
        onBack={onBack}
        backLabel={t('stock.doc.back')}
        actions={
          <>
            <Button
              variant="primary"
              loading={save.isPending}
              onClick={submit}
              disabled={saveBlocked}
              title={saveBlocked ? blockedTexts.join(' ') : undefined}
              data-testid="inspection-save"
            >
              {t('stock.doc.inspection.save')}
            </Button>
            <Button variant="ghost" onClick={onCancel}>
              {t('stock.doc.dialog.back')}
            </Button>
          </>
        }
      >
        {banner && <Banner tone="danger">{banner}</Banner>}
      </DocBar>
      {/* The tab list of the document form (owner checklist item 21: every panel obeys the layout setting). The
          standard form renders it in the same place; without it the tabs arrangement hides the lines of the
          receipt (the damaged quantity of every line) and there is no way to reach them. */}
      <DocumentTabs lineCount={lines.length} problems={problemsByPane(errors)} />
      <DocCard area="header" title={t('stock.doc.header')} data-testid="inspection-form">
        <DocFields editing>
          <E full>
            {receipts.isPending ? (
              <Skeleton width="60%" />
            ) : receipts.isError ? (
              <FetchError onRetry={() => void receipts.refetch()} />
            ) : (
              <Select
                label={t('stock.doc.inspection.receipt')}
                value={form.receiptId}
                onChange={pickReceipt}
                options={receiptOptions}
                placeholder={t('stock.doc.inspection.pickReceipt')}
                error={err('receiptId')}
                emptyState={receiptOptions.length === 0 ? receiptEmpty : undefined}
                data-testid="inspection-receipt-picker"
              />
            )}
          </E>
          <E full>
            {/* REQ-949 criterion 13: the note is a control of the product (40 px at the desktop width, 44 px at
                640 px and below), so it is a one-line control and not the two-line text area of the standard
                document form. */}
            <Field label={t('stock.doc.field.note')} error={err('note')} optional>
              <input
                type="text"
                value={form.note}
                onChange={(e) => patch({ note: e.target.value })}
                data-testid="inspection-note"
              />
            </Field>
          </E>
        </DocFields>
      </DocCard>
      <DocCard
        area="lines"
        title={t('stock.doc.inspection.lines')}
        count={form.receiptId === '' || receipt.isPending ? undefined : lines.length}
      >
        {/* REQ-949: the lines of the receipt are a table, and the shared boundary draws the state of the read
            (the skeleton of the table while it loads, the load error with its Retry). The picker of the
            receipt is a control and draws its own state (the Skeleton and the FetchError of criterion 9). */}
        <QueryStateBoundary state={receiptState} onRetry={() => void receipt.refetch()}>
          {lines.length === 0 ? (
            /* The first use of the form (no receipt chosen yet) and the receipt without lines (nothing to
               inspect): both say what is missing, in the words of the catalogue. */
            <EmptyState title={linesEmpty} data-testid="inspection-lines-empty" />
          ) : (
            <div className="lf-inspection-lines">
            <DocLinesTable columns={columns} lineLabel={t('stock.doc.col.lineNo')} data-testid="inspection-lines">
              {lines.map((l, i) => (
                <tbody className="lf-lines__item" key={l.lineNo} data-testid={`inspection-line-${l.lineNo}`}>
                  <tr className="lf-lines__row">
                    <td className="is-idx" data-label={t('stock.doc.col.lineNo')}>
                      {l.lineNo}
                    </td>
                    <td className="is-item" data-label={t('stock.col.item')}>
                      {name('catalog_item', receipt.data?.lines.find((d) => d.line_no === l.lineNo)?.catalog_item_id ?? '')}
                    </td>
                    <td className="is-received is-num" data-label={t('stock.doc.inspection.receivedQuantity')}>
                      {l.receivedQuantity}
                    </td>
                    <td className="is-damaged" data-label={t('stock.doc.inspection.damagedQuantity')}>
                      <Field
                        label={`${lineLabel(l.lineNo)}: ${t('stock.doc.inspection.damagedQuantity')}`}
                        hideLabel
                        width="s"
                        error={err(`lines.${i}.damagedQuantity`)}
                      >
                        <input
                          type="text"
                          inputMode="decimal"
                          value={l.damagedQuantity}
                          onChange={(e) => setDamaged(l.lineNo, e.target.value)}
                          data-testid={`inspection-damaged-${l.lineNo}`}
                        />
                      </Field>
                    </td>
                  </tr>
                </tbody>
              ))}
            </DocLinesTable>
          </div>
        )}
        </QueryStateBoundary>
      </DocCard>
    </>
  )
}
