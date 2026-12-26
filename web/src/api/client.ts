/** API Client — typed fetch wrapper
 *  Adapted from ai-dala-forge/frontend/src/core/api/client.ts
 *  Changes for BPM Platform:
 *  - RFC 9457 Problem Details error parsing
 *  - Retry-After header surfaced on 429
 *  - T-3465: a GET answered 503 + Retry-After is retried; at most 3 requests in flight (requestGate)
 *  - VITE_API_BASE_URL via env
 */

import type { ApiError } from '@/types/api'
import { renewSession } from '@/auth/sessionRenewal'
import { noteRequestError, recordRequest } from '@/lib/problemReport/capture'
import { sendRetryingBusy } from './busyRetry'
import { acquireSlot, isBackgroundRead } from './requestGate'

const BASE_URL = import.meta.env.VITE_API_BASE_URL ?? ''

/** Prefixes the API origin onto an API path (REQ-591 logo_url); other URLs pass through. */
export function resolveApiUrl(path: string): string {
  return path.startsWith('/api/') ? `${BASE_URL}${path}` : path
}

// ── Token storage (in-memory — never localStorage/sessionStorage per FNFR-06) ──

let _token: string | null = null

export function getToken(): string | null {
  return _token
}
export function setToken(token: string): void {
  _token = token
}
export function clearToken(): void {
  _token = null
}

/** No-op — kept for API compatibility. */
export function tryRestoreE2eToken(): string | null {
  return null
}

/**
 * E2E session restore: read session from sessionStorage (written by test runner).
 * Returns the session object or null.
 */
export function tryRestoreE2eSession(): { token: string; display_name: string; tenant_slug?: string | null; tenant_display_name?: string | null } | null {
  try {
    const raw = sessionStorage.getItem('__e2e_session')
    if (!raw) return null
    const session = JSON.parse(raw) as { token: string; display_name: string; tenant_slug?: string | null; tenant_display_name?: string | null }
    if (session.token) {
      _token = session.token
      return session
    }
    return null
  } catch {
    return null
  }
}

/** Extract user ID (sub claim) from JWT token */
function extractUserIdFromToken(token: string): string | null {
  try {
    const parts = token.split('.')
    if (parts.length !== 3) return null
    const decoded = JSON.parse(atob(parts[1]))
    return decoded.sub || null
  } catch {
    return null
  }
}

// ── Core request ───────────────────────────────────────────────────────────────

function buildRequestHeaders(extraHeaders?: Record<string, string>): Record<string, string> {
  const token = getToken()
  const headers: Record<string, string> = { ...extraHeaders }
  if (token) {
    headers['Authorization'] = `Bearer ${token}`
    // Extract user ID from JWT and send as required x-bpm-user-id header
    const userId = extractUserIdFromToken(token)
    if (userId) {
      headers['x-bpm-user-id'] = userId
    }
  }
  return headers
}

/** Backend constant `detail` of the REQ-463 distinct-person refusal. */
export const SEPARATION_OF_DUTIES_DETAIL = 'separation of duties'
export const SEPARATION_OF_DUTIES_CODE = 'SEPARATION_OF_DUTIES'
export const SEPARATION_OF_DUTIES_MESSAGE =
  'You cannot complete this step: a different person must do it (separation of duties).'
/** Claim/assign variant of the same refusal (TaskInboxPage). */
export const SEPARATION_OF_DUTIES_CLAIM_MESSAGE =
  'You cannot take this task: a different person must do it (separation of duties).'

/** True when `err` is the ApiError produced for the separation-of-duties 403. */
export function isSeparationOfDuties(err: unknown): boolean {
  const e = err as { status?: unknown; code?: unknown } | null | undefined
  return !!e && typeof e === 'object' && e.status === 403 && e.code === SEPARATION_OF_DUTIES_CODE
}

/** Shared non-2xx handling for both request() (json/text) and getBlob()
 *  (binary). Throws the same ApiError shape either way — callers branch on
 *  err.status, not on a blob-specific error type (design §2.2). Returns
 *  normally (does not throw) when response.ok. */
