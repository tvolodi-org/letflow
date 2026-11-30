// @vitest-environment jsdom
/** T-3204: the 503 the API answers during a database outage is a retryable error, never a sign-out.
 *  T-3465: such a GET is sent three times (Retry-After, capped) before it rejects. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { client, setToken, clearToken, getToken, _resetSessionExpiredDedupe } from '@/api/client'
import { registerRenewer } from '@/auth/sessionRenewal'
import type { RenewOutcome } from '@/auth/sessionRenewal'

const unavailable = () =>
  new Response(JSON.stringify({ title: 'Service Unavailable', status: 503 }), {
    status: 503,
    headers: { 'Content-Type': 'application/problem+json', 'Retry-After': '5' },
  })

let fetchMock: ReturnType<typeof vi.fn>
let renew: ReturnType<typeof vi.fn>
let off: () => void
const events: Event[] = []
const onExpired = (e: Event) => events.push(e)

beforeEach(() => {
  events.length = 0
  _resetSessionExpiredDedupe()
  fetchMock = vi.fn()
  vi.stubGlobal('fetch', fetchMock)
  window.fetch = fetchMock as unknown as typeof window.fetch
  window.addEventListener('auth:session-expired', onExpired)
  renew = vi.fn(async (): Promise<RenewOutcome> => {
    setToken('new')
    return { kind: 'ok', token: 'new' }
  })
  off = registerRenewer(renew as unknown as () => Promise<RenewOutcome>)
  setToken('old')
  vi.useFakeTimers()
})
afterEach(() => {
  vi.useRealTimers()
  off()
  clearToken()
  window.removeEventListener('auth:session-expired', onExpired)
  vi.unstubAllGlobals()
})

describe('client 503 during an outage', () => {
  it('rejects with status 503: no renewal, no event, the token is kept, a later try succeeds', async () => {
    fetchMock
      .mockResolvedValueOnce(unavailable())
      .mockResolvedValueOnce(unavailable())
      .mockResolvedValueOnce(unavailable())
      .mockResolvedValueOnce(new Response('{"ok":1}', { status: 200 }))
    const failed = expect(client.get('/api/x')).rejects.toMatchObject({ status: 503 })
    await vi.advanceTimersByTimeAsync(11_000)
    await failed
    expect(fetchMock).toHaveBeenCalledTimes(3)
    expect(renew).not.toHaveBeenCalled()
    expect(events).toHaveLength(0)
    expect(getToken()).toBe('old')
    await expect(client.get('/api/x')).resolves.toEqual({ ok: 1 })
  })

  it('a 503 on the replay after a renewed 401 raises no session-expired event', async () => {
    fetchMock.mockResolvedValueOnce(new Response('{}', { status: 401 })).mockImplementation(async () => unavailable())
    const failed = expect(client.get('/api/x')).rejects.toMatchObject({ status: 503 })
    await vi.advanceTimersByTimeAsync(11_000)
    await failed
    expect(fetchMock).toHaveBeenCalledTimes(4)
    expect(renew).toHaveBeenCalledTimes(1)
    expect(events).toHaveLength(0)
    expect(getToken()).toBe('new')
  })
})
