/** LinesEditor — the stock document's adapter of LFLinesEditor (T-1448, was GH 3769 / REQ-722, T-1379). It describes the lines of the
 *  seven document kinds as columns (item, lot, quantity with the item's unit, unit price and line value for a receipt and an
 *  opening balance, plus location, responsible and the real receipt date for an opening balance) and hands the editor its
 *  catalog, validation, scan, totals and the remembered mode. The editor owns grid, line by line, keyboard, paste, search.
 *  The form state keeps >= 1 line (a PUT replaces the whole list); a sole empty line is shown as the empty state. */
import { useMemo, useRef, type ChangeEvent, type ReactNode } from 'react'
import { useIntl } from 'react-intl'
import { formatMoney } from '@/lib/formatDecimal'
import { formatQuantity } from '@/lib/formatQuantity'
import { DocCard } from '@/components/ui/doc/DocLayout'
import { Banner } from '@/components/ui/Banner'
import { LFLinesEditor } from '@/components/ui/lines/LFLinesEditor'
import { countSavedLines } from '@/components/ui/lines/savedLines'
import { ItemPicker } from '@/components/ui/lines/ItemPicker'
import { normalizeDecimal } from '@/components/ui/lines/pasteRows'
import { formatLines } from '@/components/ui/lines/linesMessages'
import type { LeCellCtx, LeColumn, LeError, LeImportController, LeScanResult } from '@/components/ui/lines/types'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { useLinesMode } from '@/hooks/useLinesMode'
import { Select } from '@/components/ui/Select'
import { RefPicker } from '@/components/ui/RefPicker'
import { DateCell } from '@/components/ui/DateField'
import { useNames } from '../register/stockNames'
import { usePickerOptions, refOptions, type PickerOption, anyPickerTruncated } from '../register/stockPickers'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { MAX_ROWS } from '@/lib/entities/fetchAllRecords'
import { MAX_LINES, emptyLine, sumDecimals, validateLine, type DocKind, type LineForm } from './documentsModel'
import { DOCUMENTS_LAYOUT_SCREEN, lineColumns, lineColumnSpecs } from './lineColumns'
import { buildCatalog, itemLabel } from './linesCatalog'
import { documentsApi, type StockDocument } from './documents.api'
import { OPENING_LINE_TYPE, importErrorText, summariseImport } from './openingImport'
import { useTenantCurrency } from '@/hooks/useTenantCurrency'
import { MAX_FILE_BYTES } from '@/pages/admin/import/importModel'
import { runImport } from '@/pages/admin/import/importApi'

export const LINES_SCREEN_ID = 'stock-documents.lines'

/** Field key of a line error -> the key of its column. */
const FIELD_COL: Record<string, string> = { itemId: 'item', lotId: 'lot', quantity: 'quantity', unitPrice: 'unitPrice', lineValue: 'lineValue', locationId: 'location', responsibleId: 'responsible', receivedOn: 'receivedOn' }

/** T-5604: a line nobody has filled is not a saved line: a line with nothing in any of its fields is
 *  the blank line of an empty document. */
export const isStockLineBlank = (l: LineForm): boolean => Object.values(l).every((v) => v === '' || v === undefined)

/** T-5604: the number of the saved lines (the badge of the card and of the tab counts them, so it says
 *  the same as the counter of the editor). */
export const stockSavedLineCount = (lines: LineForm[]): number => countSavedLines(lines, isStockLineBlank)

/** Lots of one item (only mounted rows ask; a row with no item asks nothing). */
/** T-3809: picking an item proposes its default place on a line that has none, when the kind has a place column and the
 *  place is an active one of this tenant's list; a place the user chose is never replaced. */
export function itemPlace(it: { defaultLocationId?: string } | null, current: string, hasLocation: boolean, locations: readonly { value: string }[]): { locationId?: string } {
  const place = it?.defaultLocationId ?? ''
  if (!hasLocation || current !== '' || place === '' || !locations.some((o) => o.value === place)) return {}
  return { locationId: place }
}

