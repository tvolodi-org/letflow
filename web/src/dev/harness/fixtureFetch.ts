/** The harness's data seam (task S0d): while a harness screen is mounted, `window.fetch` is answered from the
 *  screen's fixture routes. Screens and the query layer are unchanged; a request no fixture matches is answered
 *  404 and logged, never sent to a network. The real fetch is restored on cleanup. */
import type { FixtureRoute, HarnessState } from './types'

const PROBLEM_500 = { type: 'about:blank', title: 'Fixture error', status: 500 }

function jsonResponse(status: number, body: unknown, headers?: Record<string, string>): Response {
  // T-2042: a fixture may answer real bytes (a photo) with a Blob; its own type is the Content-Type.
  // REQ-943: the bytes of a print answer carry the headers of the answer (the layout it carries, the name of the
  // file), so the own headers of the fixture are merged into the binary answer too.
  if (body instanceof Blob) return new Response(body, { status, headers: { 'Content-Type': body.type || 'application/octet-stream', ...headers } })
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', ...headers } })
}

/** Requests answered but not yet settled; the loading state's never-answered ones are not counted. */
let inFlight = 0
export function pendingFixtureRequests(): number {
  return inFlight
}

/** A screen that drives itself after mount (picks a file, presses a button) holds the ready signal until done. */
export function holdHarnessReady(): () => void {
  inFlight += 1
  let released = false
  return () => {
    if (!released) {
      released = true
      inFlight -= 1
    }
  }
}

function parseBody(raw: unknown): unknown {
  if (typeof raw !== 'string') return undefined
  try {
    return JSON.parse(raw)
  } catch {
    return undefined
  }
}

/** `fallback` (T-5426: the reads of the frame around a screen) answers what no route of the screen matches, always
 *  with its `default` reply: the state of a shot is the state of the screen, not of the frame. */
export function makeFixtureFetch(routes: FixtureRoute[], state: HarnessState, fallback: FixtureRoute[] = []): typeof window.fetch {
  return (input, init) => {
    const raw = typeof input === 'string' ? input : input instanceof URL ? input.href : input.url
    const path = new URL(raw, 'http://harness.invalid').pathname
    const method = (init?.method ?? (typeof input === 'object' && 'method' in input ? input.method : 'GET')).toUpperCase()
    const own = routes.find(r => r.match(path, method))
    const route = own ?? fallback.find(r => r.match(path, method))
    if (!route) {
      console.warn(`[harness] no fixture for ${method} ${path}`)
      return Promise.resolve(jsonResponse(404, { title: 'No fixture', status: 404 }))
    }
    const asked: HarnessState = own ? state : 'default'
    if (asked === 'loading' || route.pending) return new Promise<Response>(() => {})
    if (asked === 'error') return Promise.resolve(jsonResponse(500, PROBLEM_500))
    const { status, body, headers } = route.reply(asked, path, parseBody(init?.body))
    inFlight += 1
    return Promise.resolve(jsonResponse(status, body, headers)).finally(() => {
      inFlight -= 1
    })
  }
}

/** Installs the fixture fetch; returns the restore function. */
export function installFixtureFetch(routes: FixtureRoute[], state: HarnessState, fallback?: FixtureRoute[]): () => void {
  const original = window.fetch
  window.fetch = makeFixtureFetch(routes, state, fallback)
  return () => {
    window.fetch = original
  }
}
