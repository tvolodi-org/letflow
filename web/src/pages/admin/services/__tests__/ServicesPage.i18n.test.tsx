// @vitest-environment jsdom
/** T-5202 (GUI audit F31): ServicesPage reads its texts from servicesMessages.ts and the glossary, so no
 *  English literal of ServicesPage.tsx is on the screen in ru or kk. */
import { describe, it, expect, vi, afterEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup, fireEvent, act } from '@testing-library/react'
expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: vi.fn(() => ({ session: { roles: ['platform-admin'], token: 't' } })),
}))
vi.mock('@/api/useTenantScopedQueryKeys', () => ({
  useTenantScopedQueryKeys: vi.fn(() => ({ admin: { services: () => ['services'] } })),
}))

const SERVICE = {
  service_id: 'svc-1', endpoint_url: 'https://example.test/svc', request_schema: '{}', response_schema: '{}',
  required_auth: 'none', timeout_ms: 5000, max_retries: 0, scope: 'global', owner_tenant_id: null,
  created_at: '2026-01-01T00:00:00Z', updated_at: '2026-01-01T00:00:00Z',
}
// The rows the page renders: a test can put a retired service in the list.
const rows = vi.hoisted(() => ({ items: [] as Record<string, unknown>[] }))
vi.mock('@tanstack/react-query', () => ({
  useQuery: () => ({ data: { items: rows.items, next_cursor: null }, isLoading: false, isError: false, error: null, refetch: vi.fn() }),
  useMutation: () => ({ mutate: vi.fn(), isPending: false, isError: false, error: null }),
  useQueryClient: () => ({ invalidateQueries: vi.fn() }),
}))
rows.items = [SERVICE]

import ServicesPage from '../ServicesPage'
import { renderWithAccess } from '@/auth/access/testing'
import { servicesMessages } from '../servicesMessages'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'

// The English literals ServicesPage.tsx carried before T-5202.
const OLD_ENGLISH = [
  'Services', '+ Register service', 'Service ID', 'Owner tenant', 'Actions', 'Edit scope',
  'Publish new version', 'Retire', 'Delete', 'Tenant-scoped', 'Global',
]
const DIALOG_ENGLISH = ['Register service', 'Global (all tenants)', 'Owner tenant ID', 'Auth method', 'Request schema', 'Response schema', 'Cancel', 'Register']

function renderIn(locale: UiLocale) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  return renderWithAccess(<ServicesPage />, 'platformAdmin')
}
async function open(label: string) {
  fireEvent.click(screen.getByRole('button', { name: label }))
  await act(async () => { await new Promise((r) => setTimeout(r, 0)) })
}

afterEach(() => {
  cleanup()
  rows.items = [SERVICE]
  useUiLocaleStore.getState().setLocaleTransient('en')
})

describe('ServicesPage i18n (T-5202)', () => {
  it('en: unchanged text', () => {
    renderIn('en')
    expect(screen.getByRole('heading', { name: 'Services' })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: '+ Register service' })).toBeInTheDocument()
    expect(screen.getByText('Owner tenant')).toBeInTheDocument()
  })

  it.each(['ru', 'kk'] as const)('%s: no English literal on the list or in the register dialog', async (locale) => {
    const { container } = renderIn(locale)
    for (const t of OLD_ENGLISH) expect(screen.queryByText(t), `${locale}: ${t}`).toBeNull()
    // T-5434: the menu of the row holds the moved actions; open it and read it too
    fireEvent.click(document.querySelector('[data-testid^="service-actions-"]')!)
    for (const t of ['Edit scope', 'Retire', 'Delete']) expect(screen.queryByText(t), `${locale}: ${t}`).toBeNull()
    expect(screen.getAllByRole('menuitem')).toHaveLength(3)
    await open(servicesMessages[locale].registerButton)
    for (const t of DIALOG_ENGLISH) expect(screen.queryByText(t), `${locale}: ${t}`).toBeNull()
    expect(container.ownerDocument.body.textContent).not.toMatch(/Failed to|Registering/)
    // Every moved literal: the English column of the catalogue itself is the list (53 rows, none retyped by hand).
    const body = (container.ownerDocument.body.textContent ?? '').replaceAll('OAuth2', '') // the protocol name stays English
    const en = servicesMessages.en as Record<string, string>
    for (const [key, text] of Object.entries(en)) {
      if (text.includes('{') || text === (servicesMessages[locale] as Record<string, string>)[key]) continue
      expect(body, `${locale}: ${key} = ${text}`).not.toContain(text)
    }
  })

  // T-5434: the row of a retired SERVICE is locked with its own word. The 409 text of the retire
  // route speaks of a version, and the row of this screen is a service.
  it('a retired service row is locked with the word of a service, not the word of a version', () => {
    rows.items = [{ ...SERVICE, status: 'RETIRED' }]
    renderIn('en')
    fireEvent.click(document.querySelector('[data-testid^="service-actions-"]')!)
    const item = screen.getByTestId('service-retire')
    expect(item).toHaveAttribute('aria-disabled', 'true')
    expect(item).toHaveTextContent(servicesMessages.en.retiredLocked)
    expect(item).not.toHaveTextContent(servicesMessages.en.retire409)
  })
})