function LotSelect({ ctx, label, pick }: { ctx: LeCellCtx<LineForm>; label: string; pick: string }) {
  const lots = usePickerOptions('catalog_lot', [{ field: 'item_id', op: 'eq', value: ctx.line.itemId }], ctx.line.itemId !== '')
  return <Select label={label} hideLabel value={ctx.line.lotId} onChange={(lotId) => ctx.patch({ lotId })} options={lots} placeholder={pick} />
}

/** The shared reference label ("code - title") of a record, never its id (the view of a posted document, T-1378). */
function RefName({ type, id }: { type: 'catalog_item' | 'catalog_lot' | 'catalog_uom'; id: string }) {
  const name = useNames([{ [type]: [id] }])
  return <>{name(type, id)}</>
}

function QuantityView({ line }: { line: LineForm }) {
  const intl = useIntl()
  return (
    <span className="lf-lines__qty">
      <span>{formatQuantity(line.quantity, intl.locale)}</span> {line.uomId ? <RefName type="catalog_uom" id={line.uomId} /> : null}
    </span>
  )
}

export function incrementQuantity(q: string): string {
  return q.trim() === '' ? '1' : (sumDecimals([q.trim(), '1']) ?? '1')
}

/** Scan: the first line of the same item gets +1, else a new line with quantity 1 (pure; the editor checks the maximum). */
export function scanLines(code: string, lines: LineForm[], resolve: (c: string) => { id: string; unitId?: string; defaultLocationId?: string } | null, place?: (it: { defaultLocationId?: string }) => { locationId?: string }): LeScanResult<LineForm> {
  const item = resolve(code)
  if (!item) return { status: 'unknown', lines }
  const at = lines.findIndex((l) => l.itemId === item.id)
  if (at >= 0) {
    const qty = incrementQuantity(lines[at]!.quantity)
    return { status: 'inc', lines: lines.map((l, i) => (i === at ? { ...l, quantity: qty } : l)), index: at, qty }
  }
  return { status: 'new', lines: [...lines, { ...emptyLine(), itemId: item.id, uomId: item.unitId ?? '', quantity: '1', ...(place ? place(item) : {}) }], index: lines.length, qty: '1' }
}


