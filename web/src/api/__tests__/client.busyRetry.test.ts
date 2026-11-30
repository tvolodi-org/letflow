// @vitest-environment jsdom
/** T-3465 (SR-7): a GET answered 503 + Retry-After is sent again; a write is not. The in-flight limit of the client. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('@/auth/sessionRenewal', () => ({ renewSession: vi.fn() }))

import { client, clearToken } from '../client'
import { _resetRequestGate, MAX_QUEUE_MS } from '../requestGate'
import { classifyError } from '@/utils/classifyError'

const json = (status: number, body: unknown, headers: Record<string, string> = {}) =>
  new Response(JSON.stringify(body), { status, headers })
const busy = (retryAfter = '1') =>
  json(503, { type: 'problems/service-unavailable', title: 'Service Unavailable' }, { 'Retry-After': retryAfter })

let fetchMock: ReturnType<typeof vi.fn>

beforeEach(() => {
  vi.useFakeTimers()
  vi.spyOn(Math, 'random').mockReturnValue(0)
  clearToken()
  _resetRequestGate()
  fetchMock = vi.fn()
  window.fetch = fetchMock as unknown as typeof window.fetch
})
afterEach(() => {
  vi.useRealTimers()
  vi.restoreAllMocks()
})

describe('busy retry (B1-B7)', () => {
  it('B1: a 503 then a 200 gives the data', async () => {
    fetchMock.mockResolvedValueOnce(busy()).mockResolvedValueOnce(json(200, { rows: [1] }))
    const answer = expect(client.get('/api/v1/x')).resolves.toEqual({ rows: [1] })
    await vi.advanceTimersByTimeAsync(1000)
    await answer
    expect(fetchMock).toHaveBeenCalledTimes(2)
  })

  it('B2: three 503 end in a server-busy error after exactly three requests', async () => {
    fetchMock.mockImplementation(async () => busy())
    const failed = client.get('/api/v1/x').catch((e: unknown) => e)
    await vi.advanceTimersByTimeAsync(60_000)
    const error = await failed
    expect(error).toMatchObject({ status: 503, code: 'problems/service-unavailable', serverBusy: true })
    expect(classifyError(error)).toBe('server-busy')
    expect(fetchMock).toHaveBeenCalledTimes(3)
  })

  it('B3: the wait is the Retry-After seconds', async () => {
    fetchMock.mockResolvedValueOnce(busy('2')).mockResolvedValueOnce(json(200, {}))
    const answer = client.get('/api/v1/x')
    await vi.advanceTimersByTimeAsync(1999)
    expect(fetchMock).toHaveBeenCalledTimes(1)
    await vi.advanceTimersByTimeAsync(1)
    expect(fetchMock).toHaveBeenCalledTimes(2)
    await answer
  })

  it('B4: the wait is capped at 5 s, plus at most 250 ms of jitter', async () => {
    vi.mocked(Math.random).mockReturnValue(0.999)
    fetchMock.mockResolvedValueOnce(busy('30')).mockResolvedValueOnce(json(200, {}))
    const answer = client.get('/api/v1/x')
    await vi.advanceTimersByTimeAsync(5000)
    expect(fetchMock).toHaveBeenCalledTimes(1)
    await vi.advanceTimersByTimeAsync(250)
    expect(fetchMock).toHaveBeenCalledTimes(2)
    await answer
  })

  it.each([
    ['post', () => client.post('/api/v1/x', {})],
    ['put', () => client.put('/api/v1/x', {})],
    ['patch', () => client.patch('/api/v1/x', {})],
    ['delete', () => client.delete('/api/v1/x')],
    ['postBlob', () => client.postBlob('/api/v1/x', {})],
  ])('B5: %s is sent once', async (_name, send) => {
    fetchMock.mockImplementation(async () => busy())
    const failed = send().catch((e: unknown) => e)
    await vi.advanceTimersByTimeAsync(60_000)
    await expect(failed).resolves.toMatchObject({ status: 503 })
    expect(fetchMock).toHaveBeenCalledTimes(1)
  })

  it('B6: a 503 without Retry-After and a 500 are not retried and are not server-busy', async () => {
    fetchMock.mockResolvedValueOnce(json(503, {})).mockResolvedValueOnce(json(500, {}, { 'Retry-After': '1' }))
    const a = await client.get('/api/v1/x').catch((e: unknown) => e)
    const b = await client.get('/api/v1/x').catch((e: unknown) => e)
    expect([classifyError(a), classifyError(b)]).toEqual(['fetch-failure', 'fetch-failure'])
    expect(fetchMock).toHaveBeenCalledTimes(2)
  })

  it('B7: a blob and a text read are retried too', async () => {
    fetchMock
      .mockResolvedValueOnce(busy()).mockResolvedValueOnce(new Response('file'))
      .mockResolvedValueOnce(busy()).mockResolvedValueOnce(new Response('text'))
    const blob = client.getBlob('/api/v1/file')
    await vi.advanceTimersByTimeAsync(1000)
    await blob
    const text = expect(client.getText('/api/v1/text')).resolves.toBe('text')
    await vi.advanceTimersByTimeAsync(1000)
    await text
    expect(fetchMock).toHaveBeenCalledTimes(4)
  })
})

describe('in-flight limit (L1-L4)', () => {
  /** A fetch whose answers the test releases one by one. */
  function heldFetch() {
    const sent: { url: string; answer: () => void }[] = []
    fetchMock.mockImplementation(
      (url: string) => new Promise<Response>((resolve) => sent.push({ url, answer: () => resolve(json(200, {})) })),
    )
    return sent
  }
  const flush = () => vi.advanceTimersByTimeAsync(0)

  it('L1: the fourth request waits until one of three answers', async () => {
    const sent = heldFetch()
    for (const n of [1, 2, 3, 4]) void client.get(`/api/v1/x${n}`)
    await flush()
    expect(sent.map((s) => s.url)).toEqual(['/api/v1/x1', '/api/v1/x2', '/api/v1/x3'])
    sent[0].answer()
    await flush()
    expect(sent.at(-1)?.url).toBe('/api/v1/x4')
  })

  it('L2: preferences, notifications and the error queue go after the first-screen reads', async () => {
    const sent = heldFetch()
    void client.get('/api/v1/me/preferences')
    void client.get('/api/v1/me/notifications')
    void client.get('/api/v1/dlq', { status: 'pending' })
    for (const n of [1, 2, 3, 4]) void client.get(`/api/v1/x${n}`)
    await flush()
    expect(sent.map((s) => s.url)).toEqual(['/api/v1/x1', '/api/v1/x2', '/api/v1/x3'])
    sent[0].answer()
    await flush()
    expect(sent.at(-1)?.url).toBe('/api/v1/x4')
    sent[1].answer()
    await flush()
    expect(sent.at(-1)?.url).toBe('/api/v1/me/preferences')
  })

  it('L3: a queued request is sent after the queue bound even when nothing answers', async () => {
    const sent = heldFetch()
    for (const n of [1, 2, 3, 4]) void client.get(`/api/v1/x${n}`)
    await vi.advanceTimersByTimeAsync(MAX_QUEUE_MS)
    expect(sent).toHaveLength(4)
  })

  it('L4: a failed request and a retry wait free their slot', async () => {
    fetchMock.mockRejectedValueOnce(new TypeError('offline')).mockRejectedValueOnce(new TypeError('offline'))
    fetchMock.mockImplementation(async () => busy('5'))
    void client.get('/api/v1/a').catch(() => undefined)
    void client.get('/api/v1/b').catch(() => undefined)
    void client.get('/api/v1/c').catch(() => undefined)
    await flush()
    fetchMock.mockImplementation(async () => json(200, { ok: 1 }))
    for (const n of [1, 2, 3]) await expect(client.get(`/api/v1/y${n}`)).resolves.toEqual({ ok: 1 })
  })
})
