/** documentsModel — GH 3769 / REQ-722. Pure logic of the stock document screens: kinds, states and reasons, the form
 *  state and the exact request body, the checks done before sending, tenant-time-zone conversion, the action matrix
 *  and the mapping of a refusal to a message id.
 *
 *  Assumptions (owner may change at GATE B): buttons by permission atom and state; the tenant time zone is the
 *  constant of the register screens; a line's unit is the item's base unit; cancel needs a typed reason. */
import { STOCK_TIME_ZONE } from '../register/stockRegisterModel'
import { STOCK_POST, STOCK_REVERSE } from '../stockPermissions'
import type { DocumentLine, StockDocument } from './documents.api'
import { formatDateTimeInZone } from '@/i18n/format'
import { roundDecimalText } from '@/lib/formatQuantity'

export const DOC_KINDS = ['receipt', 'issue', 'write_off', 'transfer', 'hand_over', 'return', 'opening', 'inspection'] as const
export type DocKind = (typeof DOC_KINDS)[number]
/** REQ-723: kinds with a from side and a to side. */
export const TWO_SIDE_KINDS = ['transfer', 'hand_over', 'return'] as const
export const isTwoSide = (kind: string): boolean => (TWO_SIDE_KINDS as readonly string[]).includes(kind)
/** REQ-725: the opening balance kind (no event time, location and responsible per line, real receipt date per line). */
export const isOpening = (kind: string): boolean => kind === 'opening'
/** T-3454 (owner D-222 option B): the inspection of one issued receipt. It is saved and issued by its own route
 *  (`POST /inspections`), so it has its own body (`buildInspectionBody`) and its own form (the receipt picker and
 *  one damaged quantity per receipt line); the standard document body is never sent for it. */
export const isInspection = (kind: string): boolean => kind === 'inspection'
/** T-3454: the kinds the caller may create. The standard kinds need `StockPost`. The inspection is created by its
 *  own form (`POST /inspections`, its own atom `StockInspect`), so it is not one of these. */
export const creatableKinds = (can: (atom: string) => boolean): DocKind[] =>
  DOC_KINDS.filter((k) => k !== 'inspection' && can(STOCK_POST))
export const DOC_STATES = ['draft', 'issued', 'posted', 'reversed', 'cancelled'] as const
/** States a document may be shown in: DOC_STATES plus `confirmed` (GH 4873), the state of a quick count whose
 *  counted quantity equals the book. It is derived by the server, is not a list filter value and is never posted. */
export const DISPLAY_STATES = [...DOC_STATES, 'confirmed'] as const
export const WRITE_OFF_REASONS = ['lost', 'damaged', 'used_up', 'other'] as const
export const REVERSE_REASONS = ['wrong_document', 'wrong_quantity', 'wrong_master_data', 'other'] as const
/** Mirrors `Shape.max_lines` of the server (1000, REQ-774): the one web declaration of the line cap. */
export const MAX_LINES = 1000
export const TEXT_MAX = 500
export const REF_MAX = 200

/** The reasons of REQ-712..715 the screens show (criterion 5 of REQ-722). */
export const DOC_REASONS = [
  'unknown_kind', 'field_not_allowed', 'field_required', 'lines_count', 'quantity_invalid', 'price_invalid',
  'reason_invalid', 'document_not_draft', 'not_linked', 'employee_not_active', 'counterparty_not_active',
  'unit_not_valid', 'lot_not_valid', 'lot_required', 'lot_not_allowed', 'lot_expiry_missing',
  'tracking_policy_not_supported', 'received_on_after_event', 'event_time_too_old', 'event_time_in_future',
  'busy', 'posting_pending', 'document_posted', 'document_cancelled', 'document_not_posted', 'document_reversed',
  'reversal_pending', 'document_not_issued', 'received_on_in_future', 'external_ref_pair', 'external_ref_taken',
] as const
/** Real answers of main that the entry does not list (assumption: shown with their own message too).
 *  idempotency_key_reuse (REQ-848): the server refused because the same key was sent with a different body. */
