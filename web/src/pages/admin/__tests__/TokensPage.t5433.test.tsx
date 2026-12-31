// @vitest-environment jsdom
/**
 * T-5433: the Tokens page uses the shared header, the shared fields and the shared dialogs (GUI audit of
 * 29 Dec, company administration slice 3, G5): no field is made by hand, the page has one header, the
 * revoke question is the shared dialog, the new token is shown once with Copy and the sentence that it is
 * not shown again, and the status is a pill (a word and a mark) and not a colour alone.
 */
import { describe, it, expect, vi, afterEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup, waitFor, fireEvent } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/auth/AuthContext')>()
  return {
    ...actual,
    useAuth: () => ({
      session: {
        token: 'header.' + btoa(JSON.stringify({ sub: 'admin-id' })) + '.sig',
        display_name: 'Admin',
        loginSource: 'oidc' as const,
        tenant_slug: null,
        tenant_display_name: null,
        tenant_id: 'tenant-1',
        tenant_type: null,
      },
      isAuthenticated: true,
      isLoading: false,
      loginSource: 'oidc' as const,
      login: vi.fn(),
      logout: vi.fn(),
      setSession: vi.fn(),
    }),
  }
})

import TokensPage from '@/pages/admin/TokensPage'
import { renderWithAccess } from '@/auth/access/testing'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { tokensMessages } from '../tokensMessages'

const TOKEN = {
  id: 'tok-1',
  user_id: 'u-1',
  issuer_user_id: null,
  roles: ['SOME_ROLE'],
  status: 'active',
  created_at: '2026-10-01T00:00:00Z',
  expires_at: null,
  revoked_at: null,
}
const USER = { id: 'u-1', username: 'u-1', display_name: 'Owner', email: 'o@example.com', status: 'active', auth_source: 'internal' }
/** The roles of the company: the form of a token ticks them from this list (T-5433). */
const ROLE = { id: 'r-1', name: 'SOME_ROLE', is_system: true, permissions: [] }
const ISSUED = {
  token_id: 'tok-2',
  token_value: 'lf-secret-value',
  user_id: 'u-1',
  roles: ['SOME_ROLE'],
  expires_at: null,
  created_at: '2026-12-01T00:00:00Z',
}

/** The shape of the answer the stub gives; the client reads json/text/headers. */
interface FakeResponse {
  ok: boolean
  status: number
  statusText: string
  json: () => Promise<unknown>
  text: () => Promise<string>
  headers: { get: () => null }
}

/** One call of the stub: the method, the path and the body it sent. */
interface StubCall {
  method: string
  url: string
  body: unknown
}
let stubCalls: StubCall[] = []

/** The stub answers the read of the list and the issue; the issue gives the one-time value. */
function stubNetwork() {
  stubCalls = []
  const fetchMock = vi.fn(async (url: string, init?: RequestInit): Promise<FakeResponse> => {
    const path = String(url).split('?')[0]
    const method = init?.method ?? 'GET'
    stubCalls.push({
      method,
      url: path,
      body: typeof init?.body === 'string' ? JSON.parse(init.body) : undefined,
    })
    let body: unknown
    if (method === 'POST' && path.endsWith('/identity/tokens')) body = ISSUED
    else if (path.endsWith('/identity/tokens')) body = { items: [TOKEN] }
    else if (path.endsWith('/identity/roles')) body = { items: [ROLE] }
    else body = { items: [USER], next_cursor: null, count: 1 }
    return { ok: true, status: 200, statusText: 'OK', json: async () => body, text: async () => JSON.stringify(body), headers: { get: () => null } }
  })
  vi.stubGlobal('fetch', fetchMock)
  return fetchMock
}

function renderPage() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false }, mutations: { retry: false } } })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter>
        <TokensPage />
      </MemoryRouter>
    </QueryClientProvider>,
    'tenantAdmin',
  )
}

const filled = () => Array.from(document.querySelectorAll('.lf-btn--primary')).map((b) => b.textContent)

afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
  vi.clearAllMocks()
  useUiLocaleStore.getState().setLocaleTransient('en')
})

