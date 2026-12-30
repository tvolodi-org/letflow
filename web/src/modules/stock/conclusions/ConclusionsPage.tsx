/** ConclusionsPage — BP-STOCK-57 slices S4 and S5 (design `docs/bp/stock/conclusions.md` section 5): the register of import
 *  and export conclusions. One `ListDetail`; the address follows the selection (`new` is the form of a new draft). The panel
 *  is the form (new, draft) or the read view with Details, Items and History; see `ConclusionPanel`. No print (owner D-285).
 *  Loading and errors: DataTable skeleton and RegisterError for the list, QueryStateBoundary and RegisterError for the panel. */
import { Fragment, useState } from 'react'
import { useIntl } from 'react-intl'
import { useLocation, useNavigate, useParams } from 'react-router-dom'
import { keepPreviousData, useQuery } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access'
import { Button } from '@/components/ui/Button'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { formatDateText } from '@/components/ui/dateTimeModel'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { EmptyState } from '@/components/ui/EmptyState'
import { Field } from '@/components/ui/Field'
import { PageHeader } from '@/components/ui/PageHeader'
import { FilterBar } from '@/components/ui/FilterBar'
import { usePhoneLayout } from '@/components/ui/layout/usePhoneLayout'
import { PaginationControls } from '@/components/ui/PaginationControls'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { RefPicker } from '@/components/ui/RefPicker'
import { StatusPill, type StatusTone } from '@/components/ui/StatusPill'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { DetailTabs, ListDetail } from '@/components/ui/listDetail'
import { useDebounce } from '@/hooks/useDebounce'
import { formatDate } from '@/i18n/format'
import { MAX_ROWS } from '@/lib/entities/fetchAllRecords'
import { StockIntlProvider } from '../StockIntlProvider'
import { StockHelpLink } from '../help/StockHelpLink'
import { RegisterError } from '../register/RegisterShell'
import { anyPickerTruncated, refOptions, usePickerOptions } from '../register/stockPickers'
import { stockQueryKeys } from '../register/stockQueryKeys'
import { STOCK_POST, STOCK_REVERSE } from '../stockPermissions'
import { ConclusionActions, ConclusionForm, ConclusionHistory } from './ConclusionPanel'
import { ConclusionAttachmentsPanel } from './ConclusionAttachmentsPanel'
import { conclusionsApi, PAGE_SIZE, type ConclusionDraft, type ConclusionHeader, type ConclusionQuery, type ConclusionRow } from './conclusions.api'

type HarnessProps = { initialSearch?: string; initialTab?: string; autoSelect?: boolean; initialDialog?: string; initialEditing?: boolean }
const LIST = '/admin/stock/conclusions'
const NO_FILTERS = { kind: '', state: '', validity: '', item: '' }
const TONES: Record<string, StatusTone> = {
  draft: 'neutral',
  registered: 'info',
  cancelled: 'danger',
  not_yet_valid: 'neutral',
  valid: 'success',
  ending: 'warning',
  expired: 'danger',
}

