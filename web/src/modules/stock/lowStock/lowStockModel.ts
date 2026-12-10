/** lowStockModel — BP-STOCK-56 part 2. Pure helpers of the low-stock screen. */

/** `code - name`, or the one that exists; `-` when both are missing (a deleted master: never the id). */
export function rowLabel(code: string | null | undefined, name: string | null | undefined): string {
  if (code && name) return `${code} — ${name}`
  return code || name || '-'
}

/** The message id of a refused write; the server stays the authority. */
export function minimumErrorId(err: unknown): string {
  const e = err as { status?: unknown; details?: { reason?: unknown } } | null | undefined
  const reason = typeof e?.details?.reason === 'string' ? e.details.reason : null
  if (e?.status === 422) {
    if (reason === 'minimum_invalid') return 'stock.low.err.minimum'
    if (reason === 'field_invalid') return 'stock.low.err.field'
    if (reason === 'master_inactive') return 'stock.low.err.inactive'
    if (reason === 'too_many_minimums') return 'stock.low.err.tooMany'
    return 'stock.low.err.generic'
  }
  if (e?.status === 404) return 'stock.low.err.notFound'
  if (e?.status === 403) return 'stock.low.err.forbidden'
  return 'stock.low.err.generic'
}

const DECIMAL = /^\d{1,12}(\.\d{1,6})?$/

/** Client-side pre-check (no sign, no exponent); returns the trimmed text, or null when it is not acceptable. */
export function validateMinimum(text: string): string | null {
  const t = text.trim()
  return DECIMAL.test(t) ? t : null
}
