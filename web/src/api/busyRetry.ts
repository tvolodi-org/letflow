/** busyRetry — T-3465 (SR-7). The server refuses a request with 503 + `Retry-After` when the company already has as
 *  many requests running as it may have (the per-tenant admission cap). A slot frees as soon as another request
 *  answers, so a safe read is sent again after the stated wait. Only GET: a write is never sent twice. */

/** Retries after the first answer (so at most three requests). */
export const BUSY_RETRY_LIMIT = 2
/** Longest wait taken from `Retry-After`. */
export const BUSY_RETRY_CAP_MS = 5000
/** Random extra wait, so that the refused requests of one page do not all come back at the same instant. */
export const BUSY_RETRY_JITTER_MS = 250

/** The wait of a 503 answer in ms (capped), or null when the answer is not a "busy, come back" one. Only the
 *  delay-seconds form of `Retry-After` is read: it is the form the server sends. */
export function busyRetryDelayMs(response: Response): number | null {
  if (response.status !== 503) return null
  const raw = response.headers?.get?.('Retry-After')?.trim()
  if (!raw || !/^\d+$/.test(raw)) return null
  return Math.min(Number(raw) * 1000, BUSY_RETRY_CAP_MS)
}

/** Sends a request and, for a GET only, sends it again while the answer is a busy 503. Returns the last answer. */
export async function sendRetryingBusy(method: string, send: () => Promise<Response>): Promise<Response> {
  let response = await send()
  if (method.toUpperCase() !== 'GET') return response
  for (let retry = 0; retry < BUSY_RETRY_LIMIT; retry += 1) {
    const delay = busyRetryDelayMs(response)
    if (delay === null) break
    await new Promise((resolve) => setTimeout(resolve, delay + Math.random() * BUSY_RETRY_JITTER_MS))
    response = await send()
  }
  return response
}

/** True for the ApiError of a request the server refused as busy (after the retries, for a GET). */
export function isServerBusy(error: unknown): boolean {
  const e = error as { status?: unknown; serverBusy?: unknown } | null | undefined
  return !!e && typeof e === 'object' && e.status === 503 && e.serverBusy === true
}
