/** taskErrors — T-1380. A claim / complete refusal as the catalog text; the server's wording and ids never reach the screen. */
import { isSeparationOfDuties } from '@/api/client'
import type { ActionKind } from './taskInboxModel'
import type { TaskMessages } from './taskMessages'

function bodyText(err: unknown): string {
  const e = err as { message?: unknown; details?: Record<string, unknown> } | null
  const d = e?.details ?? {}
  return [d['detail'], d['reason'], d['error'], e?.message].filter((x): x is string => typeof x === 'string').join(' ').toLowerCase()
}

/** Known problem types a worker can hit. Retrying cannot help any of them, so none falls to the generic "try again". */
function problemType(err: unknown): { status?: unknown; type: string; code: string } {
  const e = err as { status?: unknown; code?: unknown; details?: Record<string, unknown> } | null
  const d = e?.details ?? {}
  return {
    status: e?.status,
    type: typeof e?.code === 'string' ? e.code : typeof d['type'] === 'string' ? d['type'] : '',
    code: typeof d['code'] === 'string' ? d['code'] : '',
  }
}

/** The `error` field of a plain entity write refusal body, or '' when there is none. */
function writeRefusal(err: unknown): string {
  const d = (err as { details?: Record<string, unknown> } | null)?.details ?? {}
  return typeof d['error'] === 'string' ? d['error'] : ''
}

/** REQ-766 criterion 4: the number of the count that holds the locations (`details.held_by`), or ''
 *  when the refusal carries none. The server's wording never reaches the screen, only this number.
 *  The ledger writes it under `details` of the refusal body (Response.entity_write_refused_detailed),
 *  so both the flat and the nested place are read. */
function heldBy(err: unknown): string {
  const d = (err as { details?: Record<string, unknown> } | null)?.details ?? {}
  const inner = (d['details'] ?? {}) as Record<string, unknown>
  const v = d['held_by'] ?? inner['held_by']
  return typeof v === 'string' && v.trim() !== '' ? v : ''
}

/** REQ-766 criterion 4: the frozen refusal names the count that holds the locations; '' when the
 *  failure is another one. The check comes BEFORE the text of the generic conflict: the refusal of a
 *  frozen location is a 409 whose problem type is the conflict of every 409
 *  (Response.entity_write_refused_detailed), so the conflict text would hide the freeze. */
function frozenText(err: unknown, m: TaskMessages): string {
  if (writeRefusal(err) !== 'location_frozen' && !bodyText(err).includes('location_frozen')) return ''
  const count = heldBy(err)
  return count ? m.errLocationFrozenBy.replace('{held_by}', count) : m.errLocationFrozen
}

export function taskErrorText(err: unknown, kind: ActionKind, m: TaskMessages): string {
  if (isSeparationOfDuties(err)) return m.sod[kind]
  const pt = problemType(err)
  if (pt.type.endsWith('module-upgrade-required') || pt.code === 'upgrade_required' || pt.code === 'module_upgrade_required') {
    return m.errModuleUpgrade
  }
  // REQ-766 criterion 4: the frozen refusal names the count that holds the locations.
  const frozen = frozenText(err, m)
  if (frozen) return frozen
  // REQ-903 / REQ-904: the posting refusals are plain entity write refusals (409, body `error`), not problem types.
  if (pt.status === 409) {
    const refusal = writeRefusal(err)
    if (refusal === 'record_version_conflict') return m.errDocumentChanged
    if (refusal === 'master_inactive') return m.errMasterRetired
  }
  if (pt.status === 409 && (pt.type.endsWith('/conflict') || pt.type.endsWith('record-version-conflict'))) return m.errConflict
  const text = bodyText(err)
  if (text.includes('insufficient_stock') || text.includes('insufficient stock')) return m.errInsufficientStock
  if (text.includes('different user')) return m.errAlreadyTaken
  if (text.includes('not pending')) return m.errNotPending
  if (text.includes('role') || text.includes('group')) return m.errNotHeld
  if (pt.status === 403) return m.errForbidden
  return m.errGeneric
}
