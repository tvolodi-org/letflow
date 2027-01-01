/** LowStockPage — BP-STOCK-56 part 2 (NEW-STK-01b, D-269). The set minimums per (item, place) with the rows below their
 *  minimum marked; a StockPost holder sets, replaces and deletes a minimum in the detail panel. The page query draws its
 *  states itself (DataTable skeleton, RegisterError) instead of a QueryStateBoundary wrapper, as the register screens do.
 *  A 404 (scoped reader) is the "not found" info banner of RegisterError, never a raw error. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { EmptyState } from '@/components/ui/EmptyState'
import { Field } from '@/components/ui/Field'
import { PageHeader } from '@/components/ui/PageHeader'
import { Select } from '@/components/ui/Select'
import { StatusPill } from '@/components/ui/StatusPill'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { ListDetail, useListSelection } from '@/components/ui/listDetail'
import { useToast } from '@/hooks/useToast'
import { MAX_ROWS } from '@/lib/entities/fetchAllRecords'
import { formatQuantity } from '@/lib/formatQuantity'
import { StockIntlProvider } from '../StockIntlProvider'
import { RegisterError } from '../register/RegisterShell'
import { stockQueryKeys } from '../register/stockQueryKeys'
import { formatStockDateTime } from '../register/stockRegisterModel'
import { anyPickerTruncated, usePickerState } from '../register/stockPickers'
import { lowStockApi, type MinimumRow } from './lowStock.api'
import { minimumErrorId, rowLabel, validateMinimum } from './lowStockModel'

type Creating = true

function LowStockInner({ initialSelectedId = null, initialCreating = false }: { initialSelectedId?: string | null; initialCreating?: boolean }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const canPost = useAccess().can('StockPost')
  const toast = useToast()
  const qc = useQueryClient()
  const [belowOnly, setBelowOnly] = useState(true)
  const sel = useListSelection<Creating>(initialSelectedId, initialCreating ? true : null)

  const query = useQuery({
    queryKey: stockQueryKeys.minimums(tenantId, belowOnly),
    queryFn: () => lowStockApi.list(belowOnly),
    retry: false,
  })
  const rows = query.data?.rows ?? []
  const selectedRow = sel.selectedId === null ? null : (rows.find((r) => r.id === sel.selectedId) ?? null)
  const dash = t('stock.common.dash')

  const items = usePickerState('catalog_item', [], canPost)
  const places = usePickerState('location_node', [], canPost)

  // form state: the minimum text of the open row, or the three fields of a new minimum
  const [minText, setMinText] = useState('')
  const [formFor, setFormFor] = useState<string | null>(null)
  const [newItem, setNewItem] = useState('')
  const [newPlace, setNewPlace] = useState('')
  const [fieldError, setFieldError] = useState<string | null>(null)
  const [formError, setFormError] = useState<string | null>(null)
  const [confirmDelete, setConfirmDelete] = useState(false)
  const formKey = sel.creating ? 'new' : (selectedRow?.id ?? null)
  if (formKey !== formFor) {
    setFormFor(formKey)
    setMinText(selectedRow ? formatQuantity(selectedRow.minimum) : '')
    setNewItem('')
    setNewPlace('')
    setFieldError(null)
    setFormError(null)
  }

  const invalidate = () => qc.invalidateQueries({ queryKey: stockQueryKeys.minimumsAll(tenantId) })
  const showError = (err: unknown) => {
    const id = minimumErrorId(err)
    if (id === 'stock.low.err.minimum' || id === 'stock.low.err.field') setFieldError(id)
    else setFormError(id)
  }
  const putMutation = useMutation({
    mutationFn: (body: { sku: string; location: string; minimum: string }) => lowStockApi.put(body),
    onSuccess: async (row, vars) => {
      const created = sel.creating !== null
      setFieldError(null)
      setFormError(null)
      // The PUT answer carries no balance (on_hand, below): when the filter is on and the pair is not known to be below
      // its minimum, the filter is turned off so the saved row stays on screen (checklist 4, 15).
      const stillBelow =
        row.below ?? (selectedRow !== null && selectedRow.below && Number(vars.minimum) > Number(selectedRow.on_hand))
      if (belowOnly && stillBelow !== true) {
        setBelowOnly(false)
        toast.success(t(row.below === false ? 'stock.low.saved.notBelow' : 'stock.low.saved.showAll'))
      } else toast.success(t('stock.low.saved'))
      await invalidate()
      sel.saved(created ? { kind: 'create', id: row.id } : { kind: 'edit' })
      setMinText(vars.minimum)
    },
    onError: showError,
  })
  const deleteMutation = useMutation({
    mutationFn: (id: string) => lowStockApi.remove(id),
    onSuccess: async () => {
      setConfirmDelete(false)
      toast.success(t('stock.low.deleted'))
      await invalidate()
      sel.saved({ kind: 'delete' })
    },
    onError: (err) => {
      setConfirmDelete(false)
      showError(err)
    },
  })

  const onSave = () => {
    setFieldError(null)
    setFormError(null)
    const minimum = validateMinimum(minText)
    if (minimum === null) return setFieldError('stock.low.err.minimum')
    if (sel.creating) {
      if (newItem === '' || newPlace === '') return setFieldError('stock.low.err.required')
      putMutation.mutate({ sku: newItem, location: newPlace, minimum })
    } else if (selectedRow) {
      putMutation.mutate({ sku: selectedRow.sku, location: selectedRow.location, minimum })
    }
  }

  const columns: DataTableColumn<MinimumRow>[] = [
    { key: 'item', label: t('stock.low.col.item'), render: (r) => rowLabel(r.item_code, r.item_name) },
    { key: 'place', label: t('stock.low.col.place'), render: (r) => rowLabel(r.location_code, r.location_name) },
    { key: 'minimum', label: t('stock.low.col.minimum'), render: (r) => formatQuantity(r.minimum), align: 'end', mono: true },
    { key: 'on_hand', label: t('stock.low.col.onHand'), render: (r) => formatQuantity(r.on_hand), align: 'end', mono: true },
    { key: 'shortfall', label: t('stock.low.col.shortfall'), render: (r) => (Number(r.shortfall) > 0 ? formatQuantity(r.shortfall) : dash), align: 'end', mono: true },
    {
      key: 'status',
      label: t('stock.low.col.status'),
      render: (r) =>
        r.below ? (
          <StatusPill tone="warning" glyph="triangle">{t('stock.low.status.below')}</StatusPill>
        ) : (
          <StatusPill tone="success" glyph="dot">{t('stock.low.status.ok')}</StatusPill>
        ),
    },
  ]

  const emptyAction = belowOnly ? (
    <Button variant="secondary" onClick={() => setBelowOnly(false)}>{t('stock.low.empty.below.showAll')}</Button>
  ) : canPost ? (
    <Button variant="primary" onClick={() => sel.startCreate()}>{t('stock.low.new')}</Button>
  ) : undefined

  const listBody = (
    <DataTable
      columns={columns}
      data={rows}
      isLoading={query.isPending}
      getRowId={(r) => r.id}
      onRowClick={(r) => sel.select(r.id)}
      selectedId={sel.selectedId}
      emptyMessage={t(belowOnly ? 'stock.low.empty.below.title' : 'stock.low.empty.none.title')}
      emptyText={t(belowOnly ? 'stock.low.empty.below.text' : 'stock.low.empty.none.text')}
      emptyAction={emptyAction}
      labels={{ loading: t('stock.common.loading'), retry: t('stock.common.retry') }}
    />
  )

  const minimumField = (
    <Field
      label={t('stock.low.field.minimum')}
      hint={t('stock.low.field.minimum.hint')}
      error={fieldError === 'stock.low.err.required' || fieldError === 'stock.low.err.minimum' || fieldError === 'stock.low.err.field' ? t(fieldError) : undefined}
      mono
      width="s"
    >
      <input name="minimum" inputMode="decimal" value={minText} onChange={(e) => setMinText(e.target.value)} />
    </Field>
  )
  const formBanner = formError !== null && <Banner tone="danger">{t(formError)}</Banner>

  let detail: React.ReactNode = null
  if (sel.creating) {
    detail = (
      <>
        <DetailHeader title={t('stock.low.new')} />
        <form className="lf-form" onSubmit={(e) => { e.preventDefault(); onSave() }}>
          {formBanner}
          <Select label={t('stock.low.field.item')} value={newItem} onChange={setNewItem} options={items.options} placeholder={t('stock.low.field.choose')} />
          <Select label={t('stock.low.field.place')} value={newPlace} onChange={setNewPlace} options={places.options} placeholder={t('stock.low.field.choose')} hint={t('stock.low.new.replaceHint')} />
          {minimumField}
          <div className="lf-btn-row">
            <Button variant="primary" type="submit" loading={putMutation.isPending}>{t('stock.low.save')}</Button>
            <Button variant="secondary" onClick={() => sel.close()}>{t('stock.low.cancel')}</Button>
          </div>
        </form>
      </>
    )
  } else if (selectedRow) {
    detail = (
      <>
        <DetailHeader
          title={rowLabel(selectedRow.item_code, selectedRow.item_name)}
          path={rowLabel(selectedRow.location_code, selectedRow.location_name)}
          status={selectedRow.below ? <StatusPill tone="warning" glyph="triangle">{t('stock.low.status.below')}</StatusPill> : <StatusPill tone="success" glyph="dot">{t('stock.low.status.ok')}</StatusPill>}
        />
        <dl className="lf-dl">
          <dt>{t('stock.low.col.onHand')}</dt>
          <dd className="mono">{formatQuantity(selectedRow.on_hand)}</dd>
          <dt>{t('stock.low.col.shortfall')}</dt>
          <dd className="mono">{Number(selectedRow.shortfall) > 0 ? formatQuantity(selectedRow.shortfall) : dash}</dd>
          <dt>{t('stock.low.detail.updatedAt')}</dt>
          <dd className="mono">{formatStockDateTime(selectedRow.updated_at, { locale: intl.locale }) || dash}</dd>
        </dl>
        {canPost ? (
          <form className="lf-form" onSubmit={(e) => { e.preventDefault(); onSave() }}>
            {formBanner}
            {minimumField}
            <div className="lf-btn-row">
              <Button variant="primary" type="submit" loading={putMutation.isPending}>{t('stock.low.save')}</Button>
              <Button variant="danger" onClick={() => setConfirmDelete(true)}>{t('stock.low.delete')}</Button>
            </div>
          </form>
        ) : (
          <p className="mono" data-testid="low-minimum-read">{t('stock.low.field.minimum')}: {formatQuantity(selectedRow.minimum)}</p>
        )}
        <ConfirmDialog
          open={confirmDelete}
          title={t('stock.low.confirmDelete.title')}
          body={t('stock.low.confirmDelete.body')}
          confirmText={t('stock.low.delete')}
          cancelText={t('stock.low.cancel')}
          confirmVariant="danger"
          isLoading={deleteMutation.isPending}
          onConfirm={() => deleteMutation.mutate(selectedRow.id)}
          onCancel={() => setConfirmDelete(false)}
        />
      </>
    )
  }
  const emptyPane = <EmptyState title={t('stock.low.pickRow')} text={t('stock.low.pickRowText')} data-testid="low-pick-row" />
  const cutoff = query.data?.cutoff_seq

  return (
    <>
      {anyPickerTruncated(items.options, places.options) && <TruncatedNotice messageId="stock.pickers.truncated" count={MAX_ROWS} />}
      <PageHeader
        eyebrow={t('stock.low.eyebrow')}
        title={t('stock.low.title')}
        lede={t('stock.low.lede')}
        primary={canPost ? <Button variant="primary" onClick={() => sel.startCreate()}>{t('stock.low.new')}</Button> : null}
      />
      {/* On a phone the switch, the text under it and the list stand 12 px apart (T-5636). */}
      <div className="lf-low-head">
        <Checkbox label={t('stock.low.filter.below')} checked={belowOnly} onChange={(v) => { sel.close(); setBelowOnly(v) }} data-testid="low-below-only" />
        <div>
          {cutoff != null && <p className="caption" data-testid="low-read-at">{t('stock.low.readAt', { seq: cutoff })}</p>}
          {query.data && <p className="caption" data-testid="low-count">{t('stock.low.count', { count: rows.length })}</p>}
        </div>
      </div>
      {query.isError && <RegisterError error={query.error} onRetry={() => void query.refetch()} />}
      <div hidden={query.isError}>
        <ListDetail
          screen="stock.low"
          listLabel={t('stock.low.listPane')}
          listMin={320}
          listDefault={60}
          list={listBody}
          detail={detail ?? <></>}
          empty={emptyPane}
          detailOpen={detail !== null}
          onClose={() => sel.close()}
        />
      </div>
    </>
  )
}

/** `initialSelectedId` / `initialCreating`: open one row or the New minimum panel at first render (screen harness). */
export function LowStockPageHarness(props: { initialSelectedId?: string; initialCreating?: boolean }) {
  return (
    <StockIntlProvider>
      <LowStockInner initialSelectedId={props.initialSelectedId ?? null} initialCreating={props.initialCreating ?? false} />
    </StockIntlProvider>
  )
}

export default function LowStockPage() {
  return (
    <StockIntlProvider>
      <LowStockInner />
    </StockIntlProvider>
  )
}
