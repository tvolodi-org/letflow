/** T-5426: the reads of the frame (AppShell) around a harness screen. Apart from HarnessFrame so a fixture can
 *  import them without the shell's import chain. */
import type { FixtureRoute } from './types'

const get = (path: string, body: unknown): FixtureRoute => ({
  match: (p, method) => method === 'GET' && p === path,
  reply: () => ({ status: 200, body }),
})

/** What the frame reads, answered "nothing to show" so no banner of the frame covers a screen. A screen's own
 *  route for the same path comes first. */
export const FRAME_ROUTES: FixtureRoute[] = [
  get('/health', { status: 'ok' }),
  get('/api/v1/me/preferences', { preferences: {}, effective: {}, tenant_defaults: {} }),
  get('/api/v1/me/notifications', { items: [], unread_count: 0, next_cursor: null }),
  get('/api/v1/me/menu', { items: [], groups: [] }),
  get('/api/v1/me/memberships', { items: [] }),
  get('/api/v1/me/modules', { installed_modules: [] }),
  get('/api/v1/definitions/startable', { items: [], truncated: false }),
  get('/api/v1/dlq', { items: [], next_cursor: null }),
]