export const DOC_EXTRA_REASONS = ['field_invalid', 'event_time_invalid', 'definition_not_active', 'posting_inconsistent', 'idempotency_key_reuse'] as const
/** REQ-721/723: the two sides of a transfer, hand over or return are the same on every field (client check, also a server answer). */
export const DOC_SIDE_REASONS = ['sides_equal'] as const
/** T-3454: the refusals of the inspection route (the shape reasons are the shared ones above). */
export const INSPECTION_REASONS = [
  'receipt_not_found', 'receipt_not_issued', 'receipt_already_inspected', 'line_not_in_receipt',
  'lines_incomplete', 'damaged_exceeds_received', 'line_duplicate',
] as const
const ALL_REASONS: readonly string[] = [...DOC_REASONS, ...DOC_EXTRA_REASONS, ...DOC_SIDE_REASONS, ...INSPECTION_REASONS]

// ---- refusals ----------------------------------------------------------------------------------------------

export interface DocumentsErrorInfo {
  status?: number
  reason?: string
  field?: string
  lineNo?: number
  /** REQ-721 criterion 3: which side (`from` or `to`) a not_linked / employee_not_active refusal names. */
  side?: 'from' | 'to'
}

/** The reason, field and line number of a refusal (RFC 9457 members arrive in ApiError.details). */
export function documentErrorInfo(err: unknown): DocumentsErrorInfo {
  const e = err as { status?: unknown; details?: Record<string, unknown> } | null | undefined
  const info: DocumentsErrorInfo = {}
  if (e && typeof e === 'object') {
    if (typeof e.status === 'number') info.status = e.status
    const d = e.details
    if (d && typeof d === 'object') {
      if (typeof d['reason'] === 'string') info.reason = d['reason']
      if (typeof d['field'] === 'string') info.field = d['field']
      if (typeof d['line_no'] === 'number') info.lineNo = d['line_no']
      if (d['side'] === 'from' || d['side'] === 'to') info.side = d['side']
    }
  }
  return info
}

export function documentErrorMessageId(err: unknown): string {
  const info = documentErrorInfo(err)
  if (info.status === 403) return 'stock.doc.error.forbidden'
  if (info.status === 404) return 'stock.doc.error.notFound'
  if (info.reason !== undefined && ALL_REASONS.includes(info.reason)) return `stock.doc.error.${info.reason}`
  if (info.reason === 'invalid_filter') return 'stock.doc.error.invalid_filter'
  if (info.status === 422 || info.status === 409) return 'stock.doc.error.unknown'
  return 'stock.doc.error.generic'
}

export const PRINT_KINDS = ['receipt', 'issue', 'write_off', 'transfer', 'hand_over', 'return'] as const
export const PRINT_STATES = ['issued', 'posted', 'reversed'] as const
export const PRINT_REASONS = [
  'document_not_issued', 'print_not_available', 'print_unsupported_character', 'invalid_lang', 'invalid_form', 'invalid_format', 'card_too_long',
  'sheet_too_long', 'invalid_period', 'period_in_future',
] as const

/** The PDF exists for every issued stock kind except opening. */
export function documentPrintable(doc: { kind: string; state: string }): boolean {
  return (PRINT_KINDS as readonly string[]).includes(doc.kind) && (PRINT_STATES as readonly string[]).includes(doc.state)
}

/** Message id of a refused print: its own 422 reason, 404 not found, anything else (403 included) the generic message. */
export function printErrorMessageId(err: unknown): string {
  const info = documentErrorInfo(err)
  if (info.status === 422 && info.reason !== undefined && (PRINT_REASONS as readonly string[]).includes(info.reason)) return `stock.doc.print.reason.${info.reason}`
  if (info.status === 404) return 'stock.doc.error.notFound'
  return 'stock.doc.error.generic'
}

// ---- numbers -----------------------------------------------------------------------------------------------

/** The server's quantity text: up to 15 integer digits, up to 9 decimals, no sign, no exponent, no leading zeros. */
const DECIMAL = /^(0|[1-9][0-9]{0,14})(\.[0-9]{1,9})?$/
export const isDecimalNonNegative = (v: string): boolean => DECIMAL.test(v)
export const isDecimalAboveZero = (v: string): boolean => DECIMAL.test(v) && /[1-9]/.test(v)

// ---- time zone ---------------------------------------------------------------------------------------------

