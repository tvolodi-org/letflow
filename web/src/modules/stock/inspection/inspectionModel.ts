/** inspectionModel — T-3454 (owner D-222 option B). The pure logic of the inspection form: the state, the checks
 *  the client makes before sending, the exact body of `POST /inspections` and the comparison of the damaged
 *  quantity with the received one.
 *
 *  The inspection records the damaged quantity of ONE issued receipt, one number per receipt line (0 included).
 *  Everything else (the department, the item, the unit, the lot, the received quantity) the server copies from the
 *  receipt, so the body carries only the receipt id, an optional note and the damaged quantity per line.
 *  The server (`Letflow.Modules.Stock.Documents.InspectionShape`) stays the authority; the checks here mirror it
 *  so the user is told early. */
import type { DocumentLine } from '../documents/documents.api'
import { editDecimal, isDecimalNonNegative } from '../documents/documentsModel'

/** The note bound of the server (`@note_max_bytes` of `InspectionShape`). */
export const NOTE_MAX = 500
/** The quantity bound of the server (`@quantity_max_bytes` of `InspectionShape`), in bytes. */
export const QUANTITY_MAX = 25

export interface InspectionLineForm {
  /** The line number of the receipt line this row inspects. */
  lineNo: number
  /** The quantity the receipt was issued with (read only, copied by the server). */
  receivedQuantity: string
  /** What the inspector wrote (0 to the received quantity). */
  damagedQuantity: string
}

export interface InspectionFormState {
  /** The receipt document id. */
  receiptId: string
  note: string
  /** The damaged quantity per receipt line, keyed by the line number as a string. */
  damaged: Record<string, string>
}

export const emptyInspectionForm = (): InspectionFormState => ({ receiptId: '', note: '', damaged: {} })

/** The bytes of a text (the server bounds the note and the quantity in bytes, not in characters). */
export function byteLength(text: string): number {
  return new TextEncoder().encode(text).length
}

/** The lines of the receipt, in receipt order, with an empty damaged quantity each. */
export function inspectionLines(receipt: { lines: DocumentLine[] } | undefined, damaged: Record<string, string>): InspectionLineForm[] {
  if (!receipt) return []
  return [...receipt.lines]
    .sort((a, b) => a.line_no - b.line_no)
    .map((l) => ({
      lineNo: l.line_no,
      receivedQuantity: editDecimal(l.quantity),
      damagedQuantity: damaged[String(l.line_no)] ?? '',
    }))
}

/** Compare two decimal texts exactly: -1, 0 or 1. The integer parts are compared as numbers and the fraction
 *  parts as equal-length digit strings, so no rounding can decide the comparison. A text that is not a decimal
 *  compares as 0 (the shape check refuses it before the comparison matters). */
export function compareDecimals(a: string, b: string): number {
  const parse = (text: string): [bigint, string] | null => {
    const m = /^(\d+)(?:\.(\d+))?$/.exec(text.trim())
    return m ? [BigInt(m[1]), m[2] ?? ''] : null
  }
  const x = parse(a)
  const y = parse(b)
  if (!x || !y) return 0
  if (x[0] !== y[0]) return x[0] < y[0] ? -1 : 1
  const scale = Math.max(x[1].length, y[1].length)
  const xf = x[1].padEnd(scale, '0')
  const yf = y[1].padEnd(scale, '0')
  return xf === yf ? 0 : xf < yf ? -1 : 1
}

/** The checks of the form. Keys: `receiptId`, `note`, `lines`, `lines.<i>.damagedQuantity`; values are message ids. */
export function validateInspection(lines: InspectionLineForm[], f: InspectionFormState): Record<string, string> {
  const errors: Record<string, string> = {}
  if (f.receiptId.trim() === '') errors['receiptId'] = 'stock.doc.error.field_required'
  if (byteLength(f.note) > NOTE_MAX) errors['note'] = 'stock.doc.error.textTooLong'
  // A receipt without lines has nothing to inspect (the server refuses such an inspection with `lines_count`),
  // so the client says that and not the refusal of the server for the lines that do not cover the receipt
  // (`stock.doc.error.lines_incomplete`, which is the message of that server answer).
  if (f.receiptId.trim() !== '' && lines.length === 0) errors['lines'] = 'stock.doc.inspection.noLines'
  lines.forEach((l, i) => {
    const key = `lines.${i}.damagedQuantity`
    const text = l.damagedQuantity.trim()
    if (text === '') {
      errors[key] = 'stock.doc.error.field_required'
      return
    }
    // The byte bound comes before any per-character work (INV-8).
    if (byteLength(text) > QUANTITY_MAX) {
      errors[key] = 'stock.doc.error.textTooLong'
      return
    }
    if (!isDecimalNonNegative(text)) {
      // 0 is a number here (unlike the quantity of a document line), so the message is the inspection's own.
      errors[key] = 'stock.doc.error.damaged_quantity_invalid'
      return
    }
    if (l.receivedQuantity !== '' && compareDecimals(text, l.receivedQuantity) > 0) {
      errors[key] = 'stock.doc.error.damaged_exceeds_received'
    }
  })
  return errors
}

/** The exact body of `POST /inspections`: the receipt, an optional note and one line per receipt line. */
export function buildInspectionBody(lines: InspectionLineForm[], f: InspectionFormState): Record<string, unknown> {
  const body: Record<string, unknown> = { receipt_document_id: f.receiptId.trim() }
  if (f.note.trim() !== '') body['note'] = f.note
  body['lines'] = lines.map((l) => ({ line_no: l.lineNo, damaged_quantity: l.damagedQuantity.trim() }))
  return body
}
