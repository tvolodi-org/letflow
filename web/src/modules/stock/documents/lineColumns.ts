/** lineColumns — T-1379. The columns of the lines table of a document kind, shared by the view and the editor.
 *  `key` names the cell; the editor and the view each render their own cell for it. */
import type { DocColumn } from '@/components/ui/doc/DocLines'
import type { ColSpec } from '@/components/ui/layout/ColumnResize'
import type { DocKind } from './documentsModel'

/** Layout-screen id of the document screens in the remembered layout (`ui.layout`). */
export const DOCUMENTS_LAYOUT_SCREEN = 'stock.documents'

/** `currency` is the tenant currency code (REQ-828); the price and value headers carry it, or nothing while unknown. */
export function lineColumns(kind: DocKind | 'quick_count', t: (id: string) => string, currency = ''): DocColumn[] {
  const withCur = (label: string) => (currency === '' ? label : `${label}, ${currency}`)
  const cols: DocColumn[] = [
    { key: 'item', label: t('stock.col.item'), colId: 'item' },
    { key: 'lot', label: t('stock.col.lot'), colId: 'lot' },
    { key: 'quantity', label: `${t('stock.col.quantity')}, ${t('stock.col.unit').toLowerCase()}`, num: true, cls: 'qty', colId: 'qty' },
  ]
  if (kind === 'quick_count') {
    // REQ-854 AC1: a quick count shows the book quantity, the counted quantity and the difference, not one quantity.
    // The unit is in each cell ("7 pcs"), so the headers stay short enough for the narrow detail panel.
    return [
      cols[0]!,
      cols[1]!,
      { key: 'bookQuantity', label: t('stock.doc.field.bookQuantity'), num: true, cls: 'qty', colId: 'book' },
      { key: 'countedQuantity', label: t('stock.doc.field.countedQuantity'), num: true, cls: 'qty', colId: 'counted' },
      { key: 'difference', label: t('stock.doc.field.difference'), num: true, cls: 'qty', colId: 'diff' },
    ]
  }
  if (kind === 'inspection') {
    // T-3454: the lines of an inspection are the lines of the receipt it names: the quantity received and the
    // damaged one. Both are read-only in the view (the numbers were written on the form).
    return [
      cols[0]!,
      cols[1]!,
      { key: 'receivedQuantity', label: t('stock.doc.inspection.receivedQuantity'), num: true, cls: 'qty', colId: 'received' },
      { key: 'damagedQuantity', label: t('stock.doc.inspection.damagedQuantity'), num: true, cls: 'qty', colId: 'damaged' },
    ]
  }
  if (kind === 'opening') {
    // The released CSS gives item and lot 29% + 22% of a fixed-layout table and has no width rule for the opening
    // columns, which would collapse to zero. Without a rule the five text columns share the free width equally.
    // Recorded for R7 in design-notes.md.
    cols[0] = { ...cols[0], cls: 'open-item' }
    cols[1] = { ...cols[1], cls: 'open-lot' }
    cols.push(
      { key: 'location', label: t('stock.col.location'), cls: 'loc' },
      { key: 'responsible', label: t('stock.col.responsible') },
      { key: 'receivedOn', label: t('stock.doc.field.receivedOnReal') },
    )
  }
  if (kind === 'receipt' || kind === 'opening') {
    cols.push(
      { key: 'unitPrice', label: withCur(t('stock.doc.field.unitPrice')), num: true, cls: 'price', colId: 'price' },
      { key: 'lineValue', label: withCur(t('stock.doc.field.lineValue')), num: true, cls: 'value', colId: 'value' },
    )
  }
  return cols
}

/** Default widths (percent of the table) and smallest widths (px) of the resizable columns, the design's WEIGHT table.
 *  The last column of the kind is the flexible one (its percent is ignored). Opening has no resizable columns. */
const WEIGHT: Record<string, { w: number; min: number }> = {
  item: { w: 29, min: 140 },
  lot: { w: 22, min: 110 },
  qty: { w: 12, min: 80 },
  book: { w: 22, min: 84 },
  counted: { w: 18, min: 72 },
  diff: { w: 16, min: 72 },
  price: { w: 13, min: 80 },
  value: { w: 14, min: 80 },
  received: { w: 22, min: 84 },
  damaged: { w: 22, min: 84 },
}

export function lineColumnSpecs(kind: DocKind | 'quick_count'): ColSpec[] {
  if (kind === 'opening') return []
  if (kind === 'quick_count') {
    // Item and lot are narrower here than on the other documents, so five columns fit the detail panel.
    const narrow: Record<string, { w: number; min: number }> = { item: { w: 24, min: 96 }, lot: { w: 12, min: 56 } }
    return ['item', 'lot', 'book', 'counted', 'diff'].map((id) => ({ id, ...(narrow[id] ?? WEIGHT[id]!) }))
  }
  if (kind === 'inspection') {
    // T-3454: four columns, the same narrow item and lot as the quick count.
    const narrow: Record<string, { w: number; min: number }> = { item: { w: 24, min: 96 }, lot: { w: 12, min: 56 } }
    return ['item', 'lot', 'received', 'damaged'].map((id) => ({ id, ...(narrow[id] ?? WEIGHT[id]!) }))
  }
  const ids = ['item', 'lot', 'qty', ...(kind === 'receipt' ? ['price', 'value'] : [])]
  return ids.map((id) => ({ id, ...WEIGHT[id]! }))
}
