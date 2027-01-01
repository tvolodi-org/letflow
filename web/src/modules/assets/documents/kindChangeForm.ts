/** kindChangeForm — T-1336 / C16. Pure model of the lines of a change of kind document (REQ-759): a stock side (item,
 *  unit, lot, quantity, location, responsible) that leaves the stock register and an asset side (kind, inventory
 *  number, name, department, location, holder, user) that enters the asset register. Checks mirror the server so the user
 *  is told early; the server stays the authority. A PUT replaces the whole line list, so every loaded value is sent
 *  back. `asset_card_id` is server-set and is never part of a body. */
import type { AssetDocumentLine } from './assetDocuments.api'
import { isDecimalAboveZero, trimZeros } from './documentForm'

export const TARGET_KINDS = ['low_value', 'fixed'] as const
export type TargetKind = (typeof TARGET_KINDS)[number]

/** A fixed asset is one thing: its line holds one, and the server refuses any other quantity
 *  (`quantity_invalid`, `kind_change_checks.ex`). */
export const FIXED_TARGET_KIND = 'fixed'

/** The quantity of a fixed line is 1 (the server's own text of the check). */
export const isFixedQuantity = (q: string): boolean => /^1(\.0+)?$/.test(q.trim())

/** The line is a fixed asset (the target kind of the asset side). */
export const isFixedLine = (l: KindChangeLine): boolean => l.targetKind === FIXED_TARGET_KIND

/** The quantity field of a fixed line is read-only only while it holds 1: an old draft with another
 *  quantity opens with its value, the field open and the refusal text at it, so the person sees what
 *  was wrong. */
export const fixedQuantityReadOnly = (l: KindChangeLine): boolean => isFixedLine(l) && isFixedQuantity(l.quantity)

/** The line when its target kind changes: a line that becomes a fixed asset holds one thing. */
export const withTargetKind = (l: KindChangeLine, kind: string): KindChangeLine =>
  kind === FIXED_TARGET_KIND && !isFixedQuantity(l.quantity) ? { ...l, targetKind: kind, quantity: '1' } : { ...l, targetKind: kind }

export const INVENTORY_NUMBER_MAX = 64
export const ASSET_NAME_MAX = 200

export interface KindChangeLine {
  itemId: string
  uomId: string
  lotId: string
  quantity: string
  stockLocationId: string
  stockResponsibleId: string
  targetKind: string
  inventoryNumber: string
  assetName: string
  assetOrgUnitId: string
  assetLocationId: string
  materialResponsibleId: string
  actualUserId: string
}

export const emptyKindChangeLine = (): KindChangeLine => ({
  itemId: '', uomId: '', lotId: '', quantity: '1', stockLocationId: '', stockResponsibleId: '',
  targetKind: 'low_value', inventoryNumber: '', assetName: '', assetOrgUnitId: '', assetLocationId: '',
  materialResponsibleId: '', actualUserId: '',
})

/** Body key by form field (the order of `Kinds.@kind_change_line_keys`). */
const BODY_KEYS: ReadonlyArray<readonly [keyof KindChangeLine, string, boolean]> = [
  ['itemId', 'catalog_item_id', true],
  ['uomId', 'catalog_uom_id', true],
  ['lotId', 'catalog_lot_id', false],
  ['quantity', 'quantity', true],
  ['stockLocationId', 'stock_location_id', true],
  ['stockResponsibleId', 'stock_responsible_id', true],
  ['targetKind', 'target_kind', true],
  ['assetOrgUnitId', 'asset_org_unit_id', false],
  ['assetLocationId', 'asset_location_id', true],
  ['materialResponsibleId', 'material_responsible_id', true],
  ['actualUserId', 'actual_user_id', false],
  ['inventoryNumber', 'inventory_number', true],
  ['assetName', 'asset_name', true],
]

/** Body key of a form field -> form field (for placing a refusal that names a field). */
const FIELD_BY_BODY_KEY: Record<string, keyof KindChangeLine> = Object.fromEntries(BODY_KEYS.map(([f, k]) => [k, f]))

/** Message ids of one line by field. Required fields use `field_required`; the rest have their own text. */
export function validateKindChangeLine(l: KindChangeLine): Record<string, string> {
  const out: Record<string, string> = {}
  const required = 'assets.doc.error.field_required'
  for (const [field, , must] of BODY_KEYS) {
    if (must && l[field].trim() === '' && field !== 'quantity') out[field] = required
  }
  const q = l.quantity.trim()
  if (q === '') out['quantity'] = 'assets.doc.error.quantityRequired'
  else if (!isDecimalAboveZero(q)) out['quantity'] = 'assets.doc.error.quantity_invalid'
  else if (l.targetKind === FIXED_TARGET_KIND) {
    if (!isFixedQuantity(q)) out['quantity'] = 'assets.doc.error.quantityOne'
  } else if (!/^[0-9]+(\.0+)?$/.test(q)) out['quantity'] = 'assets.doc.error.quantityWhole'
  if (l.targetKind !== '' && !(TARGET_KINDS as readonly string[]).includes(l.targetKind)) out['targetKind'] = 'assets.doc.error.field_invalid'
  if (l.inventoryNumber.trim().length > INVENTORY_NUMBER_MAX) out['inventoryNumber'] = 'assets.doc.error.field_invalid'
  if (l.assetName.trim().length > ASSET_NAME_MAX) out['assetName'] = 'assets.doc.error.field_invalid'
  return out
}

