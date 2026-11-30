/** requestGate — T-3465 (SR-7). At most `MAX_IN_FLIGHT` API requests of this tab wait for an answer at once; the
 *  others queue here instead of being refused by the server.
 *
 *  Why 3: the server gives one company `max(global cap / active companies, 1)` slots, which was 4 on QA when the owner
 *  saw the refusals (18 / 4). 3 leaves one slot for a second user or tab of the same company.
 *
 *  Two queues: the reads nobody is waiting for (preferences, notifications, the error-queue badge) are sent only when
 *  no first-screen request is queued. A queued request is sent anyway after `MAX_QUEUE_MS`, so a request that never
 *  answers cannot freeze the app. The slot is held only until the response headers arrive, which is when the server
 *  releases its own slot: a long download or a retry wait holds none. */

export const MAX_IN_FLIGHT = 3
export const MAX_QUEUE_MS = 10_000

const BACKGROUND_PATHS = ['/api/v1/me/preferences', '/api/v1/me/notifications', '/api/v1/dlq']

/** True for a read that the first screen does not wait for. `path` may carry a query string. */
export function isBackgroundRead(method: string, path: string): boolean {
  return method.toUpperCase() === 'GET' && BACKGROUND_PATHS.includes(path.split('?')[0])
}

type Release = () => void

let inFlight = 0
const first: Array<() => void> = []
const background: Array<() => void> = []
const queueTimers = new Set<ReturnType<typeof setTimeout>>()
/** Bumped by the test reset: a release from before it counts for nothing. */
let generation = 0

function take(): Release {
  inFlight += 1
  const takenIn = generation
  let released = false
  return () => {
    if (released || takenIn !== generation) return
    released = true
    inFlight -= 1
    pump()
  }
}

function pump(): void {
  while (inFlight < MAX_IN_FLIGHT) {
    const next = first.shift() ?? background.shift()
    if (!next) return
    next()
  }
}

function enqueue(queue: Array<() => void>): Promise<Release> {
  return new Promise((resolve) => {
    const grant = () => {
      clearTimeout(timer)
      queueTimers.delete(timer)
      resolve(take())
    }
    const timer = setTimeout(() => {
      const at = queue.indexOf(grant)
      if (at >= 0) queue.splice(at, 1)
      grant()
    }, MAX_QUEUE_MS)
    queueTimers.add(timer)
    queue.push(grant)
  })
}

/** A slot for one request. A first-screen request with a free slot gets it at once (a function, not a promise, so the
 *  request leaves in the same tick); everything else is a promise of the slot. A background read always waits one
 *  microtask, so that first-screen requests started by the same render are counted before it. */
export function acquireSlot(isBackground: boolean): Release | Promise<Release> {
  if (!isBackground) return inFlight < MAX_IN_FLIGHT && first.length === 0 ? take() : enqueue(first)
  const slot = enqueue(background)
  queueMicrotask(pump)
  return slot
}

/** Test hook (run after every case by tests/support/vitest.setup.ts): forget every slot and queued request. */
export function _resetRequestGate(): void {
  generation += 1
  queueTimers.forEach((timer) => clearTimeout(timer))
  queueTimers.clear()
  inFlight = 0
  first.length = 0
  background.length = 0
}
