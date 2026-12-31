/** Harness screens of T-5433: the Tokens page on the shared header, fields and dialogs.
 *  `t5433-tokens` (the list), `-issue` (the issue form open), `-issued` (the one-time value in the shared
 *  dialog), `-revoke` (the revoke question in the shared dialog). Invented data only. */
import { useEffect, type ReactElement } from 'react'
import { AuthContext } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ROLES, TENANT_ADMIN_ROLE } from '@/auth/access'
import type { AccessState } from '@/auth/access/types'
import TokensPage from '@/pages/admin/TokensPage'
import { AUTH } from '../importFixtures'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'

const ACCESS: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['TokensManage', 'MyAccessRead'] },
}

const USER = { id: 'u-1', username: 'ainur', display_name: 'Ainur S.', email: 'ainur@example.test', status: 'active', auth_source: 'internal' }
/** A second built-in role, taken from the access module (role names may not be written outside it). */
const SECOND_ROLE = ROLES[ROLES.length - 1]
const TOKENS = [
  { id: 't-1', user_id: 'u-1', issuer_user_id: 'u-1', roles: [TENANT_ADMIN_ROLE], status: 'active', created_at: '2026-10-01T00:00:00Z', expires_at: null, revoked_at: null },
  { id: 't-2', user_id: 'u-1', issuer_user_id: null, roles: [SECOND_ROLE], status: 'revoked', created_at: '2026-09-01T00:00:00Z', expires_at: '2026-12-01T00:00:00Z', revoked_at: '2026-09-02T00:00:00Z' },
  { id: 't-3', user_id: 'u-1', issuer_user_id: null, roles: [SECOND_ROLE], status: 'expired', created_at: '2026-01-01T00:00:00Z', expires_at: '2026-02-01T00:00:00Z', revoked_at: null },
]
const ISSUED = {
  token_id: 't-4',
  token_value: 'lf_live_9f2c1d4b7a6e5f8c3b2a1d0e9f8c7b6a',
  user_id: 'u-1',
  roles: [TENANT_ADMIN_ROLE],
  expires_at: null,
  created_at: '2026-12-01T00:00:00Z',
}

const routes: FixtureRoute[] = [
  {
    match: (p, m) => p === '/api/v1/identity/tokens' && m === 'GET',
    reply: () => ({ status: 200, body: { items: TOKENS } }),
  },
  {
    match: (p, m) => p === '/api/v1/identity/tokens' && m === 'POST',
    reply: () => ({ status: 200, body: ISSUED }),
  },
  {
    match: (p, m) => p.startsWith('/api/v1/identity/tokens/') && m === 'DELETE',
    reply: () => ({ status: 204, body: null }),
  },
  {
    match: (p, m) => p === '/api/v1/identity/users' && m === 'GET',
    reply: () => ({ status: 200, body: { items: [USER], next_cursor: null, count: 1 } }),
  },
  {
    // The roles of the company: the form of a token ticks them from this list (T-5433).
    match: (p, m) => p === '/api/v1/identity/roles' && m === 'GET',
    reply: () => ({ status: 200, body: { items: ROLES.map((name, i) => ({ id: `r-${i}`, name, is_system: true, permissions: [] })) } }),
  },
]

/** Runs the steps in order, each once its target exists, and holds the harness until `until` shows. */
function Driver({ steps, until, children }: { steps: Array<() => boolean>; until: string; children: ReactElement }) {
  useEffect(() => {
    const release = holdHarnessReady()
    let next = 0
    let tries = 0
    const timer = window.setInterval(() => {
      if (next < steps.length && steps[next]()) next += 1
      if ((next === steps.length && document.querySelector(until)) || ++tries > 200) {
        window.clearInterval(timer)
        release()
      }
    }, 30)
    return () => {
      window.clearInterval(timer)
      release()
    }
  }, [steps, until])
  return children
}

const click = (find: () => HTMLElement | null) => () => {
  const el = find()
  el?.click()
  return el != null
}

/** Sets the value of a control the way a person would, so React sees the change. */
const setValue = (find: () => HTMLInputElement | HTMLSelectElement | null, value: string) => () => {
  const el = find()
  if (!el) return false
  const proto = el instanceof HTMLSelectElement ? HTMLSelectElement.prototype : HTMLInputElement.prototype
  Object.getOwnPropertyDescriptor(proto, 'value')?.set?.call(el, value)
  el.dispatchEvent(new Event('input', { bubbles: true }))
  el.dispatchEvent(new Event('change', { bubbles: true }))
  return true
}

const userSelect = () => document.querySelector<HTMLSelectElement>('[data-testid="token-user-field"] select')
/** The box of a role of the list (T-5433): the roles are ticked, not typed. */
const roleBox = (name: string) => document.querySelector<HTMLInputElement>(`[data-testid="token-role-${name}"]`)
const issueButton = () => Array.from(document.querySelectorAll<HTMLElement>('.lf-pagehead__actions .lf-btn--primary'))[0] ?? null
const submitButton = () => document.querySelector<HTMLElement>('[data-testid="token-issue-form"] .lf-btn--primary')
const revokeButton = () => document.querySelector<HTMLElement>('button.lf-btn--danger')

const OPEN_ISSUE = [click(issueButton)]
const ISSUE = [
  ...OPEN_ISSUE,
  setValue(userSelect, 'u-1'),
  click(() => roleBox(TENANT_ADMIN_ROLE)),
  click(submitButton),
]
const REVOKE = [click(revokeButton)]

function screen(name: string, page: ReactElement): HarnessScreen {
  return {
    name,
    routes,
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={ACCESS}>
          {page}
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  }
}

export const tokensT5433Screens: HarnessScreen[] = [
  screen('t5433-tokens', <TokensPage />),
  screen('t5433-tokens-issue', <Driver steps={OPEN_ISSUE} until='[data-testid="token-issue-form"]'><TokensPage /></Driver>),
  screen('t5433-tokens-issued', <Driver steps={ISSUE} until='[data-testid="token-issued-dialog"]'><TokensPage /></Driver>),
  screen('t5433-tokens-revoke', <Driver steps={REVOKE} until='[data-testid="token-revoke-dialog"]'><TokensPage /></Driver>),
]
