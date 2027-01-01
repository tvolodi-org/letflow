/** KindChangeLinesEditor — T-1336 / C16. The change of kind document's adapter of LFLinesEditor (the same editor the
 *  other asset documents and the stock forms use): each line is one stock position that leaves the stock register
 *  (item, unit, lot, quantity, location, responsible) and the asset that enters the asset register (kind, inventory
 *  number, name, department, location, holder, user). Picking an item sets its base unit and clears the lot. There is no
 *  price column: the value of the card is an open owner question. The assets module does not import modules/stock, so
 *  the few cells are small copies of the stock ones. */
import { useMemo } from 'react'
import { useIntl } from 'react-intl'
import { formatQuantity } from '@/lib/formatQuantity'
import { DocCard } from '@/components/ui/doc/DocLayout'
import { LFLinesEditor } from '@/components/ui/lines/LFLinesEditor'
import { countSavedLines } from '@/components/ui/lines/savedLines'
import { ItemPicker } from '@/components/ui/lines/ItemPicker'
import { normalizeDecimal } from '@/components/ui/lines/pasteRows'
import { formatLines } from '@/components/ui/lines/linesMessages'
import { Select, type SelectOption } from '@/components/ui/Select'
import type { LeCellCtx, LeColumn, LeError } from '@/components/ui/lines/types'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { useLinesMode } from '@/hooks/useLinesMode'
import { useNames } from '../assetsNames'
import { usePickerOptions, usePickerState, useWithCurrents, anyPickerTruncated, refOptions, refText, type PickerOption } from '../assetsPickers'
import type { RefPickerDisplay } from '@/components/ui/RefPicker'
import { LineRecordCell } from './LineRecordCell'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { MAX_ROWS } from '@/lib/entities/fetchAllRecords'
import { buildItemCatalog } from './assetLinesCatalog'
import { MAX_KIND_CHANGE_LINES } from './documentForm'
import { TARGET_KINDS, emptyKindChangeLine, fixedQuantityReadOnly, isFixedLine, isFixedQuantity, validateKindChangeLine, withTargetKind, type KindChangeLine } from './kindChangeForm'
import { ASSET_DOCUMENTS_LAYOUT_SCREEN, kindChangeColumnSpecs, kindChangeLineColumns } from './lineColumns'

export const KIND_CHANGE_LINES_SCREEN_ID = 'lf-kind-change-lines'

type Line = KindChangeLine
type Ctx = LeCellCtx<Line>

/** T-5604: a line nobody has filled is not a saved line: a line that holds nothing but the default
 *  quantity is the blank line of an empty document. */
export const isKindChangeLineBlank = (l: Line): boolean =>
  JSON.stringify({ ...l, quantity: l.quantity === '1' ? '' : l.quantity }) === JSON.stringify({ ...emptyKindChangeLine(), quantity: '' })

/** T-5604: the number of the saved lines (the badge of the card and of the tab counts them, so it says
 *  the same as the counter of the editor). */
export const kindChangeSavedLineCount = (lines: Line[]): number => countSavedLines(lines, isKindChangeLineBlank)

/** Field of a line error -> the key of its column. */
export const KC_FIELD_COL: Record<string, string> = {
  itemId: 'item', uomId: 'unit', lotId: 'lot', quantity: 'quantity', stockLocationId: 'stockLocation',
  stockResponsibleId: 'stockResponsible', targetKind: 'targetKind', inventoryNumber: 'inventoryNumber',
  assetName: 'assetName', assetOrgUnitId: 'assetOrgUnit', assetLocationId: 'assetLocation',
  materialResponsibleId: 'materialResponsible', actualUserId: 'actualUser',
}

function LotSelect({ ctx, label, pick }: { ctx: Ctx; label: string; pick: string }) {
  const lots = usePickerOptions('catalog_lot', [{ field: 'item_id', op: 'eq', value: ctx.line.itemId }], ctx.line.itemId !== '')
  return <Select label={label} hideLabel value={ctx.line.lotId} onChange={(lotId) => ctx.patch({ lotId })} options={lots} placeholder={pick} />
}