function ConclusionsInner({ initialSearch = '', initialTab = 'details', autoSelect = true, initialDialog, initialEditing = false }: HarnessProps) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id: `stock.concl.${id}` }, values)
  const day = (iso: string) => formatDateText(iso, intl.locale)
  const navigate = useNavigate()
  const { id: selectedId } = useParams()
  const location = useLocation()
  const access = useAccess()
  const canPost = access.can(STOCK_POST)
  // the id whose note and issuing organization are being edited
  const [editing, setEditing] = useState<string | null>(initialEditing ? (selectedId ?? null) : null)
  const tenantId = useAuth().session?.tenant_id ?? ''
  const [filters, setFilters] = useState(NO_FILTERS)
  const [search, setSearch] = useState(initialSearch)
  const [sort, setSort] = useState('valid_to')
  const [dir, setDir] = useState('asc')
  const [page, setPage] = useState(1)
  // a tab belongs to one record: another record, a copy or a new draft opens on Details
  const [tab, setTab] = useState(initialTab)
  const [tabFor, setTabFor] = useState(selectedId)
  if (tabFor !== selectedId) {
    setTabFor(selectedId)
    setTab('details')
  }
  const [formTakesEscape, setFormTakesEscape] = useState(false)
  const [dialogTakesEscape, setDialogTakesEscape] = useState(false)
  const applied = useDebounce(search.trim(), 300)
  // T-5428 (rule 29b): on a phone the page header gives way to the row of the open record or form.
  const phone = usePhoneLayout()
  const query: ConclusionQuery = { ...filters, search: applied, sort, dir }

  // a page number belongs to one set of filters: any other set starts at its first page
  const queryKey = JSON.stringify(query)
  const [pageFor, setPageFor] = useState(queryKey)
  if (pageFor !== queryKey) {
    setPageFor(queryKey)
    setPage(1)
  }

  const list = useQuery({
    queryKey: stockQueryKeys.conclusions(tenantId, `${queryKey}:${page}`),
    queryFn: () => conclusionsApi.list(query, page),
    placeholderData: keepPreviousData,
    retry: false,
  })
  const view = useQuery({
    queryKey: stockQueryKeys.conclusion(tenantId, selectedId ?? ''),
    queryFn: () => conclusionsApi.get(selectedId ?? ''),
    enabled: selectedId !== undefined && selectedId !== 'new',
    retry: false,
  })
  const items = usePickerOptions('catalog_item')
  const rows = list.data?.rows ?? []
  const total = list.data?.total ?? 0
  const filtered = applied !== '' || JSON.stringify(filters) !== JSON.stringify(NO_FILTERS)
  // T-5428: the number of the active filters (the sort is not a filter) - it stands in the button of the phone.
  const activeFilterCount = Object.values(filters).filter((value) => value !== '').length
  const clear = () => {
    setFilters(NO_FILTERS)
    setSearch('')
  }
  const open = (id: string, replace = false) => navigate(`${LIST}/${encodeURIComponent(id)}`, { replace })
  const openOrClose = (id: string | null) => (id === null ? navigate(LIST) : open(id))

  const pills = (c: ConclusionHeader) => (
    <span className="lf-btn-row">
      <StatusPill tone={TONES[c.state] ?? 'neutral'}>{t(`state.${c.state}`)}</StatusPill>
      {c.validity && (
        <StatusPill tone={TONES[c.validity] ?? 'neutral'} glyph={c.validity === 'valid' ? 'dot' : 'triangle'}>
          {t(`validity.${c.validity}`)}
        </StatusPill>
      )}
    </span>
  )
  const columns: DataTableColumn<ConclusionRow>[] = [
    { key: 'name', label: t('col.name'), render: (r) => r.name },
    { key: 'kind', label: t('col.kind'), render: (r) => t(`kind.${r.kind}`) },
    { key: 'tnved', label: t('col.tnved'), mono: true, render: (r) => r.tnved_code },
    { key: 'from', label: t('col.from'), mono: true, render: (r) => day(r.valid_from) },
    { key: 'to', label: t('col.to'), mono: true, render: (r) => day(r.valid_to) },
    { key: 'state', label: t('col.state'), render: pills },
    { key: 'items', label: t('col.items'), mono: true, align: 'end', render: (r) => String(r.item_count) },
  ]

  const select = (key: keyof typeof NO_FILTERS, label: string, values: string[], words: string, all = t('all')) => (
    <Select
      name={`conclusions-filter-${key}`}
      label={label}
      width={key === 'state' ? 'm' : 's'}
      value={filters[key]}
      onChange={(value) => setFilters({ ...filters, [key]: value })}
      options={[{ value: '', label: all }, ...values.map((value) => ({ value, label: value === 'all' ? t('all') : t(`${words}.${value}`) }))]}
    />
  )

  const c = view.data
  let detail: React.ReactNode = null
  if (selectedId === 'new') {
    detail = canPost ? (
      <>
        <DetailHeader title={t('new')} />
        <ConclusionForm key={location.key} copy={(location.state as { copy?: ConclusionDraft } | null)?.copy} items={items} onOpen={openOrClose} onEscapeTaken={setFormTakesEscape} />
      </>
    ) : null
  } else if (selectedId !== undefined && view.isError) {
    detail = <RegisterError error={view.error} onRetry={() => void view.refetch()} back={{ to: '/admin/stock/conclusions', label: intl.formatMessage({ id: 'stock.doc.back' }) }} />
  } else if (selectedId !== undefined && view.isPending) {
    detail = <QueryStateBoundary state="loading">{null}</QueryStateBoundary>
  } else if (selectedId !== undefined && c) {
    const facts: [string, React.ReactNode][] = [
      ['col.number', c.number],
      ['col.date', day(c.conclusion_date)],
      ['col.kind', t(`kind.${c.kind}`)],
      ['col.tnved', c.tnved_code],
      ['col.from', day(c.valid_from)],
      ['col.to', day(c.valid_to)],
      ['field.issuedBy', c.issued_by],
      ['field.note', c.note],
      ['field.cancelReason', c.cancel_reason && [c.cancel_reason, c.cancelled_at && formatDate(c.cancelled_at, undefined, intl.locale)].filter(Boolean).join(' · ')],
    ]
    detail = (
      <>
        <DetailHeader
          title={c.name}
          status={pills(c)}
          actions={
            c.state === 'draft' ? undefined : (
              <ConclusionActions
                key={c.id}
                conclusion={c}
                canPost={canPost}
                canReverse={access.can(STOCK_REVERSE)}
                initialDialog={initialDialog}
                onEscapeTaken={setDialogTakesEscape}
                onEdit={() => {
                  setTab('details')
                  setEditing(c.id)
                }}
                onCopy={(copy) => navigate(`${LIST}/new`, { state: { copy } })}
              />
            )
          }
        />
        <DetailTabs
          aria-label={t('tabs')}
          selected={tab}
          onChange={setTab}
          tabs={[
            {
              id: 'details',
              label: t('tab.details'),
              panel: canPost && (c.state === 'draft' || (c.state === 'registered' && editing === c.id)) ? (
                <ConclusionForm key={`${c.id}:${c.state}`} conclusion={c} items={items} onOpen={openOrClose} initialDialog={initialDialog} onEscapeTaken={setFormTakesEscape} onDone={c.state === 'registered' ? () => setEditing(null) : undefined} />
              ) : (
                <dl className="lf-dl">
                  {facts.filter(([, value]) => value).map(([label, value]) => (
                    <Fragment key={label}>
                      <dt>{t(label)}</dt>
                      <dd>{value}</dd>
                    </Fragment>
                  ))}
                </dl>
              ),
            },
            {
              id: 'items',
              label: t('tab.items'),
              count: c.items.length,
              panel: (
                <DataTable
                  data={c.items}
                  getRowId={(i) => i.id}
                  emptyMessage={t('items.empty')}
                  columns={[
                    { key: 'code', label: t('item.code'), mono: true, render: (i) => i.code ?? '—' },
                    {
                      key: 'name',
                      label: t('item.name'),
                      render: (i) => (
                        <>
                          {i.name ?? '—'} {!i.active && <StatusPill tone="neutral">{t('item.inactive')}</StatusPill>}
                        </>
                      ),
                    },
                    { key: 'unit', label: t('item.unit'), render: (i) => i.unit ?? '—' },
                  ]}
                />
              ),
            },
            { id: 'history', label: t('tab.history'), panel: <ConclusionHistory conclusion={c} /> },
            {
              id: 'documents',
              label: t('tab.documents'),
              // BP-STOCK-59 / X4 slice X2: the files kept with the conclusion (the scan of the paper
              // the authority gave and its annexes). The panel is always mounted, so the list is read
              // once when the conclusion is opened.
              panel: <ConclusionAttachmentsPanel conclusionId={c.id} />,
            },
          ]}
        />
      </>
    )
  }

  return (
    <>
      {anyPickerTruncated(items) && <TruncatedNotice messageId="stock.pickers.truncated" count={MAX_ROWS} />}
      {!(phone && selectedId !== undefined) && (
        <PageHeader
          eyebrow={t('eyebrow')}
          title={t('title')}
          lede={t('lede')}
          primary={canPost ? <Button variant="primary" onClick={() => open('new')}>{t('new')}</Button> : undefined}
          more={<StockHelpLink topic="conclusions" />}
        />
      )}
      {/* T-5428: the filters of this screen stand in the shared FilterBar: on a phone the search stays and
          the rest of the filters stands behind one button "Filters (2)". */}
      <FilterBar
        testId="conclusions-filters"
        className="lf-concl__filters"
        search={
          <Field label={t('search')} hint={t('searchHint')} width="m">
            <input type="search" value={search} maxLength={100} onChange={(e) => setSearch(e.target.value)} />
          </Field>
        }
        onClear={clear}
        activeCount={activeFilterCount}
        labels={{ clear: t('clear') }}
      >
        {select('kind', t('col.kind'), ['import', 'export'], 'kind')}
        {select('state', t('col.state'), ['draft', 'registered', 'cancelled', 'all'], 'state', t('filter.state.default'))}
        {select('validity', t('filter.validity'), ['valid', 'ending', 'expired', 'not_yet_valid'], 'validity')}
        <RefPicker
          name="conclusions-filter-item"
          label={t('filter.item')}
          width="m"
          value={filters.item}
          onChange={(item) => setFilters({ ...filters, item: item ?? '' })}
          options={[{ value: '', name: t('all') }, ...refOptions(items)]}
          display="codeName"
          data-testid="stock-picker-conclusion-filter-item"
        />
        <Select
          name="conclusions-sort"
          label={t('sort')}
          width="m"
          value={sort}
          onChange={setSort}
          options={['valid_to', 'number', 'conclusion_date', 'kind'].map((value) => ({ value, label: t(`sort.${value}`) }))}
        />
        <Select
          name="conclusions-dir"
          label={t('dir')}
          width="m"
          value={dir}
          onChange={setDir}
          options={['asc', 'desc'].map((value) => ({ value, label: t(`dir.${value}`) }))}
        />
      </FilterBar>
      {list.data && <p className="caption lf-concl__count" data-testid="conclusions-count">{t('count', { count: total })}</p>}
      {list.isError && <RegisterError error={list.error} onRetry={() => void list.refetch()} />}
      <div hidden={list.isError}>
        <ListDetail
          screen="stock.conclusions"
          listLabel={t('listPane')}
          listMin={320}
          listDefault={60}
          defaultSelectId={autoSelect ? (rows[0]?.id ?? null) : null}
          onDefaultSelect={(id) => open(id, true)}
          list={
            <DataTable
              columns={columns}
              data={rows}
              isLoading={list.isPending}
              getRowId={(r) => r.id}
              onRowClick={(r) => open(r.id)}
              rowProps={(r) => ({ 'data-testid': `conclusion-row-${r.number}` })}
              selectedId={selectedId ?? null}
              emptyMessage={t(filtered ? 'empty.filtered.title' : 'empty.title')}
              emptyText={t(filtered ? 'empty.filtered.text' : 'empty.text')}
              emptyAction={filtered ? <Button variant="secondary" onClick={clear} data-testid="conclusions-empty-clear">{t('clear')}</Button> : canPost ? <Button variant="primary" onClick={() => open('new')}>{t('new')}</Button> : undefined}
              labels={{ loading: intl.formatMessage({ id: 'stock.common.loading' }), retry: intl.formatMessage({ id: 'stock.common.retry' }) }}
            />
          }
          listFooter={
            total > PAGE_SIZE ? (
              <PaginationControls
                page={page}
                pageSize={PAGE_SIZE}
                totalItems={total}
                onPageChange={setPage}
                labels={{ showing: t('pager.showing'), of: t('pager.of'), previous: t('pager.previous'), next: t('pager.next'), page: '', itemsPerPage: '', pages: t('listPane') }}
              />
            ) : undefined
          }
          detail={detail ?? <></>}
          empty={<EmptyState title={t('pick')} text={t('pickText')} />}
          detailOpen={detail !== null}
          onClose={() => navigate(LIST)}
          escapeCloses={!formTakesEscape && !dialogTakesEscape}
        />
      </div>
    </>
  )
}

/** Screen harness: a searched list, the Items tab, or a list with no row chosen (the harness cannot follow a navigation). */
export function ConclusionsPageHarness(props: HarnessProps) {
  return (
    <StockIntlProvider>
      <ConclusionsInner {...props} />
    </StockIntlProvider>
  )
}

export default function ConclusionsPage() {
  return (
    <StockIntlProvider>
      <ConclusionsInner />
    </StockIntlProvider>
  )
}
