/** T-3562 (docs/sr8-web-form-voice.md, A7): fills the stock document form from a voice draft. A pure function: no
 *  request, no save. It touches only kind-checked place, item lines and quantity; never the department, the
 *  responsible, the supplier, the date or the note, and never overwrites a value the user already typed. */
import { MAX_LINES, emptyLine, isTwoSide, type FormState, type LineForm } from '../documents/documentsModel'

export interface VoiceItem { id: string; code: string; name: string; baseUnit: string }
export interface VoicePlace { id: string; code: string; name: string }
/** The answer of /voice/draft and /voice/draft-text; the quantity stays a string. */
export interface VoiceDraft {
  kind: string
  items: VoiceItem[]
  location?: VoicePlace | null
  toLocation?: VoicePlace | null
  quantity?: string | null
  transcript?: string
  notice?: string
  /** T-3630: set when the phrase asked to ADD a line («добавь позицию ...»): ok, choose, no_quantity, not_found. */
  lineStatus?: string
}
/** What the form knows: the base unit id of an item (the draft carries the unit code, the form needs the id). */
export interface VoiceCatalog { baseUomId: (itemId: string) => string | undefined; hasPlace?: (placeId: string) => boolean }

export type VoiceOutcome =
  | { status: 'wrong_kind'; heardKind: string }
  | { status: 'nothing' }
  | { status: 'place_only' }
  | { status: 'filled' }
  | { status: 'choose'; items: VoiceItem[]; quantity: string }
  | { status: 'full' }
  /** T-3630: a line was appended; `label` is what the person sees in the 'lines heard' list. */
  | { status: 'line_added'; label: string }
  | { status: 'no_quantity' }
  | { status: 'not_found' }
  /** A7: an item outside the loaded picker options: its code is named, the user chooses it by hand. */
  | { status: 'by_hand'; codes: string }

export interface VoiceResult {
  form: FormState
  outcome: VoiceOutcome
  /** The places the draft set, so the form can show a name and never an id. */
  places: VoicePlace[]
  /** Places outside the loaded options: not set, named by code (A7). */
  missingPlaces?: VoicePlace[]
}

/** The line cap of the voice design: a phrase never adds an 11th line (as the mobile part). */
export const VOICE_MAX_LINES = 10
const line0Empty = (l: LineForm | undefined): boolean =>
  !!l && !l.itemId && !l.quantity && !l.uomId && !l.lotId && !l.unitPrice && !l.lineValue

/** One item line: the first line when it is empty, else a new one (cap MAX_LINES). Unit = base unit, lot cleared. */
export function fillVoiceItem(form: FormState, item: VoiceItem, quantity: string | null | undefined, catalog: VoiceCatalog): { form: FormState; full: boolean } {
  const empty = line0Empty(form.lines[0])
  if (!empty && form.lines.length >= Math.min(MAX_LINES, VOICE_MAX_LINES)) return { form, full: true }
  const base = empty ? form.lines[0] : emptyLine()
  const filled: LineForm = { ...base, itemId: item.id, uomId: catalog.baseUomId(item.id) ?? '', lotId: '', quantity: quantity ?? '' }
  const lines = empty ? [filled, ...form.lines.slice(1)] : [...form.lines, filled]
  return { form: { ...form, lines }, full: false }
}

export function applyVoiceDraft(form: FormState, draft: VoiceDraft, catalog: VoiceCatalog): VoiceResult {
  if (draft.kind !== form.kind) return { form, outcome: { status: 'wrong_kind', heardKind: draft.kind }, places: [] }
  if (draft.lineStatus !== undefined) return applyAddLine(form, draft, catalog)
  let next = form
  const places: VoicePlace[] = []
  const missingPlaces: VoicePlace[] = []
  const put = (p: VoicePlace | null | undefined, current: string): string => {
    if (!p || current) return current // a typed value stays
    if (catalog.hasPlace && !catalog.hasPlace(p.id)) { missingPlaces.push(p); return current }
    places.push(p)
    return p.id
  }
  if (isTwoSide(form.kind)) {
    const from = put(draft.location, form.from.locationId)
    const to = put(draft.toLocation, form.to.locationId)
    next = { ...next, from: { ...form.from, locationId: from }, to: { ...form.to, locationId: to } }
  } else {
    next = { ...next, locationId: put(draft.location, form.locationId) }
  }
  const items = draft.items ?? []
  if (items.length > 1) return { form: next, outcome: { status: 'choose', items, quantity: draft.quantity ?? '' }, places, missingPlaces }
  if (items.length === 1) {
    if (catalog.baseUomId(items[0].id) === undefined) return { form: next, outcome: { status: 'by_hand', codes: items[0].code }, places, missingPlaces }
    const r = fillVoiceItem(next, items[0], draft.quantity, catalog)
    return { form: r.form, outcome: { status: r.full ? 'full' : 'filled' }, places, missingPlaces }
  }
  const touched = draft.location != null || draft.toLocation != null
  return { form: next, outcome: { status: touched && places.length > 0 ? 'place_only' : 'nothing' }, places, missingPlaces }
}

/** T-3630: «добавь позицию <item> <qty>» appends ONE new line and touches nothing else (no place, no header field). */
function applyAddLine(form: FormState, draft: VoiceDraft, catalog: VoiceCatalog): VoiceResult {
  const same = (outcome: VoiceOutcome, f = form): VoiceResult => ({ form: f, outcome, places: [] })
  const items = draft.items ?? []
  if (draft.lineStatus === 'not_found' || items.length === 0) return same({ status: 'not_found' })
  if (items.length > 1) return same({ status: 'choose', items, quantity: draft.quantity ?? '' })
  if (draft.lineStatus === 'no_quantity' || !draft.quantity) return same({ status: 'no_quantity' })
  const item = items[0]!
  if (catalog.baseUomId(item.id) === undefined) return same({ status: 'by_hand', codes: item.code })
  const r = fillVoiceItem(form, item, draft.quantity, catalog)
  if (r.full) return same({ status: 'full' })
  return same({ status: 'line_added', label: `${item.code} ${item.name}`.trim() + ` × ${draft.quantity}` }, r.form)
}
