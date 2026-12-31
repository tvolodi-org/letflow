/** ItemsPage — T-1402. The Items (catalog) screen on the lf-registry layout: a compact list on the left (code, title,
 *  unit, tracking, status; search, tracking filter, Show retired, sort, pager), the record on the right (Overview,
 *  Related, History). Under 900 px the selected record replaces the list (ListDetail back button; Escape closes the record unless the codes dialog is open). The selected item lives in
 *  the URL (`?item=<record id>`), so Back and a reload keep it.
 *
 *  The pieces are the shared ones of the design system: the FilterBar (search, tracking filter, Show retired, the
 *  removable chip of the active filter), the DataTable (the rows, the sort, the loading / empty / error states) and
 *  the PaginationControls (the pager of the list). The class `lf-table--wraphead` lets a header that is longer than
 *  its column wrap instead of being cut.
 *
 *  Read only: no write route exists for catalog_item (the generic entity routes answer 403 entity_type_managed and
 *  a new route needs a module manifest change), so the details head shows a view-only line and no Edit / Retire
 *  button. Wiring an edit form waits for the backend routes. */
import { useCallback, useMemo, useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { Link, useSearchParams } from 'react-router-dom'
import { P, useAccess } from '@/auth/access'
import { PageHeader } from '@/components/ui/PageHeader'
import { StatusPill } from '@/components/ui/StatusPill'
import { Select } from '@/components/ui/Select'
import { ResetLayoutButton } from '@/components/ui/layout/ResetLayoutButton'
import { useColResize } from '@/components/ui/layout/ColumnResize'
import { ListDetail } from '@/components/ui/listDetail'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { Field } from '@/components/ui/Field'
import { FilterBar } from '@/components/ui/FilterBar'
import { PaginationControls } from '@/components/ui/PaginationControls'
import { useToast } from '@/hooks/useToast'
import { useReferenceLabels } from '@/lib/references'
import { DELETED_FALSE } from '../catalogItems.api'
import { CatalogItemsIntlProvider } from '../CatalogItemsIntlProvider'
import { CatalogItemsBoundary, useLotRows } from '../CatalogItemsShell'
import { CATALOG_ITEM } from '../catalogItemsModel'
import { CATALOG_ITEMS_WRITE } from '../catalogItemsPermissions'
import { ItemCreateForm } from './ItemCreateForm'
import { ItemBlank, ItemDetails, ItemDetailsSkeleton, ItemNotFound } from './ItemDetails'
import {
  ITEMS_PAGE_SIZE, TRACKING_POLICIES, filterItems, pageOf, sortItems, toItemRow,
  type ItemRow, type ItemSortKey, type SortDir, type TrackingPolicy,
} from './itemsModel'

const ITEM_PARAM = 'item'
const FILTERS = [DELETED_FALSE]
/** The pickers of the create form read the ACTIVE units and places (REQ-963). */
const ACTIVE_FILTERS = [DELETED_FALSE, { field: 'active', op: 'eq' as const, value: true }]
/** The query parameter that opens the create form (the header button and the form share it). */
const NEW_PARAM = 'new'
/** Layout screen id: splitter and column widths are remembered under it (ui.layout). */
const ITEMS_SCREEN = 'stock.registry.items'
/** The widths of the columns of the list (percent, and the smallest width in px). The last column is the
 *  flexible one: it takes what is left. The list is resizable by drag and remembers the widths per screen.
 *  The unit column is wide enough for its longest label ('Ед. изм.', 'Бірлік'); the header of a column that is
 *  narrower still wraps instead of being cut (the class `lf-table--wraphead` of the table below). */
const COLUMN_WIDTHS = [
  { id: 'code', w: 24, min: 80 },
  { id: 'name', w: 22, min: 100 },
  { id: 'unit', w: 17, min: 80 },
  { id: 'tracking', w: 14, min: 70 },
  { id: 'status', w: 0, min: 90 },
]

interface ItemsProps {
  initialItemId?: string
  initialCodesDialog?: "new" | "pick"
  /** The filters the screen opens with (the screen harness shows the chip and the no-match state). */
  initialSearch?: string
  initialTracking?: TrackingPolicy
}

function ItemsInner({ initialItemId, initialCodesDialog, initialSearch, initialTracking }: ItemsProps) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id: `catalog_items.items.${id}` }, values)
  const { can } = useAccess()
  const [params, setParams] = useSearchParams()
  // `initialItemId` opens one item before the user has picked any (the screen harness); the URL wins afterwards
  const [initial, setInitial] = useState(initialItemId ?? null)
  const selectedId = params.get(ITEM_PARAM) ?? initial
  const mayCreate = can(CATALOG_ITEMS_WRITE)
  const creating = params.get(NEW_PARAM) === '1' && mayCreate
  const toast = useToast()
  const [formDirty, setFormDirty] = useState(false)
  const [askDiscard, setAskDiscard] = useState(false)
  const onDirtyChange = useCallback((d: boolean) => setFormDirty(d), [])

  const [q, setQ] = useState(initialSearch ?? '')
  const [tracking, setTracking] = useState<TrackingPolicy | ''>(initialTracking ?? '')
  const [showRetired, setShowRetired] = useState(false)
  const [sortKey, setSortKey] = useState<ItemSortKey>('code')
  const [sortDir, setSortDir] = useState<SortDir>('asc')
  const [page, setPage] = useState(1)

  const [codesDialogOpen, setCodesDialogOpen] = useState(false)
  // The columns of the list are resizable by drag and remembered per screen (the shared hook of the design system;
  // the handles need a wide host, so the list under 900 px shows the card layout without them).
  const tableRef = useRef<HTMLTableElement>(null)
  useColResize(tableRef, {
    id: 'list',
    screen: ITEMS_SCREEN,
    cols: COLUMN_WIDTHS,
    enabled: () => (tableRef.current?.closest('.lf-reg')?.clientWidth ?? 0) > 900,
  })
  const query = useLotRows(CATALOG_ITEM, 'items', FILTERS, { sortField: 'code' })
  const units = useLotRows('catalog_uom', 'uom-active', ACTIVE_FILTERS, { sortField: 'code', enabled: creating })
  const places = useLotRows('location_node', 'place-active', ACTIVE_FILTERS, { sortField: 'code', enabled: creating })
  const all = useMemo(() => (query.data ?? []).map(toItemRow), [query.data])
  const filtered = useMemo(() => filterItems(all, { q, tracking, showRetired }), [all, q, tracking, showRetired])
  const sorted = useMemo(() => sortItems(filtered, sortKey, sortDir), [filtered, sortKey, sortDir])
  const shown = pageOf(sorted, page)

  const label = useReferenceLabels([{ catalog_uom: shown.rows.map((r) => r.uomId).filter(Boolean) }])

  const reset = <A,>(set: (v: A) => void) => (v: A) => {
    set(v)
    setPage(1)
  }

  function open(id: string | null) {
    setInitial(null)
    const next = new URLSearchParams(params)
    if (id) next.set(ITEM_PARAM, id)
    else next.delete(ITEM_PARAM)
    next.delete(NEW_PARAM)
    setParams(next)
  }

  /** Cancel, the close button, Escape and the back button of the narrow layout: a clean form closes at once,
   *  a form with an unsaved change asks first (the shared ConfirmDialog). */
  function closePane() {
    if (creating && formDirty) setAskDiscard(true)
    else open(null)
  }

  function onCreated(id: string | null, message: string) {
    toast.success(message)
    setFormDirty(false)
    open(id)
  }

  function sortBy(key: string) {
    const k = key as ItemSortKey
    if (k === sortKey) setSortDir((d) => (d === 'asc' ? 'desc' : 'asc'))
    else {
      setSortKey(k)
      setSortDir('asc')
    }
    setPage(1)
  }

  function clearFilters() {
    setQ('')
    setTracking('')
    setPage(1)
  }

  const columns: DataTableColumn<ItemRow>[] = [
    { id: 'code', header: t('col.code'), mono: true, sortable: true, render: (r) => r.code },
    {
      id: 'name',
      header: t('col.title'),
      sortable: true,
      // the title cell is cut with an ellipsis in the narrow pane (the class `lf-reg__title`), so the
      // full name stays in the tooltip of the cell (it was the behaviour of the registry list)
      render: (r) => (
        <span className="lf-reg__title" title={r.name}>
          {r.name}
        </span>
      ),
    },
    { id: 'unit', header: t('col.unit'), mono: true, render: (r) => label('catalog_uom', r.uomId) },
    { id: 'tracking', header: t('col.tracking'), render: (r) => t(`tracking.${r.tracking}`) },
    {
      id: 'status',
      header: t('col.status'),
      sortable: true,
      render: (r) => (
        <StatusPill tone={r.active ? 'success' : 'neutral'} glyph={r.active ? 'dot' : 'ring'}>
          {t(r.active ? 'status.active' : 'status.retired')}
        </StatusPill>
      ),
    },
  ]

  const hasFilter = q.trim() !== '' || tracking !== ''
  const selected = selectedId ? all.find((r) => r.id === selectedId) : undefined
  const detailOpen = selectedId !== null || creating

  const chips = tracking
    ? [{ id: 'tracking', label: `${t('filterTracking')}: ${t(`tracking.${tracking}`)}` }]
    : []

  const toolbar = (
    <FilterBar
      className="lf-toolbar--search-inline"
      search={
        <Field label={t('search')} hideLabel width="m">
          <input autoComplete="off" placeholder={t('search')} value={q} onChange={(e) => reset(setQ)(e.target.value)} data-testid="items-search" />
        </Field>
      }
      activeChips={chips}
      onRemoveChip={(id) => { if (id === 'tracking') reset(setTracking)('') }}
      onClear={clearFilters}
      labels={{ clear: t('clear'), remove: t('removeFilter') }}
    >
      <Select
        label={t('filterTracking')}
        hideLabel
        width="s"
        value={tracking}
        onChange={(v) => reset(setTracking)(v as TrackingPolicy | '')}
        placeholder={`${t('filterTracking')}: ${t('all')}`}
        options={TRACKING_POLICIES.map((p) => ({ value: p, label: t(`tracking.${p}`) }))}
      />
      {/* the control of the toolbar sits in a plain row: the FilterBar renders its own `lf-toolbar__end`
          (the chip and the clear link), and two of them would split the free space of the toolbar */}
      <div className="lf-btn-row">
        <Checkbox label={t('showRetired')} checked={showRetired} onChange={reset(setShowRetired)} data-testid="items-show-retired" />
      </div>
    </FilterBar>
  )

  // T-5124: the empty list says where the items come from and offers the import (only for a person
  // who may load the catalog from a file). A role without the grant keeps the old wording and no link.
  const mayImport = can(P.EntitiesRecordsImportAnyType)
  const emptyAction = hasFilter ? (
    <Button variant="secondary" size="md" onClick={clearFilters} data-testid="items-clear-empty">
      {t('clear')}
    </Button>
  ) : mayImport ? (
    <ItemsImportLink label={t('importAction')} testId="items-empty-import-link" />
  ) : undefined
  const emptyText = hasFilter ? t('noMatch.text') : mayImport ? t('empty.text') : t('noImport.text')

  const list = (
    <DataTable
      columns={columns}
      data={shown.rows}
      tableRef={tableRef}
      getRowId={(r) => r.id}
      selectedId={selectedId}
      rowState={(r) => (r.active ? undefined : 'retired')}
      onRowClick={(r) => open(r.id)}
      density="compact"
      isLoading={query.isPending}
      error={query.isError && !query.data ? `${t('error.title')} ${t('error.text')}` : undefined}
      onRetry={() => void query.refetch()}
      emptyMessage={hasFilter ? t('noMatch.title') : t('empty.title')}
      emptyText={emptyText}
      emptyAction={emptyAction}
      labels={{ loading: t('loading'), retry: t('retry') }}
      sort={{ columnId: sortKey, direction: sortDir }}
      onSortChange={(id) => sortBy(id)}
      tableProps={{ className: 'lf-table--wraphead' }}
    />
  )

  const footer = sorted.length > 0 ? (
    <PaginationControls
      page={shown.page}
      pageSize={ITEMS_PAGE_SIZE}
      totalItems={sorted.length}
      onPageChange={(p) => setPage(p)}
      labels={{
        showing: t('showing'),
        of: t('of'),
        previous: t('prev'),
        next: t('next'),
        page: t('page'),
        itemsPerPage: t('itemsPerPage'),
        pages: t('pages'),
      }}
    />
  ) : undefined

  let details
  if (!detailOpen) details = null
  else if (creating) {
    details = (
      <ItemCreateForm
        units={units.data ?? []}
        places={places.data ?? []}
        onSaved={onCreated}
        onClose={closePane}
        onDirtyChange={onDirtyChange}
      />
    )
  } else if (query.isPending) details = <ItemDetailsSkeleton />
  else if (!selected) details = <ItemNotFound />
  else details = <ItemDetails key={selected.id} item={selected} initialCodesDialog={initialCodesDialog} onCodesDialogChange={setCodesDialogOpen} />

  return (
    <>
    <ConfirmDialog
      open={askDiscard}
      title={t('form.discard.title')}
      body={t('form.discard.body')}
      confirmText={t('form.discard.confirm')}
      cancelText={t('form.discard.keep')}
      confirmVariant="danger"
      onConfirm={() => { setAskDiscard(false); setFormDirty(false); open(null) }}
      onCancel={() => setAskDiscard(false)}
    />
    <ListDetail
      escapeCloses={!codesDialogOpen && !askDiscard}
      screen={ITEMS_SCREEN}
      listLabel={t('listTitle')}
      listHeader={<h2 className="lf-reg__sectitle">{t('listTitle')}</h2>}
      tools={toolbar}
      list={list}
      listFooter={footer}
      detail={details}
      empty={<ItemBlank />}
      detailOpen={detailOpen}
      onClose={closePane}
    />
    </>
  )
}