function offsetMinutes(ms: number, tz: string): number {
  const parts = new Intl.DateTimeFormat('en', {
    timeZone: tz, hourCycle: 'h23', year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', minute: '2-digit', second: '2-digit',
  }).formatToParts(new Date(ms))
  const g = (t: string) => Number(parts.find((p) => p.type === t)?.value)
  const asUtc = Date.UTC(g('year'), g('month') - 1, g('day'), g('hour'), g('minute'), g('second'))
  return Math.round((asUtc - Math.floor(ms / 1000) * 1000) / 60000)
}

function pad(n: number): string {
  return String(Math.abs(n)).padStart(2, '0')
}

/** `2026-11-04T10:00` in the tenant zone -> ISO 8601 with that zone's offset (`2026-11-04T10:00:00+05:00`). */
export function zonedLocalToIso(local: string, tz: string = STOCK_TIME_ZONE): string | null {
  const m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})$/.exec(local)
  if (!m) return null
  const asUtc = Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5])
  let off = offsetMinutes(asUtc, tz)
  off = offsetMinutes(asUtc - off * 60000, tz)
  const sign = off < 0 ? '-' : '+'
  return `${m[1]}-${m[2]}-${m[3]}T${m[4]}:${m[5]}:00${sign}${pad(Math.trunc(off / 60))}:${pad(off % 60)}`
}

