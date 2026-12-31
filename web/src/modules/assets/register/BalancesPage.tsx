/** BalancesPage — T-1334 / C14. Current balances of the assets register: the five slot filters and the org-unit
 *  subtree, names instead of ids, quantity text as the route answers it, Load more, and a history panel beside the
 *  list. Reads the latest basis only (no basis / cutoff_seq key). The scoped read is the server's: the screen shows
 *  `coverage` when the answer holds the reader's own units only, and never a total. */
import { useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { useInfiniteQuery } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { FilterBar } from '@/components/ui/FilterBar'
import { PageHeader } from '@/components/ui/PageHeader'
import { AssetsHelpLink } from '@/modules/assets/help/AssetsHelpLink'
import { Button } from '@/components/ui/Button'
import { RefPicker, type RefPickerDisplay } from '@/components/ui/RefPicker'
import { DateField } from '@/components/ui/DateField'
import { formatLocalInput } from '@/i18n/format'
import { saveBlob } from '@/lib/saveBlob'
import { Banner } from '@/components/ui/Banner'
import { ListDetail } from '@/components/ui/listDetail'
import { EmptyState } from '@/components/ui/EmptyState'
import { useColResize } from '@/components/ui/layout/ColumnResize'
import { isWideHost } from '@/components/ui/layout/isWideHost'
import { isUuid } from '@/lib/references/referenceLabel'
import { formatQuantity } from '@/lib/formatQuantity'
import { AssetsIntlProvider } from '../AssetsIntlProvider'
import { assetsQueryKeys } from '../assetsQueryKeys'
import { useNames } from '../assetsNames'
import { usePickerOptions, anyPickerTruncated, refOptions, refText, type PickerOption } from '../assetsPickers'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { MAX_ROWS } from '@/lib/entities/fetchAllRecords'
import { LoadMore, RegisterError } from './RegisterShell'
import { assetRegisterApi, type AssetBalanceRow, type AssetBalancesBody } from './assetRegister.api'
import { BalanceHistoryPanel } from './BalanceHistoryPanel'
import { EMPTY_BALANCE_FILTERS, balanceNameIds, balanceParams, balanceQuery, todayIso, type BalanceFilters } from './registerModel'

const ACTIVE_ONLY: never[] = []
const LAYOUT_SCREEN = 'assets.balances'

/** Default widths (percent, the last column is the flexible one) and smallest widths (px) of the list columns. */
const LIST_COLS = [
  { id: 'asset', w: 28, min: 140 },
  { id: 'org_unit', w: 17, min: 150 },
  { id: 'location', w: 17, min: 130 },
  { id: 'responsible', w: 16, min: 150 },
  { id: 'user', w: 14, min: 150 },
  { id: 'quantity', w: 0, min: 120 },
]

const rowId = (r: AssetBalanceRow) => `${r.asset}|${r.org_unit}|${r.location ?? ''}|${r.material_responsible}|${r.actual_user ?? ''}`

const FILTER_LABEL: Record<keyof BalanceFilters, string> = {
  asset: 'assets.reg.filter.asset',
  org_unit: 'assets.reg.filter.orgUnit',
  location: 'assets.reg.filter.location',
  material_responsible: 'assets.reg.filter.responsible',
  actual_user: 'assets.reg.filter.user',
  scope_subtree: 'assets.reg.filter.subtree',
}

function BalancesInner({ initialSelectedId = null, initialFilters, initialAsOf = '' }: { initialSelectedId?: string | null; initialFilters?: Partial<BalanceFilters>; initialAsOf?: string }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const [filters, setFilters] = useState<BalanceFilters>({ ...EMPTY_BALANCE_FILTERS, ...initialFilters })
  const [selected, setSelected] = useState<string | null>(initialSelectedId)
  const [asOf, setAsOf] = useState(initialAsOf)
  const [exporting, setExporting] = useState(false)
  const [exportFailed, setExportFailed] = useState(false)
  const set = (key: keyof BalanceFilters) => (value: string) => {
    setSelected(null)
    setFilters((f) => ({ ...f, [key]: value }))
  }

  const assets = usePickerOptions('assets_card', ACTIVE_ONLY)
  const locations = usePickerOptions('location_node', ACTIVE_ONLY)
  const units = usePickerOptions('org_unit', ACTIVE_ONLY)
  const people = usePickerOptions('org_employee', ACTIVE_ONLY)

  const params = balanceQuery(filters, asOf)
  const filterParams = balanceParams(filters)
  const query = useInfiniteQuery({
    queryKey: assetsQueryKeys.balances(tenantId, JSON.stringify(params)),
    queryFn: ({ pageParam }) => assetRegisterApi.balances({ ...params, ...(pageParam ? { cursor: pageParam } : {}) }),
    initialPageParam: '' as string,
    getNextPageParam: (last: AssetBalancesBody, _all, lastParam) =>
      last.next_cursor && last.next_cursor !== lastParam ? last.next_cursor : undefined,
    retry: false,
  })

  const pages = query.data?.pages ?? []
  const rows = pages.flatMap((p) => p.rows)
  const name = useNames(pages.map((p) => balanceNameIds(p.rows)))
  const ledgerSeq = pages[0]?.ledger_seq
  const visibleOnly = pages[0]?.coverage === 'visible_only' && params['scope_subtree'] !== undefined

  const dash = t('assets.common.dash')
  const columns: DataTableColumn<AssetBalanceRow>[] = [
    { key: 'asset', label: t('assets.reg.col.asset'), render: (r) => name('assets_card', r.asset) },
    { key: 'org_unit', label: t('assets.reg.col.orgUnit'), render: (r) => name('org_unit', r.org_unit) },
    { key: 'location', label: t('assets.reg.col.location'), render: (r) => name('location_node', r.location) || dash },
    { key: 'responsible', label: t('assets.reg.col.responsible'), render: (r) => name('org_employee', r.material_responsible) },
    { key: 'user', label: t('assets.reg.col.user'), render: (r) => name('org_employee', r.actual_user) || dash },
    { key: 'quantity', label: t('assets.reg.col.quantity'), render: (r) => formatQuantity(r.quantity, intl.locale), align: 'end', mono: true },
  ]
  // The six filters that hold a record (REQ-970): the asset and the department are CODE - Name (their codes are
  // what people type), the place and the persons the name first. 'All' is the empty choice of the list.
  const recordFilters: { key: keyof BalanceFilters; options: PickerOption[]; display: RefPickerDisplay }[] = [
    { key: 'asset', options: assets, display: 'codeName' },
    { key: 'org_unit', options: units, display: 'codeName' },
    { key: 'location', options: locations, display: 'name' },
    { key: 'material_responsible', options: people, display: 'name' },
    { key: 'actual_user', options: people, display: 'name' },
    { key: 'scope_subtree', options: units, display: 'codeName' },
  ]
  const allChoice = { value: '', name: t('assets.reg.all') }
  const chipText = (key: keyof BalanceFilters, value: string) => {
    const filter = recordFilters.find((f) => f.key === key)
    const option = filter?.options.find((o) => o.value === value)
    return filter && option ? refText(option, filter.display) : isUuid(value) ? dash : value
  }
  const chips: { id: string; label: string }[] = (Object.keys(filterParams) as (keyof BalanceFilters)[]).map((k) => ({
    id: k,
    label: `${t(FILTER_LABEL[k])}: ${chipText(k, filterParams[k]!)}`,
  }))
  if (params['as_of_date']) chips.push({ id: 'as_of_date', label: `${t('assets.filter.asOf')}: ${formatLocalInput(params['as_of_date'], 'date', intl.locale)}` })
  const onExport = async () => {
    setExporting(true)
    setExportFailed(false)
    try {
      const { blob } = await assetRegisterApi.balancesXlsx(params)
      saveBlob(blob, 'asset-balances.xlsx')
    } catch {
      setExportFailed(true)
    } finally {
      setExporting(false)
    }
  }
  const first = pages[0]
  const selectedRow = selected === null ? null : (rows.find((r) => rowId(r) === selected) ?? null)

  const tableRef = useRef<HTMLTableElement>(null)
  useColResize(tableRef, {
    id: 'list',
    screen: LAYOUT_SCREEN,
    cols: LIST_COLS,
    minTable: true,
    enabled: () => isWideHost(tableRef.current),
  })

  const listBody = (
    <DataTable
      columns={columns}
      data={rows}
      isLoading={query.isPending}
      getRowId={rowId}
      onRowClick={(r) => setSelected(rowId(r))}
      selectedId={selected}
      emptyMessage={t('assets.balances.empty')}
      emptyText={t('assets.balances.emptyText')}
      labels={{ loading: t('assets.reg.loading'), retry: t('assets.reg.retry') }}
      tableRef={tableRef}
    />
  )
  const listFooter = <LoadMore visible={query.hasNextPage} loading={query.isFetchingNextPage} onClick={() => void query.fetchNextPage()} />
  const detail = selectedRow ? (
    <BalanceHistoryPanel row={selectedRow} onClose={() => setSelected(null)} name={name} />
  ) : null
  const empty = <EmptyState title={t('assets.balances.pickRow')} text={t('assets.balances.pickRowText')} data-testid="balances-pick-row" />

  return (
    <>
      {anyPickerTruncated(assets, locations, units, people) && <TruncatedNotice messageId="assets.pickers.truncated" count={MAX_ROWS} />}
      <PageHeader eyebrow={t('assets.reg.eyebrow')} title={t('assets.balances.title')} lede={t('assets.balances.lede')} actions={
          <>
            <AssetsHelpLink topic="balances" />
            <Button variant="secondary" loading={exporting} disabled={query.isPending || query.isError} onClick={() => void onExport()}>
              {t('assets.balances.export')}
            </Button>
          </>
        }
      />
      {exportFailed && <Banner tone="danger">{t('assets.balances.exportFailed')}</Banner>}
      {query.hasNextPage && <p className="caption">{t('assets.balances.exportHint')}</p>}
      <FilterBar
        activeChips={chips}
        onRemoveChip={(id) => (id === 'as_of_date' ? setAsOf('') : set(id as keyof BalanceFilters)(''))}
        onClear={() => {
          setSelected(null)
          setFilters(EMPTY_BALANCE_FILTERS)
          setAsOf('')
        }}
        labels={{ clear: t('assets.common.clear'), remove: t('assets.common.remove') }}
      >
        {recordFilters.map((f) => (
          <RefPicker
            key={f.key}
            data-testid={`asset-balance-${f.key}`}
            label={t(FILTER_LABEL[f.key])}
            value={filters[f.key]}
            onChange={(v) => set(f.key)(v ?? '')}
            options={[allChoice, ...refOptions(f.options)]}
            display={f.display}
          />
        ))}
        <DateField
          label={t('assets.filter.asOf')}
          error={asOf !== '' && asOf > todayIso() ? t('assets.filter.asOfFuture') : undefined}
          value={asOf}
          onChange={(v) => {
            setSelected(null)
            setAsOf(v)
          }}
        />
      </FilterBar>
      {first?.as_of_date ? (
        <p className="caption" data-testid="as-of-read">
          {intl.formatMessage(
            { id: 'assets.balances.asOfRead' },
            { date: formatLocalInput(first.as_of_date, 'date', intl.locale), zone: first.timezone ?? '', seq: first.cutoff_seq ?? ledgerSeq ?? '' },
          )}
        </p>
      ) : (
        ledgerSeq != null && (
          <p className="caption" data-testid="ledger-seq">
            {intl.formatMessage({ id: 'assets.balances.readAt' }, { seq: ledgerSeq })}
          </p>
        )
      )}
      {visibleOnly && (
        <Banner tone="info">
          {t('assets.balances.coverageVisibleOnly')}
        </Banner>
      )}
      {query.isError && <RegisterError error={query.error} onRetry={() => void query.refetch()} />}
      {/* stays mounted on a load error (hidden) so the splitter keeps its container */}
      <div hidden={query.isError}>
        <ListDetail
          screen={LAYOUT_SCREEN}
          listLabel={t('assets.balances.listPane')}
          listMin={320}
          listDefault={60}
          list={listBody}
          listFooter={listFooter}
          detail={detail ?? <></>}
          empty={empty}
          detailOpen={selectedRow != null}
          onClose={() => setSelected(null)}
        />
      </div>
    </>
  )
}

/** `initialSelectedId`: opens the history panel of one row at first render; `initialFilters`: starts with filters set
 *  and the as-of day (the screen harness uses them). */
export default function BalancesPage({ initialSelectedId, initialFilters, initialAsOf }: { initialSelectedId?: string; initialFilters?: Partial<BalanceFilters>; initialAsOf?: string } = {}) {
  return (
    <AssetsIntlProvider>
      <BalancesInner initialSelectedId={initialSelectedId ?? null} initialFilters={initialFilters} initialAsOf={initialAsOf} />
    </AssetsIntlProvider>
  )
}