async function throwOnErrorResponse(response: Response): Promise<void> {
  if (response.status === 401) {
    // The session-expired event (and the refresh-and-replay before it) is owned by
    // authedFetch(); a 401 that reaches this point is final.
    throw buildError(response, { status: 401, message: 'Session expired', code: 'UNAUTHORIZED' })
  }

  if (response.status === 429) {
    const retryAfter = response.headers.get('Retry-After')
    throw buildError(response, {
      status: 429,
      message: `Rate limit exceeded. Retry after ${retryAfter ?? '?'}s`,
      code: 'RATE_LIMITED',
      details: { retryAfter },
    })
  }

  if (response.status === 409) {
    // PD-08: capture X-Resource-Version on 409 so the frontend ConflictResolver
    // can carry the version stamp into the PATCH If-Match header.
    const xResourceVersion = response.headers.get('X-Resource-Version')
    let body: Record<string, unknown> = {}
    try {
      body = (await response.json()) as Record<string, unknown>
    } catch {
      /* not JSON */
    }
    const conflictCode = (body['type'] as string) ?? (body['code'] as string) ?? 'STALE_VERSION'
    noteRequestError(response, conflictCode, typeof body['trace_id'] === 'string' ? body['trace_id'] : undefined)
    throw buildError(response, {
      status: 409,
      message: (body['title'] as string) ?? (body['message'] as string) ?? 'Conflict',
      code: conflictCode,
      details: {
        xResourceVersion: xResourceVersion ?? null,
        ...(Object.keys(body).length > 0 ? body : {}),
      },
    })
  }

  if (!response.ok) {
    // RFC 9457 Problem Details
    let body: Record<string, unknown> = {}
    try {
      body = (await response.json()) as Record<string, unknown>
    } catch { /* not JSON */ }

    const details =
      typeof body['errors'] === 'object' && body['errors'] !== null
        ? (body['errors'] as Record<string, unknown>)
        : (Object.keys(body).length > 0 ? body : undefined)

    // GH 2355 / ISS-1034 -- REQ-463 distinct-person refusal. The backend
    // answers it with the constant body {"detail":"separation of duties",
    // "status":403} (no title/type). Exact match only; every other 403 keeps
    // today's message/code.
    if (response.status === 403 && body['detail'] === SEPARATION_OF_DUTIES_DETAIL) {
      throw buildError(response, {
        status: 403,
        message: SEPARATION_OF_DUTIES_MESSAGE,
        code: SEPARATION_OF_DUTIES_CODE,
        details,
      })
    }

    const errorCode = (body['type'] as string) ?? (body['code'] as string) ?? String(response.status)
    noteRequestError(response, errorCode, typeof body['trace_id'] === 'string' ? body['trace_id'] : undefined)
    throw buildError(response, {
      status: response.status,
      message: (body['title'] as string) ?? (body['message'] as string) ?? response.statusText,
      code: errorCode,
      details,
      ...(response.status === 503 && response.headers?.get?.('Retry-After') != null ? { serverBusy: true } : {}),
    })
  }
}

// ── 401 handling: refresh once, replay once (T-1400) ───────────────────────────

const SESSION_EXPIRED_DEDUPE_MS = 5000
let _lastExpiredEventAt = 0

/** Raises `auth:session-expired` at most once per 5 s, so N parallel 401s cause one redirect. */
function dispatchSessionExpired(reason: 'refresh_failed' | 'replay_unauthorized'): void {
  const now = Date.now()
  if (_lastExpiredEventAt !== 0 && now - _lastExpiredEventAt < SESSION_EXPIRED_DEDUPE_MS) return
  _lastExpiredEventAt = now
  window.dispatchEvent(new CustomEvent('auth:session-expired', { detail: { reason } }))
}

/** Test hook: forget the dedupe timestamp. */
export function _resetSessionExpiredDedupe(): void {
  _lastExpiredEventAt = 0
}

/** One `fetch`, holding a request slot until the response headers arrive (see requestGate). */
async function gatedFetch(path: string, method: string, send: () => Promise<Response>): Promise<Response> {
  const slot = acquireSlot(isBackgroundRead(method, path))
  // No await when the slot is free: the request then leaves in the caller's own tick.
  const release = typeof slot === 'function' ? slot : await slot
  try {
    return await send()
  } finally {
    release()
  }
}

/**
 * Sends a request with the session token. A 401 does not log the user out at once:
 * the session is renewed (single-flight) and the request replayed ONCE. Only a terminal
 * refresh failure, or a 401 on the replay, raises the session-expired event. A transient
 * refresh failure surfaces as the plain 401 error without the event.
 *
 * Replay is safe for every method: a 401 is answered before the handler runs, so nothing
 * was applied. Bodies are strings, FormData or Blobs and can be sent twice.
 *
 * With no token sent there is nothing to expire: no renewal, no event (no loop on /login).
 * Explicit-token calls (getWithToken) use `explicit: true` and never renew.
 */
