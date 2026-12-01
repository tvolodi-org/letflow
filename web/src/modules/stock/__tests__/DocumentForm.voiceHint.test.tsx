// @vitest-environment jsdom
/** SR-8 (T-3526): the stock document form points to the mobile app (PWA) for voice input (network mocked). */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, screen } from '@testing-library/react'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { LIST, fakeMasters, renderStock, withPost } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn(), postWithHeaders: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

afterEach(() => {
  cleanup()
  vi.unstubAllEnvs()
  useUiLocaleStore.setState({ choice: null })
})

async function openNewForm(kind: string, locale: UiLocale = 'en') {
  fakeMasters(clientMock)
  clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
  useUiLocaleStore.setState({ choice: locale })
  renderStock(`${LIST}/new?kind=${kind}`, withPost)
  await screen.findByTestId('document-form')
}

describe('voice input hint on the stock document form', () => {
  it.each([
    ['en', 'Voice input is in the mobile app:', 'open'],
    ['ru', 'Голосовой ввод есть в мобильном приложении:', 'открыть'],
    ['kk', 'Дауыспен енгізу мобильді қосымшада бар:', 'ашу'],
  ] as const)('%s: text and a link to the default PWA address in a new tab', async (locale, text, linkName) => {
    await openNewForm('receipt', locale)
    const hint = screen.getByTestId('voice-input-hint')
    expect(hint).toHaveTextContent(`${text} ${linkName}`)
    const link = screen.getByRole('link', { name: linkName })
    expect(link).toHaveAttribute('href', 'https://pwa.letflow.qa.bizdala.com')
    expect(link).toHaveAttribute('target', '_blank')
    expect(link.getAttribute('rel')).toContain('noopener')
  })

  it('takes the address from VITE_PWA_URL, on the issue variant too', async () => {
    vi.stubEnv('VITE_PWA_URL', 'https://pwa.example.test/app')
    await openNewForm('issue')
    expect(screen.getByRole('link', { name: 'open' })).toHaveAttribute('href', 'https://pwa.example.test/app')
  })

  it.each(['', '   ', 'pwa.example.test', 'javascript:alert(1)'])('shows no hint when the configured address is %j', async (value) => {
    vi.stubEnv('VITE_PWA_URL', value)
    await openNewForm('receipt')
    expect(screen.queryByTestId('voice-input-hint')).not.toBeInTheDocument()
  })
})
