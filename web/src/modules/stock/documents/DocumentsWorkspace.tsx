/** DocumentsWorkspace — T-1379 (GATE B rework R2). One screen for the three document routes (list, one document, new
 *  document) on the platform document form (`lf-doc`): list | header card | lines table on desktop screens, the open document replacing the list under 900 px. The record is never in a modal
 *  (rule 2a); the list stays mounted while the user clicks other rows; Escape closes a viewed document. */
import { useEffect, useState } from 'react'
import { useIntl } from 'react-intl'
import { Link, useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { useQueries } from '@tanstack/react-query'
import { OfficialFormMenu } from '../forms/OfficialFormMenu'
import { formsForDocument, isDocumentForm, DOCUMENT_FORM_SUFFIX } from '../forms/officialForms'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access/useAccess'
import { useUiLocale, getUiLocale } from '@/i18n/uiLocaleStore'
import { actorLabel } from '@/lib/references/actorLabel'
import { REFERENCE_MESSAGES } from '@/lib/references/referenceMessages'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { NewMenu } from '@/components/ui/NewMenu'
import { PageHeader } from '@/components/ui/PageHeader'
import { ProcessBindingStrip } from '@/components/processBindings/ProcessBindingStrip'
import { StockHelpLink } from '@/modules/stock/help/StockHelpLink'
import { PermissionDenied } from '@/components/ui/PermissionDenied'
import { Skeleton } from '@/components/ui/Skeleton'
import { StatusPill } from '@/components/ui/StatusPill'
import { DocBar, DocBlank, DocCard, DocField, DocFields, DocGroup, DocLayout } from '@/components/ui/doc/DocLayout'
import { DocumentTabs } from './DocumentTabs'
import { LinesEditor } from './LinesEditor'
import { RegisterError } from '../register/RegisterShell'
import { usePdfDownload } from '@/hooks/usePdfDownload'
import { stockQueryKeys } from '../register/stockQueryKeys'
import { useNames } from '../register/stockNames'
import { STOCK_INSPECT, STOCK_POST } from '../stockPermissions'
import { InspectionForm } from '../inspection/InspectionForm'
import { parseFilename } from '@/lib/parseFilename'
import { movementsLinkFor, type NameIds } from '../register/stockRegisterModel'
import { documentsApi, type StockDocument } from './documents.api'
import { DocumentActions } from './DocumentActions'
import { DocumentForm } from './DocumentForm'
import { DOCUMENTS_PATH, DocumentList } from './DocumentList'
import { DOCUMENTS_LAYOUT_SCREEN } from './lineColumns'
import { useLayoutPrefs } from '@/hooks/useLayoutPrefs'
import { useLayoutMessages } from '@/components/ui/layout/layoutMessages'
import {
  DOC_KINDS,
  DISPLAY_STATES,
  creatableKinds,
  documentPrintable,
  formatEventTime,
  isInspection,
  isOpening,
  isTwoSide,
  printErrorMessageId,
  lineFromDocument,
  sidesOf,
  type DocKind,
} from './documentsModel'
import { documentStateTone as stateTone } from '@/lib/documentStateTone'

const NO_ERRORS: Record<string, string> = {}
const noop = (): void => undefined

export type WorkspaceMode = 'list' | 'view' | 'create'

function nameIds(doc: StockDocument): NameIds {
  const out: NameIds = {}
  const add = (type: keyof NameIds, id: string | null | undefined) => {
    if (id) (out[type] ??= []).push(id)
  }
  add('org_unit', doc.org_unit_id)
  add('location_node', doc.location_id)
  add('org_employee', doc.responsible_id)
  add('catalog_counterparty', doc.counterparty_id)
  if (isTwoSide(doc.kind)) {
    const { from, to } = sidesOf(doc)
    for (const side of [from, to]) {
      add('org_unit', side.orgUnitId)
      add('location_node', side.locationId)
      add('org_employee', side.responsibleId)
    }
  }
  for (const l of doc.lines) {
    add('catalog_item', l.catalog_item_id)
    add('catalog_uom', l.catalog_uom_id)
    add('catalog_lot', l.catalog_lot_id)
    add('location_node', l.location_id)
    add('org_employee', l.responsible_id)
  }
  return out
}

function DocumentView({ id, onBack }: { id: string; onBack: () => void }) {
  const intl = useIntl()
  const t = (m: string) => intl.formatMessage({ id: m })
  const { session } = useAuth()
  const access = useAccess()
  const tenantId = session?.tenant_id ?? ''
  const uiLocale = useUiLocale()
  const [editing, setEditing] = useState(false)
  const pdf = usePdfDownload(parseFilename)
  // useQueries (like the pickers): the pane draws its own loading and error states.
  const [query] = useQueries({ queries: [{
    queryKey: stockQueryKeys.document(tenantId, id),
    queryFn: () => documentsApi.get(id),
    retry: false,
  }] })
  const doc = query.data
  const name = useNames(doc ? [nameIds(doc)] : [])
  // T-3454: the inspected receipt of an inspection, read to show its number (the header carries its id only).
  // useQueries with one entry, like the pane above and like the pickers: a silent field lookup, not a screen
  // state (the pane draws its own loading and error states).
  const [receipt] = useQueries({ queries: [{
    queryKey: stockQueryKeys.document(tenantId, doc?.receipt_document_id ?? ''),
    queryFn: () => documentsApi.get(doc!.receipt_document_id!),
    enabled: Boolean(doc?.receipt_document_id),
    retry: false,
  }] })
  const dash = t('stock.common.dash')
  const when = (iso: string | null | undefined) => formatEventTime(iso, intl.locale, dash)
  const known = (list: readonly string[], prefix: string, v: string) => (list.includes(v) ? t(`${prefix}.${v}`) : v)

  // Escape closes the viewed document (not while editing or while a dialog is open).
  const navigate = useNavigate()
  useEffect(() => {
    if (editing) return
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== 'Escape' || e.defaultPrevented) return
      if (document.querySelector('[role="dialog"], dialog[open]')) return
      navigate(DOCUMENTS_PATH)
    }
    document.addEventListener('keydown', onKey)
    return () => document.removeEventListener('keydown', onKey)
  }, [editing, navigate])

  if (query.isPending) {
    return (
      <>
        <DocBar title={<Skeleton width="12em" />} onBack={onBack} backLabel={t('stock.doc.back')} />
        <div data-testid="document-loading" aria-busy="true" aria-label={t('stock.common.loading')} className="lf-card lf-doc__header">
          <Skeleton width="60%" />
        </div>
      </>
    )
  }
  if (query.isError || !doc) {
    return (
      <>
        <DocBar title={t('stock.doc.title')} onBack={onBack} backLabel={t('stock.doc.back')} />
        <div className="lf-card lf-doc__header">
          <RegisterError error={query.error} onRetry={() => void query.refetch()} back={{ to: DOCUMENTS_PATH, label: t('stock.doc.back') }} />
        </div>
      </>
    )
  }
  const kindName = known([...DOC_KINDS, 'quick_count'], 'stock.doc.kind', doc.kind)
  const lines = [...doc.lines].sort((a, b) => a.line_no - b.line_no)
  const tone = stateTone(doc.state)
  const isReceipt = doc.kind === 'receipt'
  const two = isTwoSide(doc.kind)
  const opening = isOpening(doc.kind)
  const inspection = isInspection(doc.kind)
  const sides = sidesOf(doc)

  if (editing) {
    return (
      <DocumentForm
        doc={doc}
        title={`${t('stock.doc.editTitle')}: ${kindName}${doc.number ? ` ${doc.number}` : ''}`}
        onBack={onBack}
        onDone={() => setEditing(false)}
        onCancel={() => setEditing(false)}
      />
    )
  }

  const refMsg = REFERENCE_MESSAGES[uiLocale]
  const actor = (ref: string | null | undefined, label?: string | null) =>
    ref && ref === access.userId ? refMsg.you : label || actorLabel(ref, access.userId, refMsg)
  const row = (label: string, value: string | null | undefined, mono = false, always = true) =>
    always || value ? <DocField label={label} value={value ? value : dash} mono={mono} empty={!value} /> : null
  const hasPosting = Boolean(doc.issued_at || doc.posted_at || doc.posted_by || doc.reversed_at || doc.reversed_by)
  const viewLines = lines.map(lineFromDocument)

  return (
    <>
      <DocBar
        title={
          <>
            <span>{kindName}</span>{' '}
            {doc.number ? <span className="lf-doc__num">{doc.number}</span> : <span>({t('stock.doc.draftMark').toLowerCase()})</span>}
          </>
        }
        status={
          <StatusPill tone={tone.tone} glyph={tone.glyph}>
            {known(DISPLAY_STATES, 'stock.doc.state', doc.state)}
          </StatusPill>
        }
        onBack={onBack}
        backLabel={t('stock.doc.back')}
        actions={
          <>
            <DocumentActions doc={doc} onEdit={() => setEditing(true)} />
            {(doc.state === 'posted' || doc.state === 'reversed') && (
              <Link to={movementsLinkFor(doc.id)}>{t('stock.doc.movementsLink')}</Link>
            )}
            <OfficialFormMenu
              forms={formsForDocument(doc)}
              busyKey={pdf.busyKey}
              wordOnly={pdf.wordOnly}
              plain={
                documentPrintable(doc)
                  ? [
                      {
                        key: 'print',
                        label: t('stock.doc.print'),
                        testId: 'document-print',
                        onPick: () => {
                          const lang = getUiLocale()
                          void pdf.run('print', () => documentsApi.print(doc.id, lang), `${doc.number ?? doc.id}.pdf`, printErrorMessageId, {
                            fetch: () => documentsApi.print(doc.id, lang, 'docx'),
                            fallbackName: `${doc.number ?? doc.id}.docx`,
                          })
                        },
                      },
                    ]
                  : []
              }
              onPick={(form, format, lang) => {
                if (!isDocumentForm(form)) return
                void pdf.run(
                  `form-${form}-${format}`,
                  () => documentsApi.printForm(doc.id, form, format, lang),
                  `${doc.number ?? doc.id}${DOCUMENT_FORM_SUFFIX[form]}.${format}`,
                  printErrorMessageId,
                  format === 'pdf'
                    ? {
                        fetch: () => documentsApi.printForm(doc.id, form, 'docx', lang),
                        fallbackName: `${doc.number ?? doc.id}${DOCUMENT_FORM_SUFFIX[form]}.docx`,
                      }
                    : undefined,
                )
              }}
            />
          </>
        }
      >
        {pdf.error !== null && <Banner tone="danger">{t(pdf.error)}</Banner>}
        {doc.posting_check === 'mismatch' && (
          <Banner tone="warning" title={t('stock.doc.mismatch.title')}>
            {t('stock.doc.mismatch.body')}
          </Banner>
        )}
        {doc.state === 'issued' && !inspection && (
          <Banner tone="info" action={<Link to="/tasks">{t('stock.doc.waiting.link')}</Link>}>
            {t(opening ? 'stock.doc.waiting.opening' : 'stock.doc.waiting.text')}
          </Banner>
        )}
      </DocBar>
      <DocumentTabs lineCount={lines.length} />
      <DocCard area="header" title={t('stock.doc.header')}>
        <DocFields data-testid="document-header">
          {row(t('stock.doc.col.number'), doc.number, true)}
          {!opening && !inspection && row(t('stock.col.time'), when(doc.event_time), true)}
          {!two && row(t('stock.col.orgUnit'), name('org_unit', doc.org_unit_id))}
          {!two && !opening && !inspection && row(t('stock.col.location'), name('location_node', doc.location_id))}
          {!two && !opening && !inspection && row(t('stock.col.responsible'), name('org_employee', doc.responsible_id))}
          {inspection && row(t('stock.doc.inspection.receiptOf'), receipt.data?.number ?? null, true)}
          {inspection && row(t('stock.doc.inspection.receiptVersion'), doc.receipt_version_no != null ? String(doc.receipt_version_no) : null, true, false)}
          {isReceipt && row(t('stock.doc.field.counterparty'), name('catalog_counterparty', doc.counterparty_id), false, false)}
          {isReceipt && row(t('stock.doc.field.supplierRef'), doc.supplier_document_ref, true, false)}
          {isReceipt && row(t('stock.doc.field.receivedOn'), doc.received_on, true, false)}
          {doc.reason_code && row(t('stock.doc.field.reasonCode'), doc.kind === 'quick_count' ? known(['recount', 'found', 'missing', 'damaged', 'other'], 'stock.qc.reason', doc.reason_code) : known(['lost', 'damaged', 'used_up', 'other'], 'stock.doc.writeOffReason', doc.reason_code))}
          {doc.reason_text && row(t('stock.doc.field.reasonText'), doc.reason_text)}
          {row(t('stock.doc.field.note'), doc.note, false, false)}
          {opening && doc.external_ref_id && row(t('stock.doc.field.externalRefSystem'), doc.external_ref_system, true)}
          {opening && doc.external_ref_id && row(t('stock.doc.field.externalRefId'), doc.external_ref_id, true)}
          {hasPosting && <DocGroup>{t('stock.doc.group.posting')}</DocGroup>}
          {row(t('stock.doc.field.issuedAt'), doc.issued_at ? when(doc.issued_at) : null, true, false)}
          {row(t('stock.doc.field.postedAt'), doc.posted_at ? when(doc.posted_at) : null, true, false)}
          {row(t('stock.doc.field.postedBy'), actor(doc.posted_by, doc.posted_by_label), false, false)}
          {row(t('stock.doc.field.reversedAt'), doc.reversed_at ? when(doc.reversed_at) : null, true, false)}
          {row(t('stock.doc.field.reversedBy'), actor(doc.reversed_by, doc.reversed_by_label), false, false)}
        </DocFields>
        {two && (['from', 'to'] as const).map((side) => (
          <section key={side} data-testid={`view-side-${side}`} aria-label={t(`stock.doc.side.${side}`)}>
            <DocFields>
              <DocGroup>{t(`stock.doc.side.${side}`)}</DocGroup>
              {row(t('stock.col.orgUnit'), name('org_unit', sides[side].orgUnitId))}
              {row(t('stock.col.location'), name('location_node', sides[side].locationId))}
              {row(t('stock.col.responsible'), name('org_employee', sides[side].responsibleId))}
            </DocFields>
          </section>
        ))}
      </DocCard>
      <LinesEditor
        kind={doc.kind as DocKind}
        lines={viewLines}
        errors={NO_ERRORS}
        onChange={noop}
        readOnly
        footer={
          <div className="lf-btn-row">
            <Button variant="ghost" onClick={() => void query.refetch()}>{t('stock.doc.reload')}</Button>
          </div>
        }
      />
    </>
  )
}

