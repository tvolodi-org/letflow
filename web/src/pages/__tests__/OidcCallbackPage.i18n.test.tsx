// @vitest-environment jsdom
import { afterEach, describe, expect, it, vi } from 'vitest'
import { cleanup, render, screen } from '@testing-library/react'
import OidcCallbackPage from '@/pages/OidcCallbackPage'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'

vi.mock('react-router-dom', () => ({ useNavigate: () => vi.fn() }))
vi.mock('@/auth/AuthContext', () => ({ useAuth: () => ({ setSession: vi.fn() }) }))
vi.mock('@/auth/OidcManager', () => ({
  getOidcManager: vi.fn(() => new Promise(() => {})),
}))
vi.mock('@/api/client', () => ({ setToken: vi.fn() }))
vi.mock('@/auth/tenantConfig', () => ({ resolveRealmFromUrl: vi.fn(() => null), clearRealmSlug: vi.fn() }))

afterEach(() => {
  cleanup()
  useUiLocaleStore.setState({ choice: 'en' })
})

describe('OidcCallbackPage i18n (GUI audit F31)', () => {
  it('en: unchanged text', () => {
    useUiLocaleStore.setState({ choice: 'en' })
    render(<OidcCallbackPage />)
    expect(screen.getByTestId('oidc-callback-status').textContent).toBe('Completing sign-in...')
  })
  it.each(['ru', 'kk'] as const)('%s: no English literal', (l) => {
    useUiLocaleStore.setState({ choice: l })
    render(<OidcCallbackPage />)
    expect(screen.getByTestId('oidc-callback-status').textContent).not.toContain('Completing sign-in')
  })
})
