/** T-4362 (BP-PLATFORM-48): the READ-ONLY client of the QA Mailpit (option A of the PM, 10 Dec 2026): it allows the GET
 *  method ONLY and refuses any other before a request is made. It finds the mail of THIS run by the recipient address and by
 *  arrival after the run started, and returns text read out of the body by a pattern the scenario names. The value read
 *  (the one-time password) is never printed, logged or put in an error here. Reached through the user tunnel
 *  qa-mailtrap-tunnel.service on http://127.0.0.1:8025 (loopback only, no login). */

export const MAILPIT_BASE = 'http://127.0.0.1:8025'

export type FetchLike = (url: string, init: { method: string }) => Promise<{ ok: boolean; status: number; json(): Promise<unknown> }>

/** The one door to the network of this module: GET only. */
export async function mailpitGet(path: string, fetchImpl: FetchLike = fetch as unknown as FetchLike, method = 'GET', base = MAILPIT_BASE): Promise<unknown> {
  if (method !== 'GET') throw new Error(`mailpit: method ${method} refused, this client reads only (GET)`)
  const res = await fetchImpl(`${base}${path}`, { method: 'GET' })
  if (!res.ok) throw new Error(`mailpit: GET ${path.split('?')[0]} answered ${res.status}`)
  return res.json()
}

/** True when the tunnel answers; false means the scenario is NOT RUN (the tunnel is down), never a red tenant. */
export async function mailpitReachable(fetchImpl?: FetchLike, base = MAILPIT_BASE): Promise<boolean> {
  try {
    await mailpitGet('/api/v1/messages?limit=1', fetchImpl, 'GET', base)
    return true
  } catch {
    return false
  }
}

interface Summary {
  ID: string
  Subject: string
  Created: string
  To: { Address: string }[]
}

/** The mail of this run: its subject and its text body. */
export interface FoundMail {
  subject: string
  text: string
}

/** The newest mail to `to`, created at or after `since` (ms), whose subject contains `subject`: its subject and its text
 *  body (T-4372: the run keeps the WORDS of the mail, so the reader of the run does not need a picture of it). Undefined
 *  while it has not arrived. */
export async function findMail(
  q: { to: string; since: number; subject?: string },
  fetchImpl?: FetchLike,
  base = MAILPIT_BASE,
): Promise<FoundMail | undefined> {
  const list = (await mailpitGet(`/api/v1/messages?limit=500`, fetchImpl, 'GET', base)) as { messages?: Summary[] }
  const want = q.to.toLowerCase()
  const hit = (list.messages ?? [])
    .filter((m) => m.To.some((t) => t.Address.toLowerCase() === want) && Date.parse(m.Created) >= q.since && (!q.subject || m.Subject.includes(q.subject)))
    .sort((a, b) => Date.parse(b.Created) - Date.parse(a.Created))[0]
  if (!hit) return undefined
  const full = (await mailpitGet(`/api/v1/message/${encodeURIComponent(hit.ID)}`, fetchImpl, 'GET', base)) as { Text?: string }
  return { subject: hit.Subject, text: full.Text ?? '' }
}

/** The text body of the newest mail to `to` (the shape the mail step of T-4362 used; the step of T-4372 reads the
 *  subject too, with findMail/3). */
export async function findMailText(
  q: { to: string; since: number; subject?: string },
  fetchImpl?: FetchLike,
  base = MAILPIT_BASE,
): Promise<string | undefined> {
  return (await findMail(q, fetchImpl, base))?.text
}

/** First capture group of `pattern` (multi-line) in `text`. The error never holds the text. */
export function extractFirst(text: string, pattern: string): string {
  const m = new RegExp(pattern, 'm').exec(text)
  if (!m || m[1] === undefined) throw new Error('the mail has no text matching the pattern')
  return m[1].trim()
}