export function KindChangeLinesEditor(props: {
  lines: Line[]
  errors: Record<string, string>
  onChange: (lines: Line[]) => void
  /** A save was attempted: show the errors of every line. */
  showErrors?: boolean
  /** T-5435: the number of lines the editor shows, for the badge of the tab of the document. */
  onLineCount?: (n: number) => void
}) {
  const intl = useIntl()
  const locale = useUiLocale()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const [mode, setMode] = useLinesMode(KIND_CHANGE_LINES_SCREEN_ID)
  const { lines, onLineCount } = props
  const items = usePickerOptions('catalog_item')
  const locationState = usePickerState('location_node')
  const employeeState = usePickerState('org_employee')
  const orgUnitState = usePickerState('org_unit')
  const locations = locationState.options
  const employees = employeeState.options
  const orgUnits = orgUnitState.options
  // a stored value the list does not hold (retired since) stays visible by its name (REQ-970)
  const locationChoices = useWithCurrents('location_node', locationState, lines.flatMap((l) => [l.stockLocationId, l.assetLocationId]))
  const employeeChoices = useWithCurrents('org_employee', employeeState, lines.flatMap((l) => [l.stockResponsibleId, l.materialResponsibleId, l.actualUserId]))
  const orgUnitChoices = useWithCurrents('org_unit', orgUnitState, lines.map((l) => l.assetOrgUnitId))
  const catalog = useMemo(() => buildItemCatalog(items), [items])
  const uomIds = lines.map((l) => l.uomId).filter((x) => x !== '')
  const lotIds = lines.map((l) => l.lotId).filter((x) => x !== '')
  const name = useNames(uomIds.length + lotIds.length > 0 ? [{ catalog_uom: uomIds, catalog_lot: lotIds }] : [])
  const dash = t('assets.common.dash')
  const pick = t('assets.doc.pick')
  const none = t('assets.doc.pickNone')
  const person = t('assets.doc.personPlaceholder')

  const columns = useMemo<LeColumn<Line>[]>(() => {
    const base = kindChangeLineColumns((id) => intl.formatMessage({ id }))
    const select = (
      label: string, field: keyof Line, options: SelectOption[], placeholder: string, view: (l: Line) => string,
      onPick?: (v: string) => Partial<Line>, paste?: (line: Line, text: string) => { line: Line; reason?: string },
    ) => ({
      cell: (ctx: Ctx) => (
        <Select label={label} hideLabel value={ctx.line[field]} onChange={(v) => ctx.patch({ [field]: v, ...(onPick ? onPick(v) : {}) } as Partial<Line>)} options={options} placeholder={placeholder} />
      ),
      view,
      paste: paste ?? ((line: Line, text: string) => ({ line, reason: text.trim() === '' ? undefined : formatLines(locale, 'r.lotPaste', { x: text }) })),
    })
    const text = (label: string, field: 'inventoryNumber' | 'assetName') => ({
      // T-5604: the name of the asset is a name (the inventory number is a code).
      name: field === 'assetName',
      cell: (ctx: Ctx) => (
        <div className="lf-control">
          <input
            id={ctx.id}
            type="text"
            autoComplete="off"
            aria-label={label}
            aria-invalid={ctx.invalid || undefined}
            aria-describedby={ctx.describedBy}
            value={ctx.line[field]}
            onChange={(e) => ctx.patch({ [field]: e.target.value } as Partial<Line>)}
            onBlur={ctx.onBlur}
          />
        </div>
      ),
      view: (l: Line) => l[field] || dash,
      paste: (line: Line, value: string) => ({ line: { ...line, [field]: value.trim() } }),
    })
    const record = (key: string, field: keyof Line, choices: PickerOption[], extra: { display?: RefPickerDisplay; none?: string; placeholder?: string } = {}) => ({
      // T-5604: the places and the people are names: their columns of the saved lines keep 160 px.
      name: true,
      cell: (ctx: Ctx) => (
        <LineRecordCell ctx={ctx} testId={`asset-kc-${key}`} label={label(key)} value={ctx.line[field]} onChange={(v) => ctx.patch({ [field]: v } as Partial<Line>)} options={refOptions(choices)} {...extra} />
      ),
      view: (l: Line) => {
        const chosen = choices.find((o) => o.value === l[field])
        return chosen ? refText(chosen, extra.display ?? 'name') : dash
      },
      paste: (line: Line, value: string) => ({ line, reason: value.trim() === '' ? undefined : formatLines(locale, 'r.lotPaste', { x: value }) }),
    })
    const label = (key: string) => t(`assets.doc.kc.col.${key}`)
    const byKey: Record<string, Partial<LeColumn<Line>>> = {
      item: {
        grow: true,
        // T-5604: the item is the name of the line: its column of the saved lines keeps 160 px.
        name: true,
        cell: (ctx: Ctx) => (
          <ItemPicker
            id={ctx.id}
            value={ctx.line.itemId}
            catalog={catalog}
            label={label('item')}
            invalid={ctx.invalid}
            describedBy={ctx.describedBy}
            onBlur={ctx.onBlur}
            onPick={(it) => ctx.patch({ itemId: it?.id ?? '', uomId: it?.unitId ?? '', lotId: '' })}
          />
        ),
        view: (l) => {
          const it = l.itemId === '' ? null : catalog.byId(l.itemId)
          return it ? (it.code ? `${it.code} – ${it.title}` : it.title) : dash
        },
        paste: (line, value) => {
          if (value.trim() === '') return { line }
          const it = catalog.resolve(value)
          return it ? { line: { ...line, itemId: it.id, uomId: it.unitId ?? '', lotId: '' } } : { line, reason: formatLines(locale, 'r.unknown', { x: value }) }
        },
      },
      unit: { view: (l) => (l.uomId === '' ? dash : name('catalog_uom', l.uomId)) },
      lot: {
        cell: (ctx: Ctx) => <LotSelect ctx={ctx} label={label('lot')} pick={none} />,
        view: (l) => (l.lotId === '' ? dash : name('catalog_lot', l.lotId)),
        skip: (l) => l.itemId !== '' && catalog.byId(l.itemId)?.lotTracked === false,
        paste: (line, value) => ({ line, reason: value.trim() === '' ? undefined : formatLines(locale, 'r.lotPaste', { x: value }) }),
      },
      quantity: {
        cell: (ctx: Ctx) => (
          // A fixed asset is one thing: the field is read-only (the shared read-only look) and the tab
          // order passes over it. An old draft with another quantity opens with its value, the field
          // open and the refusal text at it.
          <div className={['lf-control', 'lf-control--num', fixedQuantityReadOnly(ctx.line) ? 'lf-control--readonly' : ''].filter(Boolean).join(' ')}>
            <input
              id={ctx.id}
              type="text"
              inputMode="decimal"
              autoComplete="off"
              readOnly={fixedQuantityReadOnly(ctx.line)}
              aria-label={label('quantity')}
              aria-invalid={ctx.invalid || undefined}
              aria-describedby={ctx.describedBy}
              value={ctx.line.quantity}
              onChange={(e) => ctx.patch({ quantity: e.target.value })}
              onBlur={ctx.onBlur}
            />
          </div>
        ),
        view: (l) => (l.quantity === '' ? dash : formatQuantity(l.quantity, intl.locale)),
        paste: (line, value) => {
          const q = normalizeDecimal(value)
          // A fixed asset holds one thing: another quantity is refused with the text of the check.
          if (isFixedLine(line) && !isFixedQuantity(q)) return { line, reason: t('assets.doc.error.quantityOne') }
          return { line: { ...line, quantity: q } }
        },
      },
      stockLocation: record('stockLocation', 'stockLocationId', locationChoices),
      stockResponsible: record('stockResponsible', 'stockResponsibleId', employeeChoices, { placeholder: person }),
      targetKind: select(
        label('targetKind'), 'targetKind', TARGET_KINDS.map((k) => ({ value: k, label: t(`assets.doc.kc.target.${k}`) })), pick,
        (l) => (l.targetKind === '' ? dash : t(`assets.doc.kc.target.${l.targetKind}`)),
        // A line that becomes a fixed asset holds one thing: the quantity turns to 1 at once.
        (v) => (v === 'fixed' ? { quantity: '1' } : {}),
        (line, value) => {
          const v = value.trim()
          if (v === '') return { line }
          if (!(TARGET_KINDS as readonly string[]).includes(v)) return { line, reason: t('assets.doc.error.field_invalid') }
          return { line: withTargetKind(line, v) }
        },
      ),
      inventoryNumber: text(label('inventoryNumber'), 'inventoryNumber'),
      assetName: text(label('assetName'), 'assetName'),
      assetOrgUnit: record('assetOrgUnit', 'assetOrgUnitId', orgUnitChoices, { display: 'codeName', none: t('assets.doc.kc.orgUnitDefault') }),
      assetLocation: record('assetLocation', 'assetLocationId', locationChoices),
      materialResponsible: record('materialResponsible', 'materialResponsibleId', employeeChoices, { placeholder: person }),
      actualUser: record('actualUser', 'actualUserId', employeeChoices, { none, placeholder: person }),
    }
    return base.map((c) => ({ key: c.key, colId: c.colId, label: c.label, num: c.num, view: () => dash, ...byKey[c.key] }) as LeColumn<Line>)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [catalog, locationChoices, employeeChoices, orgUnitChoices, name, locale, intl])

  const errors = useMemo(() => {
    const out: Record<number, LeError[]> = {}
    for (const [key, id] of Object.entries(props.errors)) {
      const m = /^lines\.(\d+)(?:\.(\w+))?$/.exec(key)
      if (!m) continue
      ;(out[Number(m[1])] ??= []).push({ col: m[2] ? KC_FIELD_COL[m[2]] : undefined, message: t(id) })
    }
    // A fixed asset holds one thing: an old draft with another quantity says so at its quantity from the
    // start, so the person sees what was wrong (the field is open, the value is there).
    lines.forEach((l, i) => {
      if (isFixedLine(l) && !isFixedQuantity(l.quantity)) {
        const own = out[i] ?? (out[i] = [])
        own.push({ col: KC_FIELD_COL['quantity'], message: t('assets.doc.error.quantityOne') })
      }
    })
    return out
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [props.errors, locale, lines])

  const live = (l: Line): LeError[] => Object.entries(validateKindChangeLine(l)).map(([field, id]) => ({ col: KC_FIELD_COL[field], message: t(id) }))

  /* T-5435: the badge of the card shows the number of the lines the editor shows (a document that was not
   *  touched has no line yet), so the badge and the count of the toolbar are one number. */

  return (
    <DocCard area="lines" title={t('assets.doc.lines')} count={kindChangeSavedLineCount(lines)} data-testid="lines-card">
      {anyPickerTruncated(items, locations, employees, orgUnits) && <TruncatedNotice messageId="assets.pickers.truncated" count={MAX_ROWS} />}
      <LFLinesEditor<Line>
        screenId={KIND_CHANGE_LINES_SCREEN_ID}
        resize={{ id: 'kc-lines-edit', screen: ASSET_DOCUMENTS_LAYOUT_SCREEN, cols: kindChangeColumnSpecs() }}
        lines={lines}
        onChange={props.onChange}
        columns={columns}
        blank={emptyKindChangeLine}
        duplicate={(l) => ({ ...l, inventoryNumber: '' })}
        isBlank={isKindChangeLineBlank}
        max={MAX_KIND_CHANGE_LINES}
        mode={mode}
        onModeChange={setMode}
        errors={errors}
        listError={props.errors['lines'] ? t(props.errors['lines'], { max: MAX_KIND_CHANGE_LINES }) : undefined}
        validateLine={live}
        showErrors={props.showErrors}
        onLineCount={onLineCount}
        searchText={(l) => `${catalog.byId(l.itemId)?.title ?? ''} ${l.inventoryNumber} ${l.assetName} ${l.quantity}`}
        totals={() => ({ col: 'item', node: `${t('assets.doc.lines.total')}: ${lines.length}` })}
      />
    </DocCard>
  )
}