function DocumentCreate({ kind, onBack }: { kind: DocKind; onBack: () => void }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const navigate = useNavigate()
  const [, setSearch] = useSearchParams()
  const onKindChange = (k: DocKind) => setSearch({ kind: k }, { replace: true })
  const onDone = (saved: StockDocument) => navigate(`${DOCUMENTS_PATH}/${encodeURIComponent(saved.id)}`)
  const onCancel = () => navigate(DOCUMENTS_PATH)
  // key: a kind change starts a fresh form (its fields differ).
  return (
    <DocumentForm
      key={kind}
      kind={kind}
      title={t('stock.doc.newTitle')}
      onBack={onBack}
      onKindChange={onKindChange}
      onDone={onDone}
      onCancel={onCancel}
    />
  )
}

export function DocumentsWorkspace({ mode }: { mode: WorkspaceMode }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const { id } = useParams()
  const navigate = useNavigate()
  const { can } = useAccess()
  const back = () => navigate(DOCUMENTS_PATH)
  /** REQ-949: the inspection lands on the read-only view of the document it saved, as the standard form does. */
  const onInspectionDone = (saved: StockDocument) => navigate(`${DOCUMENTS_PATH}/${encodeURIComponent(saved.id)}`)
  const docState = mode === 'create' ? 'new' : mode === 'view' ? 'existing' : 'none'
  // T-3454: the kind of the create route comes from the query (`?kind=`); the inspection has its own route and
  // its own atom (`StockInspect`), the standard kinds the atom of the document route (`StockPost`).
  const [search] = useSearchParams()
  const rawKind = search.get('kind') ?? ''
  const createKind: DocKind = creatableKinds(can).includes(rawKind as DocKind) ? (rawKind as DocKind) : 'receipt'
  const canCreate = can(STOCK_POST)
  // REQ-949 (BP-STOCK-46): the inspection has its own form and its own atom (`StockInspect`). It is not one
  // of the kinds the standard form creates, so it is read from the query on its own and never mixed into them.
  const inspectionKind = rawKind === 'inspection'
  const canInspect = can(STOCK_INSPECT)
  // REQ-949: the items of the create menu. The standard kinds keep their own gate (StockPost, `creatableKinds`);
  // the inspection is offered to a holder of its own atom and to nobody else.
  const newItems = [
    ...creatableKinds(can).map((k) => ({
      id: k,
      label: t(`stock.doc.kind.${k}`),
      onSelect: () => navigate(`${DOCUMENTS_PATH}/new?kind=${k}`),
    })),
    ...(canInspect
      ? [{ id: 'inspection', label: t('stock.doc.kind.inspection'), onSelect: () => navigate(`${DOCUMENTS_PATH}/new?kind=inspection`) }]
      : []),
  ]
  const store = useLayoutPrefs()
  const lm = useLayoutMessages()
  return (
    <>
      <PageHeader
        eyebrow={t('stock.eyebrow')}
        title={t('stock.doc.title')}
        lede={t('stock.doc.lede')}
        actions={
          <>
          <StockHelpLink topic="documents" />
          <Button variant="ghost" onClick={() => store.resetScreen(DOCUMENTS_LAYOUT_SCREEN)} data-testid="reset-layout">
            {lm.resetLayout}
          </Button>
          {newItems.length > 0 && (
            <NewMenu
              label={t('stock.doc.new')}
              data-testid="document-new"
              items={newItems}
            />
          )}
          </>
        }
      />
      <ProcessBindingStrip keyPrefix="stock_" />
      <DocLayout screen={DOCUMENTS_LAYOUT_SCREEN} detailOpen={mode !== 'list'} docState={docState} docKey={`${mode}:${id ?? ''}`} data-testid="document-workspace">
        <DocumentList selectedId={mode === 'view' ? id : undefined} />
        {mode === 'list' && <DocBlank title={t('stock.doc.blank.title')} text={t('stock.doc.blank.text')} />}
        {mode === 'view' && id && <DocumentView key={id} id={id} onBack={back} />}
        {mode === 'create' && (inspectionKind
          ? (canInspect
            ? <InspectionForm onDone={onInspectionDone} onCancel={back} onBack={back} />
            : <section className="lf-card lf-doc__blank"><PermissionDenied /></section>)
          : (canCreate ? <DocumentCreate kind={createKind} onBack={back} /> : <section className="lf-card lf-doc__blank"><PermissionDenied /></section>))}
      </DocLayout>
    </>
  )
}