/** Errors of the line list by key `lines.<i>.<field>`, including a repeated inventory number inside the document. */
export function validateKindChangeLines(lines: readonly KindChangeLine[]): Record<string, string> {
  const errors: Record<string, string> = {}
  const seen = new Set<string>()
  lines.forEach((l, i) => {
    for (const [field, id] of Object.entries(validateKindChangeLine(l))) errors[`lines.${i}.${field}`] = id
    const n = l.inventoryNumber.trim()
    if (n !== '') {
      if (seen.has(n)) errors[`lines.${i}.inventoryNumber`] = 'assets.doc.error.inventory_number_taken'
      seen.add(n)
    }
  })
  return errors
}

/** The `lines` of the request body: every key trimmed; an empty optional key is left out (the server reads it as
 *  cleared or defaulted); never `asset_card_id`. The department of the asset follows the department of the document
 *  when the line does not name one: it is read at the moment of the save, so a header changed before the save is
 *  followed (the server stores the value that is sent, and would keep the old one of an earlier save). */
export function buildKindChangeLines(lines: readonly KindChangeLine[], headerOrgUnitId = ''): Record<string, string>[] {
  const header = headerOrgUnitId.trim()
  return lines.map((l) => {
    const out: Record<string, string> = {}
    for (const [field, key, must] of BODY_KEYS) {
      const v = l[field].trim()
      if (must || v !== '') out[key] = v
    }
    if (header !== '' && out['asset_org_unit_id'] === undefined) out['asset_org_unit_id'] = header
    return out
  })
}

const s = (v: string | null | undefined): string => v ?? ''

/** The form lines of a loaded draft (every value, so a PUT does not clear any). A line whose department is the
 *  department of the document shows the empty choice ("Same as the document") again, not a copied name. */
export function kindChangeLinesFromDocument(lines: readonly AssetDocumentLine[], docOrgUnitId = ''): KindChangeLine[] {
  const header = s(docOrgUnitId)
  return [...lines]
    .sort((a, b) => a.line_no - b.line_no)
    .map((l) => ({
      itemId: s(l.catalog_item_id),
      uomId: s(l.catalog_uom_id),
      lotId: s(l.catalog_lot_id),
      quantity: trimZeros(s(l.quantity)),
      stockLocationId: s(l.stock_location_id),
      stockResponsibleId: s(l.stock_responsible_id),
      targetKind: s(l.target_kind) || 'low_value',
      inventoryNumber: s(l.inventory_number),
      assetName: s(l.asset_name),
      assetOrgUnitId: s(l.asset_org_unit_id) === header ? '' : s(l.asset_org_unit_id),
      assetLocationId: s(l.asset_location_id),
      materialResponsibleId: s(l.material_responsible_id),
      actualUserId: s(l.actual_user_id),
    }))
}

/** Where a refusal lands: `{ field }` is the form field of the line (undefined = the whole line). `not_linked` names
 *  the side: stock -> the stock location, asset -> the asset location. */
export function kindChangeRefusalField(reason: string | undefined, field: string | undefined, side: string | undefined): string | undefined {
  if (field !== undefined && FIELD_BY_BODY_KEY[field]) return FIELD_BY_BODY_KEY[field]
  switch (reason) {
    case 'not_linked': return side === 'asset' ? 'assetLocationId' : 'stockLocationId'
    case 'item_not_active': return 'itemId'
    // The item is tracked by serial number: the refusal is about the item, not about its lot.
    case 'tracking_policy_not_supported': return 'itemId'
    case 'unit_not_valid': return 'uomId'
    case 'lot_not_valid':
    case 'lot_required':
    case 'lot_not_allowed':
    case 'lot_expiry_missing':
    case 'tracking_invalid': return 'lotId'
    case 'location_not_active': return 'stockLocationId'
    case 'quantity_invalid': return 'quantity'
    // There is not enough of the item at the place: the quantity of the line is what is too big.
    case 'insufficient_stock': return 'quantity'
    case 'inventory_number_taken': return 'inventoryNumber'
    default: return undefined
  }
}
