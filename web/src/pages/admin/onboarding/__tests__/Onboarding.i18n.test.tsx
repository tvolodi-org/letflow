// @vitest-environment jsdom
/** T-5202 (GUI audit F31): RegisterTenantPage, OnboardingProgressPage and OnboardingResultPage read their texts from
 *  onboardingMessages.ts, so no English literal of those files is on the screen in ru or kk; en is unchanged. */
import { describe, it, expect, vi, afterEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup, fireEvent, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: vi.fn(() => ({ session: { token: 'tok', display_name: 'Op' } })),
}))
vi.mock('@/api/client', () => ({ client: { post: vi.fn(), get: vi.fn() } }))

import RegisterTenantPage from '../RegisterTenantPage'
import OnboardingProgressPage from '../OnboardingProgressPage'
import OnboardingResultPage from '../OnboardingResultPage'
import { onboardingMessages } from '../onboardingMessages'
import { renderWithAccess } from '@/auth/access/testing'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'

const RECORD = {
  id: 'ob-1', tenant_id: 't-1', slug: 'newco', hostname: 'newco.example.com', created_at: '2026-10-13T00:00:00Z',
  login: { loginable: false, status: 'not_yet_loginable', idp_realm_id: null, next_steps: [] },
  administrator: {
    state: 'pending', message: 'm', grant_id: 'g-1', next_steps: [],
    not_provisioned: [{ field: 'admin_name', value: 'x' }],
  },
  ignored_fields: ['foo'],
}

const REGISTER_ENGLISH = [
  'Register Tenant', 'Slug', 'Display Name', 'Admin Email (optional)', 'Hostname', 'Identity Realm ID (optional)',
  'The administrator e-mail is optional.', 'Stored as a pending tenant administrator.',
  'Leave empty if the realm does not exist yet', 'The realm and the first administrator',
]
const PROGRESS_ENGLISH = ['Onboarding in Progress', 'Setting up tenant', 'Onboarding ID:']
const RESULT_ENGLISH = [
  'Tenant created, but not yet loginable', 'Slug', 'Hostname', 'Login', 'Not yet loginable', 'Administrator',
  'Administrator pending', 'Grant ID:', 'Details you entered that were not used:', 'Fields not used by the server',
  'The following request fields were received', 'Bind an identity realm', 'Bind realm', 'Realm ID', 'Back to Admin',
]

function setLocale(l: UiLocale) { useUiLocaleStore.getState().setLocaleTransient(l) }
function page(path: string, element: React.ReactElement, state?: unknown) {
  return renderWithAccess(
    <MemoryRouter initialEntries={[{ pathname: path, state }]}>
      <Routes><Route path="/admin/onboarding/*" element={element} /><Route path="/admin/onboarding/:onboardingId/*" element={element} /></Routes>
    </MemoryRouter>,
    'platformAdmin',
  )
}
// The text of the screen AND its aria-labels (textContent does not see an attribute).
function screenText(): string {
  const labels = Array.from(document.querySelectorAll('[aria-label]')).map((e) => e.getAttribute('aria-label'))
  return [document.body.textContent ?? '', ...labels].join('\n')
}
function expectNoEnglish(list: string[], locale: string) {
  const text = screenText()
  for (const t of list) expect(text.includes(t), `${locale}: "${t}" is still English on the screen`).toBe(false)
}

afterEach(() => { cleanup(); setLocale('en') })

describe('onboarding screens i18n (T-5202)', () => {
  it('en: unchanged text on all three screens', () => {
    page('/admin/onboarding/new', <RegisterTenantPage />)
    expect(screen.getByRole('button', { name: 'Register Tenant' })).toBeInTheDocument()
    expect(screen.getByLabelText('Slug')).toBeInTheDocument()
    cleanup()
    page('/admin/onboarding/ob-1/progress', <OnboardingProgressPage />)
    expect(screen.getByRole('heading', { name: 'Onboarding in Progress' })).toBeInTheDocument()
    cleanup()
    page('/admin/onboarding/ob-1/result', <OnboardingResultPage />, { record: RECORD })
    expect(screen.getByText('Bind an identity realm')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Back to Admin' })).toBeInTheDocument()
  })

  it.each(['ru', 'kk'] as const)('%s: RegisterTenantPage has no English literal, errors included', async (locale) => {
    setLocale(locale)
    page('/admin/onboarding/new', <RegisterTenantPage />)
    expectNoEnglish(REGISTER_ENGLISH, locale)
    fireEvent.click(document.querySelector('button')!)
    await waitFor(() => expect(document.body.textContent).not.toMatch(/is required/))
    expectNoEnglish(['Slug is required', 'Hostname is required', 'Display name is required'], locale)
  })

  it.each(['ru', 'kk'] as const)('%s: OnboardingProgressPage has no English literal', (locale) => {
    setLocale(locale)
    page('/admin/onboarding/ob-1/progress', <OnboardingProgressPage />)
    expectNoEnglish(PROGRESS_ENGLISH, locale)
    expect(screen.queryByRole('status', { name: 'Onboarding in progress' })).toBeNull()
  })

  it.each(['ru', 'kk'] as const)('%s: OnboardingResultPage has no English literal', (locale) => {
    setLocale(locale)
    page('/admin/onboarding/ob-1/result', <OnboardingResultPage />, { record: RECORD })
    expectNoEnglish(RESULT_ENGLISH, locale)
    expect(screen.queryByRole('button', { name: 'Back to Admin' })).toBeNull()
  })

  it.each(['ru', 'kk'] as const)('%s: no English value of the catalogue is on any of the three screens', (locale) => {
    setLocale(locale)
    const en = onboardingMessages.en as Record<string, string>
    const loc = onboardingMessages[locale] as Record<string, string>
    const own = Object.entries(en).filter(([k, t]) => !t.includes('{') && t !== loc[k])
    for (const [path, el, state] of [
      ['/admin/onboarding/new', <RegisterTenantPage />, undefined],
      ['/admin/onboarding/ob-1/progress', <OnboardingProgressPage />, undefined],
      ['/admin/onboarding/ob-1/result', <OnboardingResultPage />, { record: RECORD }],
    ] as [string, React.ReactElement, unknown][]) {
      page(path, el, state)
      const text = screenText()
      for (const [key, t] of own) expect(text.includes(t), `${locale}: ${key} = "${t}" on ${path}`).toBe(false)
      cleanup()
    }
  })

  it.each(['ru', 'kk'] as const)('%s: OnboardingResultPage restore-failed state has no English literal', (locale) => {
    setLocale(locale)
    page('/admin/onboarding/ob-1/result', <OnboardingResultPage />)
    expectNoEnglish(['Could not restore onboarding state', 'Start over', 'The onboarding record for this page'], locale)
  })
})