export function LinesEditor(props: {
  kind: DocKind | 'quick_count'
  lines: LineForm[]
  errors: Record<string, string>
  onChange: (lines: LineForm[]) => void
  /** A save was attempted: show the errors of every line. */
  showErrors?: boolean
  /** REQ-775 AC4: the line the server refused (it names it with `line_no`); the editor scrolls to it and
   *  focuses it, so a refusal at a far line of a long document is not marked out of sight. */
  focusRequest?: { line: number; token: number }
  readOnly?: boolean
  noPermission?: boolean
  /** REQ-838: zero-based line indexes whose lowering total exceeds the exact on-hand key. Never a validation error. */
  negativeBalanceLines?: ReadonlySet<number>
  /** Rendered inside the card, under the editor. */
  footer?: ReactNode
  /** Import from Excel (opening documents): the route writes the lines of the saved draft, so the screen reloads them. */
  importer?: { documentId: string; disabledReason?: string; onImported: (fresh: StockDocument) => void }
  /** T-5435: the number of lines the editor shows, for the badge of the tab of the document. */
  onLineCount?: (n: number) => void
}) {
  const intl = useIntl()
  const locale = useUiLocale()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const [mode, setMode] = useLinesMode(LINES_SCREEN_ID)
  const { kind, lines, onLineCount } = props
  const opening = kind === 'opening'
  const itemOpts = usePickerOptions('catalog_item')
  const uoms = usePickerOptions('catalog_uom')
  const locations = usePickerOptions('location_node', [], opening)
  const employees = usePickerOptions('org_employee', [], opening)
  // REQ-965: the picker of the cell searches by itself, so the search box above the grid is gone.
  const catalog = useMemo(() => buildCatalog(itemOpts), [itemOpts])
  const unitName = (id: string) => uoms.find((o) => o.value === id)?.label ?? ''
  /** REQ-965: the saved grid and the open grid say the same thing: the view cell of a reference draws
   *  the display of the kind of the record (rule 17: the translated name first and the code small, mono),
   *  the same words the picker of the cell draws. The id of the record is never shown. */
  const refDisplay = (opts: readonly PickerOption[], id: string): ReactNode => {
    const o = opts.find((x) => x.value === id)
    if (!o) return null
    const title = o.name ?? ''
    const code = o.code ?? ''
    if (!title) return code ? <span className="lf-ref__code">{code}</span> : o.label
    return (
      <span className="lf-ref lf-ref--name">
        <span className="lf-ref__title">{title}</span>
        {code ? (<><span className="lf-ref__sep">–</span><span className="lf-ref__code">{code}</span></>) : null}
      </span>
    )
  }
  const dash = t('stock.common.dash')
  const withValue = kind === 'receipt' || opening
  const { code: currency } = useTenantCurrency()

  const columns = useMemo<LeColumn<LineForm>[]>(() => {
    const base = lineColumns(kind, (id) => intl.formatMessage({ id }), currency)
    const num = (field: 'quantity' | 'unitPrice' | 'lineValue', label: string) => (ctx: LeCellCtx<LineForm>): ReactNode => (
      <div className="lf-control lf-control--num">
        <input
          id={ctx.id}
          type="text"
          inputMode="decimal"
          autoComplete="off"
          aria-label={label}
          aria-invalid={ctx.invalid || undefined}
          aria-describedby={ctx.describedBy}
          value={ctx.line[field]}
          onChange={(e) => ctx.patch({ [field]: e.target.value })}
          onBlur={ctx.onBlur}
        />
        {field === 'quantity' && (
          <span className="lf-affix">
            <span className="sr-only">{intl.formatMessage({ id: 'stock.col.unit' })} </span>
            {unitName(ctx.line.uomId) || dash}
          </span>
        )}
      </div>
    )
    const numPaste = (field: 'quantity' | 'unitPrice' | 'lineValue') => (line: LineForm, text: string) => ({ line: { ...line, [field]: normalizeDecimal(text) } })
    const hasLocation = base.some((c) => c.key === 'location')
    const byKey: Record<string, Partial<LeColumn<LineForm>>> = {
      item: {
        grow: true,
        // T-5604: the item is the name of the line: its column of the saved lines keeps 160 px.
        name: true,
        empty: (l) => !l.itemId,
        cell: (ctx) => (
          <ItemPicker
            id={ctx.id}
            value={ctx.line.itemId}
            catalog={catalog}
            label={intl.formatMessage({ id: 'stock.col.item' })}
            invalid={ctx.invalid}
            describedBy={ctx.describedBy}
            onBlur={ctx.onBlur}
            onPick={(it) => ctx.patch({ itemId: it?.id ?? '', uomId: it?.unitId ?? '', lotId: '', ...itemPlace(it, ctx.line.locationId, hasLocation, locations) })}
          />
        ),
        view: (l) => (l.itemId ? <RefName type="catalog_item" id={l.itemId} /> : dash),
        paste: (line, text) => {
          if (text.trim() === '') return { line }
          const it = catalog.resolve(text)
          return it
            ? { line: { ...line, itemId: it.id, uomId: it.unitId ?? '', lotId: '', ...itemPlace(it, line.locationId, hasLocation, locations) } }
            : { line, reason: formatLines(locale, 'r.unknown', { x: text }) }
        },
      },
      lot: {
        empty: (l) => !l.lotId,
        cell: (ctx) => <LotSelect ctx={ctx} label={intl.formatMessage({ id: 'stock.col.lot' })} pick={intl.formatMessage({ id: 'stock.doc.pickNone' })} />,
        view: (l) => (l.lotId ? <RefName type="catalog_lot" id={l.lotId} /> : dash),
        skip: (l) => l.itemId !== '' && catalog.byId(l.itemId)?.lotTracked === false,
        paste: (line, text) => ({ line, reason: text.trim() === '' ? undefined : formatLines(locale, 'r.lotPaste', { x: text }) }),
      },
      quantity: { empty: (l) => l.quantity === '', cell: num('quantity', intl.formatMessage({ id: 'stock.col.quantity' })), view: (l) => (l.quantity === '' ? dash : <QuantityView line={l} />), paste: numPaste('quantity') },
      // The unit shows once, in the book column, so the five columns fit the detail panel.
      bookQuantity: { cell: () => null, view: (l) => (!l.bookQuantity ? dash : <QuantityView line={{ ...l, quantity: l.bookQuantity }} />) },
      countedQuantity: { cell: () => null, view: (l) => (!l.countedQuantity ? dash : formatQuantity(l.countedQuantity, intl.locale)) },
      difference: { cell: () => null, view: (l) => (!l.difference ? dash : formatQuantity(l.difference, intl.locale)) },
      // T-3454: the inspection lines carry the received and the damaged quantity (both read-only in the view).
      receivedQuantity: { cell: () => null, view: (l) => (!l.receivedQuantity ? dash : formatQuantity(l.receivedQuantity, intl.locale)) },
      damagedQuantity: { cell: () => null, view: (l) => (!l.damagedQuantity ? dash : formatQuantity(l.damagedQuantity, intl.locale)) },
      unitPrice: { savedHidden: true, cell: num('unitPrice', intl.formatMessage({ id: 'stock.doc.field.unitPrice' })), view: (l) => formatMoney(l.unitPrice, intl.locale) || dash, paste: numPaste('unitPrice') },
      lineValue: { savedHidden: true, cell: num('lineValue', intl.formatMessage({ id: 'stock.doc.field.lineValue' })), view: (l) => formatMoney(l.lineValue, intl.locale) || dash },
      location: {
        // REQ-965: a cell of the grid has no room for the long word of the shared picker ("Search by name
        // or code"), so the cell takes the short word of the family -- the one the plain list showed there.
        cell: (ctx) => <RefPicker label={intl.formatMessage({ id: 'stock.col.location' })} hideLabel placeholder={t('stock.doc.pick')} value={ctx.line.locationId} onChange={(locationId) => ctx.patch({ locationId: locationId ?? '' })} options={refOptions(locations)} data-testid={`stock-picker-line-location-${ctx.id}`} />,
        view: (l) => refDisplay(locations, l.locationId) || dash,
        savedHidden: true,
      },
      responsible: {
        cell: (ctx) => <RefPicker label={intl.formatMessage({ id: 'stock.col.responsible' })} hideLabel placeholder={t('stock.doc.pick')} value={ctx.line.responsibleId} onChange={(responsibleId) => ctx.patch({ responsibleId: responsibleId ?? '' })} options={refOptions(employees)} data-testid={`stock-picker-line-responsible-${ctx.id}`} />,
        view: (l) => refDisplay(employees, l.responsibleId) || dash,
        savedHidden: true,
      },
      receivedOn: {
        cell: (ctx) => <DateCell label={intl.formatMessage({ id: 'stock.doc.field.receivedOnReal' })} value={ctx.line.receivedOn} onChange={(receivedOn) => ctx.patch({ receivedOn })} invalid={ctx.invalid} describedBy={ctx.describedBy} id={ctx.id} />,
        view: (l) => l.receivedOn || dash,
        savedHidden: true,
      },
    }
    return base.map((c) => ({ key: c.key, colId: c.colId, label: c.label, num: c.num, view: () => dash, ...byKey[c.key] }) as LeColumn<LineForm>)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [kind, catalog, uoms, locations, employees, locale, intl, currency])

  const errors = useMemo(() => {
    const out: Record<number, LeError[]> = {}
    for (const [key, id] of Object.entries(props.errors)) {
      const m = /^lines\.(\d+)(?:\.(\w+))?$/.exec(key)
      if (!m) continue
      const i = Number(m[1])
      ;(out[i] ??= []).push({ col: m[2] ? FIELD_COL[m[2]] : undefined, message: t(id) })
    }
    return out
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [props.errors, locale])

  const live = (l: LineForm): LeError[] =>
    Object.entries(validateLine(kind as DocKind, l)).map(([field, id]) => ({ col: FIELD_COL[field], message: t(id) }))

  const imp = props.importer
  const fileRef = useRef<HTMLInputElement>(null)
  const ctlRef = useRef<LeImportController<LineForm> | null>(null)
  const onImportFile = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0]
    e.target.value = ''
    const ctl = ctlRef.current
    if (!file || !imp || !ctl) return
    if (file.size > MAX_FILE_BYTES) {
      ctl.showError(t('stock.doc.import.tooBig'))
      return
    }
    let summary
    try {
      summary = summariseImport(locale, await runImport(OPENING_LINE_TYPE, file, false))
    } catch (err) {
      ctl.showError(importErrorText(locale, err))
      return
    }
    try {
      imp.onImported(await documentsApi.get(imp.documentId))
    } catch {
      ctl.showError(t('stock.doc.import.reloadFailed'))
      return
    }
    ctl.showResult(summary)
  }

  const total = withValue ? sumDecimals(lines.map((l) => l.lineValue)) : null

  /* T-5435: the badge of the card shows the number of the lines the editor shows (a document that was not
   *  touched has no line yet), so the badge and the count of the toolbar are one number. T-5604: the number
   *  is the number of the saved lines (a blank line nobody has filled is not one), the same number the
   *  editor reports to the caller. */
  return (
    <DocCard area="lines" title={t('stock.doc.lines')} count={stockSavedLineCount(lines)} data-testid="lines-card">
      {anyPickerTruncated(itemOpts, uoms, locations, employees) && <TruncatedNotice messageId="stock.pickers.truncated" count={MAX_ROWS} />}
      {[...(props.negativeBalanceLines ?? [])].map((index) => (
        <div key={index} data-testid="negative-balance-warning" data-line={index + 1}>
          <Banner tone="warning" title={t('stock.doc.error.line', { line: index + 1 })}>
            {t('stock.doc.negativeBalance')}
          </Banner>
        </div>
      ))}
      <LFLinesEditor<LineForm>
        screenId="lf-stock-lines"
        resize={{ id: props.readOnly ? 'lines' : 'lines-edit', screen: DOCUMENTS_LAYOUT_SCREEN, cols: lineColumnSpecs(kind) }}
        lines={lines}
        onChange={props.onChange}
        columns={columns}
        blank={emptyLine}
        duplicate={(l) => ({ ...l, externalRefSystem: '', externalRefId: '' })}
        isBlank={isStockLineBlank}
        max={MAX_LINES}
        mode={mode}
        onModeChange={setMode}
        readOnly={props.readOnly}
        noPermission={props.noPermission}
        errors={errors}
        focusRequest={props.focusRequest}
        listError={props.errors['lines'] ? t(props.errors['lines'], { max: MAX_LINES }) : undefined}
        validateLine={live}
        showErrors={props.showErrors}
        onLineCount={onLineCount}
        searchText={(l) => `${itemLabel(catalog.byId(l.itemId) ?? { id: '', code: '', title: '' })} ${l.quantity}`}
        scan={(code, ls) => scanLines(code, ls, catalog.resolve, (it) => itemPlace(it, '', opening, locations))}
        onImport={imp ? (ctl) => { ctlRef.current = ctl; fileRef.current?.click() } : undefined}
        importDisabledReason={imp?.disabledReason}
        totals={withValue ? () => ({ col: 'lineValue', node: formatMoney(total, intl.locale) || dash }) : undefined}
      />
      {imp && <input ref={fileRef} type="file" accept=".xlsx" hidden tabIndex={-1} aria-hidden="true" data-testid="lines-import-file" onChange={(e) => void onImportFile(e)} />}
      {props.footer}
    </DocCard>
  )
}