/** An ISO instant -> `YYYY-MM-DDTHH:mm` in the tenant zone (the value of a datetime-local input). */
export function isoToZonedLocal(iso: string | null | undefined, tz: string = STOCK_TIME_ZONE): string {
  if (!iso) return ''
  const ms = Date.parse(iso)
  if (Number.isNaN(ms)) return ''
  const d = new Date(ms + offsetMinutes(ms, tz) * 60000)
  return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}T${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())}`
}

export function nowZonedLocal(tz: string = STOCK_TIME_ZONE): string {
  return isoToZonedLocal(new Date().toISOString(), tz)
}

export function formatEventTime(iso: string | null | undefined, locale: string, dash: string, tz: string = STOCK_TIME_ZONE): string {
  if (!iso) return dash
  return formatDateTimeInZone(iso, { timeZone: tz, locale })
}

// ---- actions -----------------------------------------------------------------------------------------------

export interface DocActions {
  edit: boolean
  discard: boolean
  issue: boolean
  retry: boolean
  cancel: boolean
  reverse: boolean
  /** The text that posting waits for the post task (shown to any reader of an issued document). */
  waiting: boolean
}

/** Buttons by state and by the access atom of the route (convenience only: the server enforces). */
export function actionsFor(state: string, can: (atom: string) => boolean, kind: string = 'receipt'): DocActions {
  const post = can(STOCK_POST)
  const rev = can(STOCK_REVERSE)
  const editable = (DOC_KINDS as readonly string[]).includes(kind)
  // T-3454: an inspection posts nothing itself (its issue starts the composite `stock_receive_inspect`,
  // which posts the inspected receipt, T-3096). It is saved and issued in one call, so there is
  // nothing to issue, post or reverse on it (the post route refuses it `document_not_postable`). It can be
  // cancelled (`StockReverse`, the cancel route): the cancellation frees the receipt for a new inspection.
  if (isInspection(kind)) {
    return { edit: false, discard: false, issue: false, retry: false, cancel: state === 'issued' && rev, reverse: false, waiting: false }
  }
  return {
    edit: state === 'draft' && post && editable,
    discard: state === 'draft' && post,
    issue: state === 'draft' && post,
    retry: state === 'issued' && post,
    cancel: (state === 'issued' || state === 'reversed') && rev,
    reverse: state === 'posted' && rev,
    waiting: state === 'issued',
  }
}

/** Reason dialog check (reverse and cancel): a message id or null. */
export function reasonTextError(code: string, text: string): string | null {
  if (code === 'other' && text.trim() === '') return 'stock.doc.error.reasonTextRequired'
  if (text.length > TEXT_MAX) return 'stock.doc.error.textTooLong'
  return null
}

// ---- form --------------------------------------------------------------------------------------------------

export interface LineForm {
  itemId: string
  uomId: string
  lotId: string
  quantity: string
  unitPrice: string
  lineValue: string
  /** Opening balance only (REQ-725): per-line location, responsible and real receipt date. */
  locationId: string
  responsibleId: string
  receivedOn: string
  /** Opening balance: the pair an xlsx import set on the line. Not shown; carried and sent back, because a PUT
   *  replaces every value of a line (Documents.update_line!). */
  externalRefSystem: string
  externalRefId: string
  /** Quick count only (REQ-854), read-only: book, counted and difference as the server answers them. */
  bookQuantity?: string
  countedQuantity?: string
  difference?: string
  /** Inspection only (T-3454), read-only: the quantity the receipt was issued with and the damaged one. */
  receivedQuantity?: string
  damagedQuantity?: string
}
export interface SideForm {
  orgUnitId: string
  locationId: string
  responsibleId: string
}
export const emptySide = (): SideForm => ({ orgUnitId: '', locationId: '', responsibleId: '' })
export interface FormState {
  kind: DocKind
  eventTime: string
  /** Two-side kinds only (REQ-723); the one-side fields below stay empty for them. */
  from: SideForm
  to: SideForm
  orgUnitId: string
  locationId: string
  responsibleId: string
  counterpartyId: string
  note: string
  supplierRef: string
  receivedOn: string
  reasonCode: string
  reasonText: string
  /** Opening balance only: the external reference pair an xlsx import (REQ-727) names the draft by. */
  externalRefSystem: string
  externalRefId: string
  lines: LineForm[]
}

export const emptyLine = (): LineForm => ({ itemId: '', uomId: '', lotId: '', quantity: '', unitPrice: '', lineValue: '', locationId: '', responsibleId: '', receivedOn: '', externalRefSystem: '', externalRefId: '', bookQuantity: '', countedQuantity: '', difference: '' })

export function emptyForm(kind: DocKind, eventTime: string = nowZonedLocal()): FormState {
  return {
    kind, eventTime, from: emptySide(), to: emptySide(), orgUnitId: '', locationId: '', responsibleId: '', counterpartyId: '', note: '',
    // T-3533: a new receipt proposes the day of its event time (today) as the receive date.
    supplierRef: '', receivedOn: kind === 'receipt' ? eventTime.slice(0, 10) : '', reasonCode: '', reasonText: '', externalRefSystem: '', externalRefId: '', lines: [emptyLine()],
  }
}

const s = (v: string | null | undefined): string => v ?? ''

/** Decimal text for an input: the server sends 9 decimals; only trailing zeros go (no rounding, so a save keeps the value). */
export function editDecimal(v: string | null | undefined): string {
  const t = (v ?? '').trim()
  return t === '' ? '' : (roundDecimalText(t, 9) ?? t)
}

export function lineFromDocument(l: DocumentLine): LineForm {
  return {
    itemId: s(l.catalog_item_id), uomId: s(l.catalog_uom_id), lotId: s(l.catalog_lot_id),
    quantity: editDecimal(l.quantity), unitPrice: editDecimal(l.unit_price), lineValue: editDecimal(l.line_value),
    locationId: s(l.location_id), responsibleId: s(l.responsible_id), receivedOn: s(l.received_on),
    externalRefSystem: s(l.external_ref_system), externalRefId: s(l.external_ref_id),
    bookQuantity: editDecimal(l.book_quantity), countedQuantity: editDecimal(l.counted_quantity), difference: editDecimal(l.difference),
    receivedQuantity: editDecimal(l.received_quantity), damagedQuantity: editDecimal(l.damaged_quantity),
  }
}

/** The ids of the From side and the To side of a two-side document (header columns per kind, REQ-721 criterion 1). */
export function sidesOf(doc: StockDocument): { from: SideForm; to: SideForm } {
  if (doc.kind === 'return') {
    return {
      from: { orgUnitId: s(doc.from_org_unit_id), locationId: s(doc.from_location_id), responsibleId: s(doc.from_responsible_id) },
      to: { orgUnitId: s(doc.org_unit_id), locationId: s(doc.to_location_id), responsibleId: s(doc.to_responsible_id) },
    }
  }
  return {
    from: { orgUnitId: s(doc.org_unit_id), locationId: s(doc.from_location_id), responsibleId: s(doc.from_responsible_id) },
    to: { orgUnitId: s(doc.to_org_unit_id), locationId: s(doc.to_location_id), responsibleId: s(doc.to_responsible_id) },
  }
}

export function formFromDocument(doc: StockDocument): FormState {
  const kind = (DOC_KINDS as readonly string[]).includes(doc.kind) ? (doc.kind as DocKind) : 'receipt'
  const lines = [...doc.lines].sort((a, b) => a.line_no - b.line_no).map(lineFromDocument)
  const sides = isTwoSide(kind) ? sidesOf(doc) : { from: emptySide(), to: emptySide() }
  return {
    kind,
    eventTime: isoToZonedLocal(doc.event_time),
    ...sides,
    orgUnitId: s(doc.org_unit_id), locationId: s(doc.location_id), responsibleId: s(doc.responsible_id),
    counterpartyId: s(doc.counterparty_id), note: s(doc.note),
    supplierRef: s(doc.supplier_document_ref), receivedOn: s(doc.received_on),
    reasonCode: s(doc.reason_code), reasonText: s(doc.reason_text),
    externalRefSystem: s(doc.external_ref_system), externalRefId: s(doc.external_ref_id),
    lines: lines.length > 0 ? lines : [emptyLine()],
  }
}

/** Header fields shown per kind (the form and the tests read the same table). */
export function headerFields(kind: DocKind): string[] {
  if (isInspection(kind)) return ['receiptId', 'note']
  if (isOpening(kind)) return ['orgUnitId', 'note', 'externalRefSystem', 'externalRefId']
  if (isTwoSide(kind)) {
    return ['eventTime', 'note', ...['from', 'to'].flatMap((x) => ['orgUnitId', 'locationId', 'responsibleId'].map((k) => `${x}.${k}`))]
  }
  const base = ['eventTime', 'orgUnitId', 'locationId', 'responsibleId', 'note']
  if (kind === 'receipt') return [...base, 'counterpartyId', 'supplierRef', 'receivedOn']
  if (kind === 'write_off') return [...base, 'reasonCode', 'reasonText']
  return [...base, 'reasonText']
}

export interface FormCheck {
  /** Keys: `header.<field>`, `lines`, `lines.<i>.<field>`; values are message ids. */
  errors: Record<string, string>
}

/** The checks of one line (field -> message id). Shared by the whole-form validation and the lines editor, which shows them
 *  per line while the user types. */
export function validateLine(kind: DocKind, l: LineForm): Record<string, string> {
  const errors: Record<string, string> = {}
  // T-3454: the lines of an inspection come from the receipt and are never edited; their check is the
  // damaged quantity against the received one (`validateInspection`).
  if (isInspection(kind)) return errors
  const opening = isOpening(kind)
  if (l.itemId === '') errors['itemId'] = 'stock.doc.error.field_required'
  else if (l.uomId === '') errors['itemId'] = 'stock.doc.error.unit_not_valid'
  if (!isDecimalAboveZero(l.quantity)) errors['quantity'] = 'stock.doc.error.quantity_invalid'
  if (opening) {
    if (l.locationId === '') errors['locationId'] = 'stock.doc.error.field_required'
    if (l.responsibleId === '') errors['responsibleId'] = 'stock.doc.error.field_required'
    if (!/^\d{4}-\d{2}-\d{2}$/.test(l.receivedOn)) errors['receivedOn'] = 'stock.doc.error.field_required'
    else if (l.receivedOn > nowZonedLocal().slice(0, 10)) errors['receivedOn'] = 'stock.doc.error.received_on_in_future'
  }
  if (kind === 'receipt' || opening) {
    if (l.unitPrice !== '' && !isDecimalNonNegative(l.unitPrice)) errors['unitPrice'] = 'stock.doc.error.price_invalid'
    if (l.lineValue !== '' && !isDecimalNonNegative(l.lineValue)) errors['lineValue'] = 'stock.doc.error.price_invalid'
  }
  return errors
}

export function validateForm(f: FormState): FormCheck {
  const errors: Record<string, string> = {}
  const req = (key: string, v: string) => {
    if (v.trim() === '') errors[`header.${key}`] = 'stock.doc.error.field_required'
  }
  const two = isTwoSide(f.kind)
  const opening = isOpening(f.kind)
  if (!opening && zonedLocalToIso(f.eventTime) === null) errors['header.eventTime'] = 'stock.doc.error.field_required'
  if (opening) {
    req('orgUnitId', f.orgUnitId)
    // server @ref_max is 128; the pair is both-or-neither (OpeningShape)
    if ((f.externalRefSystem.trim() === '') !== (f.externalRefId.trim() === '')) errors['header.externalRefId'] = 'stock.doc.error.external_ref_pair'
    else if (f.externalRefSystem.length > 128 || f.externalRefId.length > 128) errors['header.externalRefId'] = 'stock.doc.error.textTooLong'
  } else if (two) {
    for (const side of ['from', 'to'] as const) {
      for (const k of ['orgUnitId', 'locationId', 'responsibleId'] as const) {
        if (f[side][k].trim() === '') errors[`side.${side}.${k}`] = 'stock.doc.error.field_required'
      }
    }
    const { from, to } = f
    if (
      from.orgUnitId !== '' && from.orgUnitId === to.orgUnitId && from.locationId === to.locationId &&
      from.responsibleId === to.responsibleId
    ) {
      errors['sides'] = 'stock.doc.error.sides_equal'
    }
  } else {
    req('orgUnitId', f.orgUnitId)
    req('locationId', f.locationId)
    req('responsibleId', f.responsibleId)
  }
  if (f.note.length > TEXT_MAX) errors['header.note'] = 'stock.doc.error.textTooLong'
  if (f.kind === 'receipt') {
    if (f.supplierRef.length > REF_MAX) errors['header.supplierRef'] = 'stock.doc.error.textTooLong'
    if (f.receivedOn !== '' && f.eventTime.length >= 10 && f.receivedOn > f.eventTime.slice(0, 10)) {
      errors['header.receivedOn'] = 'stock.doc.error.received_on_after_event'
    }
  }
  if (f.kind === 'write_off') {
    if (!(WRITE_OFF_REASONS as readonly string[]).includes(f.reasonCode)) errors['header.reasonCode'] = 'stock.doc.error.field_required'
    else if (f.reasonCode === 'other' && f.reasonText.trim() === '') errors['header.reasonText'] = 'stock.doc.error.reasonTextRequired'
  }
  if (!two && !opening && f.kind !== 'receipt' && f.reasonText.length > TEXT_MAX) errors['header.reasonText'] = 'stock.doc.error.textTooLong'
  if (f.lines.length < 1 || f.lines.length > MAX_LINES) errors['lines'] = 'stock.doc.error.lines_count'
  f.lines.forEach((l, i) => {
    for (const [field, id] of Object.entries(validateLine(f.kind, l))) errors[`lines.${i}.${field}`] = id
  })
  return { errors }
}

/** The exact body of a create (POST) and of an edit (PUT): `kind`, the whole header, the whole line list; an empty
 *  optional value is left out; nothing the server sets (line_id, line_no, header_id, number, state). */
export function buildBody(f: FormState): Record<string, unknown> {
  // T-3454: the inspection is saved and issued by its own route with its own body (`buildInspectionBody`).
  // The standard document body is never sent for it; the kind alone would be refused `unknown_kind`.
  if (isInspection(f.kind)) return { kind: f.kind }
  const two = isTwoSide(f.kind)
  const opening = isOpening(f.kind)
  const body: Record<string, unknown> = { kind: f.kind }
  const opt = (key: string, v: string) => {
    if (v.trim() !== '') body[key] = v
  }
  if (!opening) body['event_time'] = zonedLocalToIso(f.eventTime)
  if (opening) {
    body['org_unit_id'] = f.orgUnitId
    opt('external_ref_system', f.externalRefSystem)
    opt('external_ref_id', f.externalRefId)
  } else if (two) {
    const { from, to } = f
    if (f.kind === 'return') body['from_org_unit_id'] = from.orgUnitId
    else body['org_unit_id'] = from.orgUnitId
    body['from_location_id'] = from.locationId
    body['from_responsible_id'] = from.responsibleId
    if (f.kind === 'return') body['org_unit_id'] = to.orgUnitId
    else body['to_org_unit_id'] = to.orgUnitId
    body['to_location_id'] = to.locationId
    body['to_responsible_id'] = to.responsibleId
  } else {
    body['org_unit_id'] = f.orgUnitId
    body['location_id'] = f.locationId
    body['responsible_id'] = f.responsibleId
  }
  opt('note', f.note)
  if (two || opening) {
    // no reason, counterparty, price or value on these kinds (the server answers field_not_allowed)
  } else if (f.kind === 'receipt') {
    opt('counterparty_id', f.counterpartyId)
    opt('supplier_document_ref', f.supplierRef)
    opt('received_on', f.receivedOn)
  } else {
    if (f.kind === 'write_off') body['reason_code'] = f.reasonCode
    opt('reason_text', f.reasonText)
  }
  body['lines'] = f.lines.map((l) => {
    const line: Record<string, unknown> = {
      catalog_item_id: l.itemId,
      catalog_uom_id: l.uomId,
      quantity: l.quantity,
    }
    if (l.lotId !== '') line['catalog_lot_id'] = l.lotId
    if (opening) {
      line['location_id'] = l.locationId
      line['responsible_id'] = l.responsibleId
      line['received_on'] = l.receivedOn
      if (l.externalRefSystem !== '' && l.externalRefId !== '') {
        line['external_ref_system'] = l.externalRefSystem
        line['external_ref_id'] = l.externalRefId
      }
    }
    if (f.kind === 'receipt' || opening) {
      if (l.unitPrice !== '') line['unit_price'] = l.unitPrice
      if (l.lineValue !== '') line['line_value'] = l.lineValue
    }
    return line
  })
  return body
}

/** Where an error from the server is shown: a header field, a line, or the banner. */
const FIELD_KEYS: Record<string, string> = {
  event_time: 'header.eventTime', org_unit_id: 'header.orgUnitId', location_id: 'header.locationId',
  responsible_id: 'header.responsibleId', counterparty_id: 'header.counterpartyId', note: 'header.note',
  supplier_document_ref: 'header.supplierRef', received_on: 'header.receivedOn', reason_code: 'header.reasonCode',
  reason_text: 'header.reasonText',
  external_ref_system: 'header.externalRefSystem', external_ref_id: 'header.externalRefId',
  from_org_unit_id: 'side.from.orgUnitId', from_location_id: 'side.from.locationId', from_responsible_id: 'side.from.responsibleId',
  to_org_unit_id: 'side.to.orgUnitId', to_location_id: 'side.to.locationId', to_responsible_id: 'side.to.responsibleId',
}
const LINE_FIELD_KEYS: Record<string, string> = {
  catalog_item_id: 'itemId', catalog_uom_id: 'itemId', catalog_lot_id: 'lotId', quantity: 'quantity',
  unit_price: 'unitPrice', line_value: 'lineValue', location_id: 'locationId', responsible_id: 'responsibleId',
  received_on: 'receivedOn',
}

/** `{ key, messageId }` for a save refusal; `key` is null when it belongs to the whole form (banner). */
export function placeError(err: unknown): { key: string | null; messageId: string } {
  const info = documentErrorInfo(err)
  const messageId = documentErrorMessageId(err)
  if (info.reason === 'sides_equal') return { key: 'sides', messageId }
  if ((info.reason === 'not_linked' || info.reason === 'employee_not_active') && info.side !== undefined) {
    return { key: `side.${info.side}`, messageId }
  }
  if (info.lineNo !== undefined) {
    const field = info.field !== undefined ? (LINE_FIELD_KEYS[info.field] ?? 'itemId') : undefined
    const i = info.lineNo - 1
    return { key: field ? `lines.${i}.${field}` : `lines.${i}`, messageId }
  }
  if (info.field !== undefined && FIELD_KEYS[info.field]) return { key: FIELD_KEYS[info.field], messageId }
  return { key: null, messageId }
}

/** Sum of decimal strings without floats (BigInt over a common scale). Empty and invalid values are skipped.
 *  Returns null when nothing was summed; the digits after the point are the longest scale seen (trailing zeros kept). */
export function sumDecimals(values: readonly string[]): string | null {
  const parsed: { int: bigint; scale: number }[] = []
  for (const raw of values) {
    const v = raw.trim()
    if (!/^\d+(\.\d+)?$/.test(v)) continue
    const [whole, frac = ''] = v.split('.')
    parsed.push({ int: BigInt(whole + frac), scale: frac.length })
  }
  if (parsed.length === 0) return null
  const scale = Math.max(...parsed.map((p) => p.scale))
  const total = parsed.reduce((a, p) => a + p.int * 10n ** BigInt(scale - p.scale), 0n)
  const digits = total.toString().padStart(scale + 1, '0')
  return scale === 0 ? digits : `${digits.slice(0, -scale)}.${digits.slice(-scale)}`
}
