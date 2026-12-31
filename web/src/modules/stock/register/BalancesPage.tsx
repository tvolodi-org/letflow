/** BalancesPage — GH 3767 / REQ-724. Current balances of the stock register: five filters, names instead of ids,
 *  quantity text as the route answers it, Load more. Reads the latest basis only (no basis / cutoff_seq key). */
import { useEffect, useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { useNavigate } from 'react-router-dom'
import { useInfiniteQuery } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { FilterBar } from '@/components/ui/FilterBar'
import { PageHeader } from '@/components/ui/PageHeader'
import { StockHelpLink } from '@/modules/stock/help/StockHelpLink'
import { Button } from '@/components/ui/Button'
import { Select } from '@/components/ui/Select'
import { RefPicker, type RefPickerDisplay, type RefPickerOption } from '@/components/ui/RefPicker'
import { Banner } from '@/components/ui/Banner'
import { StockIntlProvider } from '../StockIntlProvider'
import { LoadMore, RegisterError } from './RegisterShell'
import { DateField } from '@/components/ui/DateField'
import { saveBlob } from '@/lib/saveBlob'
import { usePdfDownload } from '@/hooks/usePdfDownload'
import { parseFilename } from '@/lib/parseFilename'
import { getUiLocale } from '@/i18n/uiLocaleStore'
import { printErrorMessageId } from '../documents/documentsModel'
import { OfficialFormMenu } from '../forms/OfficialFormMenu'
import { officialFormLang, type OfficialFormFormat } from '../forms/officialForms'
import { SheetPeriodDialog } from './SheetPeriodDialog'
import { stockApi, type BalanceRow, type BalancesPageBody } from './stock.api'
import { usePickerOptions, anyPickerTruncated, refOptions, refOptionText } from './stockPickers'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { MAX_ROWS } from '@/lib/entities/fetchAllRecords'
import { stockQueryKeys } from './stockQueryKeys'
import { EMPTY_BALANCE_FILTERS, AS_OF_DATE, balanceNameIds, balanceParams, balanceQuery, sheetPeriodDefault, tenantTodayIso, todayIso, type BalanceFilters } from './stockRegisterModel'
import { isUuid } from '@/lib/references/referenceLabel'
import { useNames } from './stockNames'
import { formatLocalInput } from '@/i18n/format'
import { formatQuantity } from '@/lib/formatQuantity'
import { ListDetail } from '@/components/ui/listDetail'
import { EmptyState } from '@/components/ui/EmptyState'
import { useColResize } from '@/components/ui/layout/ColumnResize'
import { isWideHost } from '@/components/ui/layout/isWideHost'
import { BalanceHistoryPanel } from './BalanceHistoryPanel'

const ACTIVE_ONLY: never[] = []

/** Default widths (percent, the last column is the flexible one) and smallest widths (px) of the list columns. */
const LIST_COLS = [
  { id: 'sku', w: 22, min: 120 },
  { id: 'location', w: 17, min: 100 },
  { id: 'org_unit', w: 13, min: 90 },
  { id: 'responsible', w: 13, min: 90 },
  { id: 'lot', w: 10, min: 80 },
  { id: 'unit', w: 10, min: 110 },
  { id: 'quantity', w: 0, min: 100 },
]

const rowId = (r: BalanceRow) => `${r.sku}|${r.location}|${r.org_unit}|${r.responsible ?? ''}|${r.lot ?? ''}|${r.unit_ref}`

function BalancesInner({ initialSelectedId = null }: { initialSelectedId?: string | null }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const access = useAccess()
  const canWorkbookImport = access.can('StockWorkbookApply')
  const navigate = useNavigate()
  const [filters, setFilters] = useState<BalanceFilters>(EMPTY_BALANCE_FILTERS)
  const [asOf, setAsOf] = useState('')
  const [selected, setSelected] = useState<string | null>(initialSelectedId)
  const [exporting, setExporting] = useState(false)
  const [exportFailed, setExportFailed] = useState(false)
  const [workbookBusy, setWorkbookBusy] = useState(false)
  const [workbookError, setWorkbookError] = useState<string | null>(null)
  const card = usePdfDownload(parseFilename)
  // Another item or period is another form: the Word offer of the refused PDF does not follow to it.
  const forgetRefusal = card.reset
  useEffect(() => forgetRefusal(), [forgetRefusal, selected, filters])
  const [sheetFormat, setSheetFormat] = useState<OfficialFormFormat | null>(null)
  const [sheetSent, setSheetSent] = useState({ from: '', to: '' })
  const set = (key: keyof BalanceFilters) => (value: string) => {
    setSelected(null)
    setFilters((f) => ({ ...f, [key]: value, ...(key === 'sku' ? { lot: '' } : {}) }))
  }

  const items = usePickerOptions('catalog_item', ACTIVE_ONLY)
  const locations = usePickerOptions('location_node', ACTIVE_ONLY)
  const units = usePickerOptions('org_unit', ACTIVE_ONLY)
  const people = usePickerOptions('org_employee', ACTIVE_ONLY)
  const lots = usePickerOptions('catalog_lot', [{ field: 'item_id', op: 'eq', value: filters.sku }], filters.sku !== '')

  // REQ-968: the four filters that hold a record are the shared search-and-choose picker (the search is in
  // the field itself). The item and the department are shown CODE - Title (rule 17: their codes are what
  // people type and search by), the place and the responsible with the name first and the code small. The
  // lot keeps the plain list: a lot has a code and no name, and its list holds the lots of ONE item.
  const itemChoices = refOptions(items)
  const placeChoices = refOptions(locations)
  const unitChoices = refOptions(units)
  const personChoices = refOptions(people)
  /** The choices of a filter and the display of its kind: the chip of an active filter names the chosen
   *  record the way the picker of that filter shows it (REQ-968). */
  const filterChoices: Record<string, { choices: RefPickerOption[]; display: RefPickerDisplay }> = {
    sku: { choices: itemChoices, display: 'codeName' },
    location: { choices: placeChoices, display: 'name' },
    org_unit: { choices: unitChoices, display: 'codeName' },
    responsible: { choices: personChoices, display: 'name' },
    lot: { choices: refOptions(lots), display: 'name' },
  }

  const filterParams = balanceParams(filters)
  const params = balanceQuery(filters, asOf)
  const query = useInfiniteQuery({
    queryKey: stockQueryKeys.balances(tenantId, JSON.stringify(params)),
    queryFn: ({ pageParam }) => stockApi.balances({ ...params, ...(pageParam ? { cursor: pageParam } : {}) }),
    initialPageParam: '' as string,
    getNextPageParam: (last: BalancesPageBody, _all, lastParam) =>
      last.next_cursor && last.next_cursor !== lastParam ? last.next_cursor : undefined,
    retry: false,
  })

  const pages = query.data?.pages ?? []
  const rows = pages.flatMap((p) => p.rows)
  const name = useNames(pages.map((p) => balanceNameIds(p.rows)))
  const ledgerSeq = pages[0]?.ledger_seq

  const dash = t('stock.common.dash')
  const columns: DataTableColumn<BalanceRow>[] = [
    { key: 'sku', label: t('stock.col.item'), render: (r) => name('catalog_item', r.sku) },
    { key: 'location', label: t('stock.col.location'), render: (r) => name('location_node', r.location) },
    { key: 'org_unit', label: t('stock.col.orgUnit'), render: (r) => name('org_unit', r.org_unit) },
    { key: 'responsible', label: t('stock.col.responsible'), render: (r) => name('org_employee', r.responsible) || dash },
    { key: 'lot', label: t('stock.col.lot'), render: (r) => name('catalog_lot', r.lot) || dash },
    { key: 'unit', label: t('stock.col.unit'), render: (r) => name('catalog_uom', r.unit_ref) },
    { key: 'quantity', label: t('stock.col.quantity'), render: (r) => formatQuantity(r.quantity), align: 'end', mono: true },
  ]
  const chips: { id: string; label: string }[] = (Object.keys(filterParams) as (keyof BalanceFilters)[]).map((k) => {
    const { choices, display } = filterChoices[k]
    const chosen = choices.find((o) => o.value === filterParams[k])
    // A record that is not in the list (retired, cut by the cap) keeps its name in the chip; an id is never shown.
    const text = chosen ? refOptionText(chosen, display) : isUuid(filterParams[k]) ? dash : filterParams[k]
    return { id: k, label: `${t(`stock.filter.${k}`)}: ${text}` }
  })
  if (params.as_of_date) chips.push({ id: 'as_of_date', label: `${t('stock.filter.asOf')}: ${formatLocalInput(params.as_of_date, 'date', intl.locale)}` })

  const onExport = async () => {
    setExporting(true)
    setExportFailed(false)
    try {
      const { blob } = await stockApi.balancesXlsx(params)
      saveBlob(blob, 'stock-balances.xlsx')
    } catch {
      setExportFailed(true)
    } finally {
      setExporting(false)
    }
  }
  const onWorkbook = async () => {
    setWorkbookBusy(true)
    setWorkbookError(null)
    try {
      const { blob, contentDisposition } = await stockApi.stockWorkbook()
      saveBlob(blob, parseFilename(contentDisposition, 'stock.xlsx'))
    } catch (err) {
      const e = err as { status?: unknown; details?: { reason?: unknown } } | null
      setWorkbookError(
        e?.status === 422 && e.details?.reason === 'workbook_too_large'
          ? 'stock.balances.workbookTooLarge'
          : e?.status === 404
            ? 'stock.balances.workbookNeedsAll'
            : 'stock.balances.exportFailed',
      )
    } finally {
      setWorkbookBusy(false)
    }
  }
  const first = pages[0]
  const cardReady = filters.sku !== '' && filters.location !== ''
  const cardError = (err: unknown) => ((err as { status?: unknown } | null)?.status === 404 ? 'stock.balances.cardEmpty' : printErrorMessageId(err))
  const onCard = (format: 'pdf' | 'docx') => {
    const lang = officialFormLang(getUiLocale())
    const read = (as: 'pdf' | 'docx') => () =>
      stockApi.stockCard({
        sku: filters.sku,
        location: filters.location,
        ...(filters.lot !== '' ? { lot: filters.lot } : {}),
        format: as,
        lang,
      })
    void card.run(`form-z3-${format}`, read(format), `stock-card_Z-3.${format}`, cardError, format === 'pdf' ? { fetch: read('docx'), fallbackName: 'stock-card_Z-3.docx' } : undefined)
  }
  const sheetError = (err: unknown) => ((err as { status?: unknown } | null)?.status === 404 ? 'stock.balances.sheetEmpty' : printErrorMessageId(err))
  // The tenant's today (the zone the balances read states), the day the server checks the period against.
  const tenantToday = tenantTodayIso(first?.timezone)
  const sheetDefault = sheetPeriodDefault(first?.as_of_date ?? '', tenantToday)
  const onSheet = (from: string, to: string, format: OfficialFormFormat) => {
    setSheetFormat(null)
    setSheetSent({ from, to })
    const lang = officialFormLang(getUiLocale())
    const read = (as: OfficialFormFormat) => () => stockApi.stockSheet({ location: filters.location, from, to, format: as, lang })
    void card.run(`form-z7-${format}`, read(format), `stock-sheet_Z-7.${format}`, sheetError, format === 'pdf' ? { fetch: read('docx'), fallbackName: 'stock-sheet_Z-7.docx' } : undefined)
  }
  const selectedRow = selected === null ? null : (rows.find((r) => rowId(r) === selected) ?? null)

  const tableRef = useRef<HTMLTableElement>(null)
  useColResize(tableRef, {
    id: 'list',
    screen: 'stock.balances',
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
      emptyMessage={t('stock.balances.empty')}
      emptyText={t('stock.balances.emptyText')}
      labels={{ loading: t('stock.common.loading'), retry: t('stock.common.retry') }}
      tableRef={tableRef}
    />
  )
  const listFooter = <LoadMore visible={query.hasNextPage} loading={query.isFetchingNextPage} onClick={() => void query.fetchNextPage()} />
  const detail = selectedRow ? (
    <BalanceHistoryPanel row={selectedRow} asOf={asOf} onClose={() => setSelected(null)} name={name} />
  ) : null
  const empty = <EmptyState title={t('stock.balances.pickRow')} text={t('stock.balances.pickRowText')} data-testid="balances-pick-row" />

  return (
    <>
      {anyPickerTruncated(items, locations, units, people, lots) && <TruncatedNotice messageId="stock.pickers.truncated" count={MAX_ROWS} />}
      <PageHeader eyebrow={t('stock.eyebrow')} title={t('stock.balances.title')} lede={t('stock.balances.lede')}
        actions={
          <>
            <StockHelpLink topic="balances" />
            {canWorkbookImport && (
              <Button
                variant="secondary"
                data-testid="wb-import-link"
                onClick={() => navigate('/admin/stock/workbook-import')}
              >
                {t('stock.wb.balancesLink')}
              </Button>
            )}
            <Button variant="secondary" loading={exporting} disabled={query.isPending || query.isError} onClick={() => void onExport()}>
              {t('stock.balances.export')}
            </Button>
            <Button variant="secondary" data-testid="stock-workbook-button" loading={workbookBusy} onClick={() => void onWorkbook()}>
              {t('stock.balances.workbook')}
            </Button>
            <OfficialFormMenu
              forms={['z3', 'z7']}
              busyKey={card.busyKey}
              wordOnly={card.wordOnly}
              disabledForms={{
                ...(cardReady ? {} : { z3: 'stock.balances.cardHint' }),
                ...(filters.location !== '' ? {} : { z7: 'stock.balances.sheetHint' }),
              }}
              onPick={(form, format) => (form === 'z7' ? setSheetFormat(format) : onCard(format))}
            />
          </>
        }
      />
      {exportFailed && <Banner tone="danger">{t('stock.balances.exportFailed')}</Banner>}
      {workbookError !== null && <Banner tone="danger">{t(workbookError)}</Banner>}
      {card.error !== null && (
        <Banner tone="danger">
          {card.error === 'stock.balances.sheetEmpty'
            ? intl.formatMessage(
                { id: card.error },
                { from: formatLocalInput(sheetSent.from, 'date', intl.locale), to: formatLocalInput(sheetSent.to, 'date', intl.locale) },
              )
            : t(card.error)}
        </Banner>
      )}
      <SheetPeriodDialog
        open={sheetFormat !== null}
        initialFrom={sheetDefault.from}
        initialTo={sheetDefault.to}
        today={tenantToday}
        onConfirm={(from, to) => sheetFormat !== null && onSheet(from, to, sheetFormat)}
        onCancel={() => setSheetFormat(null)}
      />
      {!cardReady && <p className="caption" data-testid="stock-card-hint">{t('stock.balances.cardHint')}</p>}
      <p className="caption" data-testid="workbook-hint">{t('stock.balances.workbookHint')}</p>
      {query.hasNextPage && <p className="caption">{t('stock.balances.exportHint')}</p>}
      <FilterBar
        activeChips={chips}
        onRemoveChip={(id) => (id === 'as_of_date' ? setAsOf('') : set(id as keyof BalanceFilters)(''))}
        onClear={() => {
          setSelected(null)
          setFilters(EMPTY_BALANCE_FILTERS)
          setAsOf('')
        }}
        labels={{ clear: t('stock.common.clear'), remove: t('stock.common.remove') }}
      >
        {/* REQ-968: the four filters that hold a record are the shared search-and-choose picker (a combobox
            with the search in the field itself). Each of the four keeps the empty choice of today ("All"), as
            an option of the list with the empty value. The lot keeps the plain list. */}
        <RefPicker label={t('stock.filter.sku')} value={filters.sku} onChange={(v) => set('sku')(v ?? '')} options={[{ value: '', name: t('stock.common.all') }, ...itemChoices]} display="codeName" data-testid="balance-filter-item" />
        <RefPicker label={t('stock.filter.location')} value={filters.location} onChange={(v) => set('location')(v ?? '')} options={[{ value: '', name: t('stock.common.all') }, ...placeChoices]} data-testid="balance-filter-location" />
        <RefPicker label={t('stock.filter.org_unit')} value={filters.org_unit} onChange={(v) => set('org_unit')(v ?? '')} options={[{ value: '', name: t('stock.common.all') }, ...unitChoices]} display="codeName" data-testid="balance-filter-org-unit" />
        <RefPicker label={t('stock.filter.responsible')} value={filters.responsible} onChange={(v) => set('responsible')(v ?? '')} options={[{ value: '', name: t('stock.common.all') }, ...personChoices]} data-testid="balance-filter-responsible" />
        <Select
          label={t('stock.filter.lot')}
          value={filters.lot}
          onChange={set('lot')}
          options={lots}
          placeholder={t('stock.common.all')}
          disabled={filters.sku === ''}
          hint={filters.sku === '' ? t('stock.filter.lotHint') : undefined}
        />
        {/* The as-of day is typed in the shared date field: the browser's own input shows mm/dd/yyyy on a ru
            screen (GUI audit F23). The field takes and gives the ISO day, so the query stays as it was.
            The hint under the field describes the control (aria-describedby), as the Field of the old raw
            input did, so a screen reader announces them together. */}
        <div className="lf-field lf-field--m">
          <DateField
            label={t('stock.filter.asOf')}
            describedBy="stock-as-of-hint"
            value={asOf}
            onChange={(v) => {
              setSelected(null)
              setAsOf(v)
            }}
            error={
              asOf !== '' && !AS_OF_DATE.test(asOf)
                ? t('stock.filter.asOfInvalid')
                : asOf > todayIso()
                  ? t('stock.filter.asOfFuture')
                  : undefined
            }
          />
          <span className="lf-hint" id="stock-as-of-hint">{t('stock.filter.asOfHint')}</span>
        </div>
      </FilterBar>
      {first?.as_of_date ? (
        <p className="caption" data-testid="as-of-read">
          {intl.formatMessage(
            { id: 'stock.balances.asOfRead' },
            { date: formatLocalInput(first.as_of_date, 'date', intl.locale), zone: first.timezone ?? '', seq: first.cutoff_seq ?? ledgerSeq ?? '' },
          )}
        </p>
      ) : (
        ledgerSeq != null && (
          <p className="caption" data-testid="ledger-seq">
            {intl.formatMessage({ id: 'stock.balances.readAt' }, { seq: ledgerSeq })}
          </p>
        )
      )}
      {query.isError && <RegisterError error={query.error} onRetry={() => void query.refetch()} />}
      {/* stays mounted on a load error (hidden) so the splitter keeps its container */}
      <div hidden={query.isError}>
        <ListDetail
          screen="stock.balances"
          listLabel={t('stock.balances.listPane')}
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

/** `initialSelectedId`: opens the history panel of one row at first render (the screen harness uses it). */
export default function BalancesPage({ initialSelectedId }: { initialSelectedId?: string } = {}) {
  return (
    <StockIntlProvider>
      <BalancesInner initialSelectedId={initialSelectedId ?? null} />
    </StockIntlProvider>
  )
}