describe('T-5433 the Tokens page uses the shared parts', () => {
  it('has the shared page header and no hand-made field', async () => {
    stubNetwork()
    renderPage()
    const m = tokensMessages.en
    expect(screen.getByTestId('page-header')).toHaveTextContent(m.title)
    await waitFor(() => expect(screen.getAllByTestId('datatable-row')).toHaveLength(1))
    // The issue form: the user chooser, the roles and the expiry are shared fields.
    fireEvent.click(screen.getByRole('button', { name: m.issueAction }))
    expect(screen.getByLabelText(new RegExp(`^${m.targetUser}`)).closest('.lf-field')).not.toBeNull()
    // The roles are a shared field group (a set of ticked boxes), not a hand-made input.
    expect(screen.getByRole('group', { name: m.roleSet }).closest('.lf-field')).not.toBeNull()
    // The expiry is the shared date-time field (a group of the two halves).
    expect(screen.getByRole('group', { name: m.expiryDate }).closest('.lf-field')).not.toBeNull()
    // The target user is a shared choice field with the shared chrome.
    expect(screen.getByLabelText(new RegExp(`^${m.targetUser}`)).tagName).toBe('SELECT')
    expect(screen.getByLabelText(new RegExp(`^${m.targetUser}`)).closest('.lf-control')).not.toBeNull()
  })

  it('one filled button: the one of the open form', () => {
    stubNetwork()
    renderPage()
    const m = tokensMessages.en
    expect(filled()).toEqual([m.issueAction])
    fireEvent.click(screen.getByRole('button', { name: m.issueAction }))
    expect(filled()).toEqual([m.issueSubmit])
  })

  it('the revoke question is the shared dialog', async () => {
    stubNetwork()
    renderPage()
    const m = tokensMessages.en
    await waitFor(() => expect(screen.getAllByTestId('datatable-row')).toHaveLength(1))
    fireEvent.click(screen.getByRole('button', { name: m.revoke }))
    const dialog = screen.getByRole('dialog')
    expect(dialog).toHaveClass('lf-dialog')
    expect(dialog).toHaveTextContent(m.revokeText)
    expect(dialog).toHaveTextContent(m.revokeConfirm)
  })

  it('the new token is shown once, with Copy and the sentence that it is not shown again', async () => {
    stubNetwork()
    renderPage()
    const m = tokensMessages.en
    await waitFor(() => expect(screen.getAllByTestId('datatable-row')).toHaveLength(1))
    fireEvent.click(screen.getByRole('button', { name: m.issueAction }))
    fireEvent.change(screen.getByLabelText(new RegExp(`^${m.targetUser}`)), { target: { value: 'u-1' } })
    fireEvent.click(await screen.findByTestId(`token-role-${ROLE.name}`))
    fireEvent.click(screen.getByRole('button', { name: m.issueSubmit }))
    const dialog = await screen.findByRole('dialog')
    expect(dialog).toHaveClass('lf-dialog')
    expect(screen.getByTestId('issued-token-value')).toHaveTextContent('lf-secret-value')
    expect(dialog).toHaveTextContent(m.shownOnce)
    expect(screen.getByRole('button', { name: m.copyToken })).toBeInTheDocument()
  })

  it('the status is a pill with a word and a mark, not a colour alone', async () => {
    stubNetwork()
    renderPage()
    const m = tokensMessages.en
    await waitFor(() => expect(screen.getAllByTestId('datatable-row')).toHaveLength(1))
    const pill = screen.getByTestId('token-status')
    expect(pill).toHaveTextContent(m.statusActive)
    expect(pill.querySelector('[data-testid="status-pill-glyph"]')).not.toBeNull()
    expect(pill).toHaveAttribute('data-tone', 'success')
  })

  it('a refusal of the server is shown in the shared banner, not as the server text', async () => {
    const fetchMock = vi.fn(async (url: string, init?: RequestInit): Promise<FakeResponse> => {
      const path = String(url).split('?')[0]
      const method = init?.method ?? 'GET'
      if (method === 'POST' && path.endsWith('/identity/tokens')) {
        return { ok: false, status: 422, statusText: 'Unprocessable', json: async () => ({ title: 'role unknown SECRET-ECHO' }), text: async () => 'SECRET-ECHO', headers: { get: () => null } }
      }
      const body = path.endsWith('/identity/tokens')
        ? { items: [TOKEN] }
        : path.endsWith('/identity/roles')
          ? { items: [ROLE] }
          : { items: [USER], next_cursor: null, count: 1 }
      return { ok: true, status: 200, statusText: 'OK', json: async () => body, text: async () => JSON.stringify(body), headers: { get: () => null } }
    })
    vi.stubGlobal('fetch', fetchMock)
    renderPage()
    const m = tokensMessages.en
    await waitFor(() => expect(screen.getAllByTestId('datatable-row')).toHaveLength(1))
    fireEvent.click(screen.getByRole('button', { name: m.issueAction }))
    fireEvent.change(screen.getByLabelText(new RegExp(`^${m.targetUser}`)), { target: { value: 'u-1' } })
    fireEvent.click(await screen.findByTestId(`token-role-${ROLE.name}`))
    fireEvent.click(screen.getByRole('button', { name: m.issueSubmit }))
    const banner = await screen.findByTestId('token-create-error')
    expect(banner.querySelector('.lf-banner')).not.toBeNull()
    expect(banner.textContent).not.toContain('SECRET-ECHO')
  })
  it('the roles of a new token are ticked from the list of the roles (T-5433)', async () => {
    stubNetwork()
    renderPage()
    const m = tokensMessages.en
    await waitFor(() => expect(screen.getAllByTestId('datatable-row')).toHaveLength(1))
    fireEvent.click(screen.getByRole('button', { name: m.issueAction }))
    const tick = await screen.findByTestId(`token-role-${ROLE.name}`)
    expect(tick).toBeInTheDocument()
    // At least one role is required and the error stands at the field.
    fireEvent.click(screen.getByRole('button', { name: m.issueSubmit }))
    expect(await screen.findByTestId('token-roles-field')).toHaveTextContent(m.rolesRequiredError)
    // The ticked role is sent with its name, as before.
    fireEvent.click(tick)
    fireEvent.change(screen.getByLabelText(new RegExp(`^${m.targetUser}`)), { target: { value: 'u-1' } })
    fireEvent.click(screen.getByRole('button', { name: m.issueSubmit }))
    await waitFor(() => expect(screen.getByTestId('issued-token-value')).toBeInTheDocument())
    const call = stubCalls.find((c) => c.method === 'POST')
    expect(call?.body).toMatchObject({ user_id: 'u-1', roles: [ROLE.name] })
  })

  it('the first column is the user, a token that was not revoked shows a dash (T-5433)', async () => {
    stubNetwork()
    renderPage()
    const m = tokensMessages.en
    await waitFor(() => expect(screen.getAllByTestId('datatable-row')).toHaveLength(1))
    expect(screen.getByTestId('datatable-header-name')).toHaveTextContent(m.colUser)
    // "Never" stays under "Expires"; a token that was not revoked shows a dash under "Revoked".
    expect(screen.getByTestId('datatable-cell-expires')).toHaveTextContent(m.never)
    expect(screen.getByTestId('datatable-cell-revoked')).toHaveTextContent('\u2014')
    expect(screen.getByTestId('datatable-cell-revoked')).not.toHaveTextContent(m.never)
    // The cell of the actions carries the class of the design system: a phone card has no "Actions" line.
    expect(screen.getByTestId('datatable-cell-actions')).toHaveClass('is-actions')
  })

  it('the question before the revoke names the token and its roles (T-5433)', async () => {
    stubNetwork()
    renderPage()
    const m = tokensMessages.en
    await waitFor(() => expect(screen.getAllByTestId('datatable-row')).toHaveLength(1))
    fireEvent.click(screen.getByRole('button', { name: m.revoke }))
    const target = await screen.findByTestId('token-revoke-target')
    expect(target).toHaveTextContent('Owner')
    expect(target).toHaveTextContent(ROLE.name)
  })
})