async function authedFetch(
  url: string,
  init: RequestInit,
  extraHeaders: Record<string, string> | undefined,
  explicit = false,
): Promise<Response> {
  const sent = explicit ? null : getToken()
  const method = init.method ?? 'GET'
  // Headers are built at send time: a request that waited (queue, busy retry) carries the current token.
  const send = (): Promise<Response> =>
    sendRetryingBusy(method, () =>
      gatedFetch(url.slice(BASE_URL.length), method, () =>
        window.fetch(url, { ...init, headers: buildRequestHeaders(extraHeaders) })))
  // T-1950: the final response (or a network failure) goes into the problem-report ring; capture never throws.
  const done = (r: Response): Response => {
    recordRequest(r, method, url, r.status, r?.headers?.get?.('x-trace-id') ?? null)
    return r
  }
  let response: Response
  try {
    response = await send()
  } catch (err) {
    recordRequest(null, method, url, 0, null)
    throw err
  }
  if (response.status !== 401 || explicit || !sent) return done(response)

  if (getToken() === sent) {
    const outcome = await renewSession()
    if (outcome.kind === 'terminal') {
      dispatchSessionExpired('refresh_failed')
      return done(response)
    }
    if (outcome.kind === 'transient') return done(response)
  }
  // A renewal landed (ours or a concurrent one): replay once with the current token.
  if (!getToken()) return done(response)
  let replay: Response
  try {
    replay = await send()
  } catch (err) {
    recordRequest(null, method, url, 0, null)
    throw err
  }
  if (replay.status === 401) dispatchSessionExpired('replay_unauthorized')
  return done(replay)
}

async function request<T>(
  path: string,
  options: RequestInit = {},
  behavior: { suppressSessionExpiredEvent?: boolean } = {},
  parseAs: 'json' | 'text' = 'json',
): Promise<T> {
  const isFormData = options.body instanceof FormData

  const extra: Record<string, string> = {
    ...(isFormData ? {} : { 'Content-Type': 'application/json' }),
    ...(options.headers as Record<string, string>),
  }

  const response = await authedFetch(`${BASE_URL}${path}`, options, extra, !!behavior.suppressSessionExpiredEvent)

  await throwOnErrorResponse(response)

  if (response.status === 204) {
    return (parseAs === 'text' ? '' : undefined) as T
  }
  if (parseAs === 'text') {
    return (await response.text()) as T
  }
  return response.json() as Promise<T>
}

function buildError(response: Response, partial: Partial<ApiError>): ApiError {
  return {
    status: response.status,
    message: 'Request failed',
    code: String(response.status),
    ...partial,
  }
}

// ── Public API surface ─────────────────────────────────────────────────────────

