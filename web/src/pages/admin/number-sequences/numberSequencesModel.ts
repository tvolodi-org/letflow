/** Pure helpers of the Number sequences screen (T-3813): the example number, field checks, error mapping. */
import type { NumberSequencePeriod } from '@/api/numberSequences'

export const PREFIX_RE = /^[A-Za-z0-9]{1,8}$/

/** The shape the server builds: `<prefix>-<year>-<n padded>` or `<prefix>-<n padded>` (period none). */
export function exampleNumber(prefix: string, padding: number, period: NumberSequencePeriod, year = new Date().getFullYear()): string {
  const n = '1'.padStart(Math.min(Math.max(padding, 1), 12), '0')
  return period === 'year' ? `${prefix}-${year}-${n}` : `${prefix}-${n}`
}

export function validPadding(raw: string): boolean {
  return /^\d{1,2}$/.test(raw) && Number(raw) >= 1 && Number(raw) <= 12
}

/** Message id of a failed create: 422 text is fixed by the server; 403 and the rest are told apart by status. */
export function createErrorKey(err: unknown): string {
  const e = err as { status?: unknown; message?: unknown } | null
  if (e?.status === 403) return 'numberSequences.error.forbidden'
  if (e?.status === 422) {
    return typeof e.message === 'string' && e.message.includes('cannot be numbered')
      ? 'numberSequences.error.type'
      : 'numberSequences.error.invalid'
  }
  return 'numberSequences.error.generic'
}