export default function ItemsPage({ initialItemId, initialCodesDialog, initialSearch, initialTracking }: ItemsProps = {}) {
  const query = useLotRows(CATALOG_ITEM, 'items', FILTERS, { sortField: 'code' })
  return (
    <CatalogItemsIntlProvider>
      <ItemsHeader />
      <CatalogItemsBoundary queries={[query]}>
        <ItemsInner
          initialItemId={initialItemId}
          initialCodesDialog={initialCodesDialog}
          initialSearch={initialSearch}
          initialTracking={initialTracking}
        />
      </CatalogItemsBoundary>
    </CatalogItemsIntlProvider>
  )
}

function ItemsHeader() {
  const intl = useIntl()
  const [params, setParams] = useSearchParams()
  const t = (id: string) => intl.formatMessage({ id: `catalog_items.items.${id}` })
  const { can } = useAccess()
  return (
    <PageHeader
      eyebrow={t('eyebrow')}
      title={t('title')}
      lede={t('lede')}
      actions={
        <>
          {/* T-5124: the way into the import is visible from the header (a link styled like the
              secondary button of the design system). It is drawn only for a person who may load the
              module-managed types from a file (the same grant the import menu item is gated on). */}
          {/* REQ-963: New item opens the create form in the pane. Drawn only for a holder of CatalogItemsWrite. */}
          {can(CATALOG_ITEMS_WRITE) && (
            <Button
              variant="primary"
              size="md"
              onClick={() => {
                const next = new URLSearchParams(params)
                next.delete(ITEM_PARAM)
                next.set(NEW_PARAM, '1')
                setParams(next)
              }}
              data-testid="items-new"
            >
              {t('newItem')}
            </Button>
          )}
          {can(P.EntitiesRecordsImportAnyType) && (
            <ItemsImportLink label={t('importAction')} testId="items-import-link" />
          )}
          <ResetLayoutButton screen={ITEMS_SCREEN} />
        </>
      }
    />
  )
}

/** The link to the generic import, drawn as the secondary button of the design system (a link, so it
 *  navigates to /admin/import the way the other links of the screen do). */
function ItemsImportLink({ label, testId }: { label: string; testId: string }) {
  return (
    <Link to="/admin/import" className="lf-btn lf-btn--secondary" data-testid={testId}>
      {label}
    </Link>
  )
}