export const client = {
  /** Unauthenticated read of a public route (e.g. /api/public/certificate/:handle). Sends no
   *  Authorization / x-bpm-user-id header even when a session exists, never dispatches the
   *  session-expired event, and never throws on an HTTP status: the caller gets the status and
   *  the parsed JSON body (null when the body is not JSON). Network failures reject. */
  async getPublic(path: string): Promise<{ status: number; body: unknown }> {
    const response = await sendRetryingBusy('GET', () =>
      window.fetch(`${BASE_URL}${path}`, { headers: { Accept: 'application/json' } }))
    let body: unknown = null
    try {
      body = await response.json()
    } catch {
      body = null
    }
    return { status: response.status, body }
  },
  get<T>(path: string, params?: Record<string, unknown>): Promise<T> {
    const url = params
      ? `${path}?${new URLSearchParams(
          Object.fromEntries(
            Object.entries(params).filter((entry): entry is [string, string] => {
              const v = entry[1];
              return v !== undefined && v !== null && v !== '';
            }),
          ),
        )}`
      : path
    return request<T>(url)
  },
  /** Fetches a binary response as a Blob, attaching the same Authorization/
   *  x-bpm-user-id headers request() already attaches for json/text calls
   *  (design §2.2). On a non-2xx response, throws the same ApiError shape
   *  request()'s existing !response.ok branch does (401/429/409/generic) --
   *  callers branch on err.status (404/410/other), not on a blob-specific
   *  error type. Used for attachment content bytes, which are never JSON. */
  async getBlob(path: string, params?: Record<string, unknown>): Promise<{ blob: Blob; contentType: string; contentDisposition: string | null; headers: Headers }> {
    const url = params
      ? `${path}?${new URLSearchParams(
          Object.fromEntries(
            Object.entries(params).filter((entry): entry is [string, string] => {
              const v = entry[1];
              return v !== undefined && v !== null && v !== '';
            }),
          ),
        )}`
      : path
    const response = await authedFetch(`${BASE_URL}${url}`, {}, undefined)
    await throwOnErrorResponse(response)
    const blob = await response.blob()
    const contentType = response.headers.get('Content-Type') ?? blob.type ?? 'application/octet-stream'
    return { blob, contentType, contentDisposition: response.headers.get('Content-Disposition'), headers: response.headers }
  },
  getText(path: string, params?: Record<string, unknown>): Promise<string> {
    const url = params
      ? `${path}?${new URLSearchParams(
          Object.fromEntries(
            Object.entries(params).filter((entry): entry is [string, string] => {
              const v = entry[1];
              return v !== undefined && v !== null && v !== '';
            }),
          ),
        )}`
      : path
    return request<string>(url, {}, {}, 'text')
  },
  getWithToken<T>(path: string, token: string, params?: Record<string, unknown>): Promise<T> {
    const url = params
      ? `${path}?${new URLSearchParams(
          Object.fromEntries(
            Object.entries(params).filter((entry): entry is [string, string] => {
              const v = entry[1];
              return v !== undefined && v !== null && v !== '';
            }),
          ),
        )}`
      : path
    const headers: Record<string, string> = { Authorization: `Bearer ${token}` }
    const userId = extractUserIdFromToken(token)
    if (userId) {
      headers['x-bpm-user-id'] = userId
    }
    return request<T>(url, {
      headers,
    }, {
      suppressSessionExpiredEvent: true,
    })
  },
  post<T>(path: string, body?: unknown, signal?: AbortSignal): Promise<T> {
    return request<T>(path, {
      method: 'POST',
      body: body instanceof FormData ? body : JSON.stringify(body),
      ...(signal ? { signal } : {}),
    })
  },
  /** POST of raw bytes with a caller-chosen content type (REQ-675 xlsx import). Same headers and
   *  non-2xx handling as post(); the body is not JSON-encoded. */
  postRaw<T>(path: string, body: Blob | ArrayBuffer, contentType: string): Promise<T> {
    return request<T>(path, {
      method: 'POST',
      headers: { 'Content-Type': contentType },
      body,
    })
  },
  /** PUT of raw bytes with a caller-chosen content type (the company logo, `PUT /api/v1/tenant/logo`). */
  putRaw<T>(path: string, body: Blob | ArrayBuffer, contentType: string): Promise<T> {
    return request<T>(path, {
      method: 'PUT',
      headers: { 'Content-Type': contentType },
      body,
    })
  },
  /** POST with a JSON body and a binary answer (REQ-675 template: the export route). Throws the same
   *  ApiError as the other calls. */
  async postBlob(path: string, body: unknown): Promise<{ blob: Blob; contentType: string }> {
    const { blob, contentType } = await client.postFile(path, body)
    return { blob, contentType }
  },
  /** postBlob() for a file the server names: also returns the `Content-Disposition` header and the headers
   *  of the answer (REQ-943: a print answer names the layout it carries in `x-letflow-template-layout`). */
  async postFile(path: string, body: unknown): Promise<{ blob: Blob; contentType: string; contentDisposition: string | null; headers: Headers }> {
    const response = await authedFetch(
      `${BASE_URL}${path}`,
      { method: 'POST', body: JSON.stringify(body) },
      { 'Content-Type': 'application/json' },
    )
    await throwOnErrorResponse(response)
    const blob = await response.blob()
    const contentType = response.headers.get('Content-Type') ?? blob.type ?? 'application/octet-stream'
    return {
      blob,
      contentType,
      contentDisposition: response.headers.get('Content-Disposition'),
      headers: response.headers,
    }
  },
  postWithHeaders<T>(path: string, body: unknown, extraHeaders: Record<string, string>): Promise<T> {
    return request<T>(path, {
      method: 'POST',
      headers: extraHeaders,
      body: JSON.stringify(body),
    })
  },
  put<T>(path: string, body?: unknown): Promise<T> {
    return request<T>(path, {
      method: 'PUT',
      body: body instanceof FormData ? body : JSON.stringify(body),
    })
  },
  /** PUT with caller-supplied extra headers — mirrors postWithHeaders (used
   *  for If-Match on an optimistic-concurrency update; REQ-336). */
  putWithHeaders<T>(path: string, body: unknown, extraHeaders: Record<string, string>): Promise<T> {
    return request<T>(path, {
      method: 'PUT',
      headers: extraHeaders,
      body: JSON.stringify(body),
    })
  },
  patch<T>(path: string, body?: unknown): Promise<T> {
    return request<T>(path, {
      method: 'PATCH',
      body: body instanceof FormData ? body : JSON.stringify(body),
    })
  },
  delete<T>(path: string): Promise<T> {
    return request<T>(path, { method: 'DELETE' })
  },
}
