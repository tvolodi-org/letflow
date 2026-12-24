// @vitest-environment jsdom
/**
 * T-5192 (GUI audit F31, BP-TENANT-ADMIN-16): the appearance settings screen speaks the UI language.
 *
 * The read of 23 Dec 2026 found four English literals in the screen: the title, the confirmation under it, the
 * label of the colour field and the title of the swatch. They were written straight into the component, so a ru or
 * a kk administrator read English. Now the screen reads its texts from its own catalog
 * (`appearanceSettingsMessages.ts`) and the word of the Save button from the glossary.
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, screen } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import userEvent from '@testing-library/user-event'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { renderWithAccess } from '@/auth/access/testing'
import { GLOSSARY } from '@/i18n/glossary'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { ToastContainer } from '@/components/ui/Toast'
import { clearAllToasts } from '@/hooks/useToast'
import { appearanceSettingsMessages } from '../appearanceSettingsMessages'
expect.extend(jestDomMatchers)

// The cards of the screen below the form: they have their own catalogs and their own requests.
vi.mock('../CompanyNameTimezone', () => ({ CompanyNameTimezone: () => null }))
vi.mock('../TenantLayoutDefault', () => ({ TenantLayoutDefault: () => null }))
vi.mock('../ConclusionWarnings', () => ({ ConclusionWarnings: () => null }))
vi.mock('../ModuleSettings', () => ({ ModuleSettings: () => null }))
vi.mock('../CompanyLogo', () => ({ CompanyLogo: () => null }))
vi.mock('../CompanyConfigBundle', () => ({ CompanyConfigBundle: () => null }))

vi.mock('@/api/tenantSettings', () => ({
  tenantSettingsApi: { patchBrandColorPrimary: vi.fn().mockResolvedValue({}) },
}))

import AppearanceSettingsPage from '../AppearanceSettingsPage'

/** The English texts the screen carried before T-5192 (GUI audit F31). */
const OLD_ENGLISH = [
  'Appearance',
  'Appearance settings saved. The new colour is applied on this screen.',
  'Currently applied colour',
  'Primary brand colour',
  'Save',
  'Saving…',
]

afterEach(() => {
  cleanup()
  clearAllToasts()
})

/** Renders the screen in the language. */
function renderPage(locale: UiLocale) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  return renderWithAccess(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <AppearanceSettingsPage />
      <ToastContainer />
    </QueryClientProvider>,
    'tenantAdmin',
  )
}

/** Nothing of the old English texts is left on the screen. */
function expectNoEnglish() {
  const text = document.body.textContent ?? ''
  for (const literal of OLD_ENGLISH) {
    expect(text, `the screen still shows the English text '${literal}'`).not.toContain(literal)
  }
  // The title of the swatch is an attribute, not a text.
  expect(screen.getByTestId('appearance-settings-preview-swatch')).not.toHaveAttribute('title', 'Currently applied colour')
}

describe('T-5192 the appearance settings screen speaks the UI language', () => {
  it('ru: no English literal on the screen', async () => {
    const m = appearanceSettingsMessages.ru
    renderPage('ru')

    expectNoEnglish()

    expect(screen.getByRole('heading', { level: 2 })).toHaveTextContent(m.title)
    expect(screen.getByText(m.primaryColour)).toBeInTheDocument()
    expect(screen.getByTestId('appearance-settings-preview-swatch')).toHaveAttribute('title', m.currentColour)
    // the shared word of the screen comes from the glossary
    expect(screen.getByRole('button', { name: GLOSSARY['action.save'].ru })).toBeInTheDocument()

    // the confirmation and the toast of a saved colour
    await userEvent.setup().click(screen.getByRole('button', { name: GLOSSARY['action.save'].ru }))
    expect(await screen.findByText(m.saved)).toBeInTheDocument()
    expect(await screen.findByText(m.savedToast)).toBeInTheDocument()
    expectNoEnglish()
  })

  it('kk: same', async () => {
    const m = appearanceSettingsMessages.kk
    renderPage('kk')

    expectNoEnglish()

    expect(screen.getByRole('heading', { level: 2 })).toHaveTextContent(m.title)
    expect(screen.getByText(m.primaryColour)).toBeInTheDocument()
    expect(screen.getByTestId('appearance-settings-preview-swatch')).toHaveAttribute('title', m.currentColour)
    expect(screen.getByRole('button', { name: GLOSSARY['action.save'].kk })).toBeInTheDocument()

    await userEvent.setup().click(screen.getByRole('button', { name: GLOSSARY['action.save'].kk }))
    expect(await screen.findByText(m.saved)).toBeInTheDocument()
    expect(await screen.findByText(m.savedToast)).toBeInTheDocument()
    expectNoEnglish()
  })

  it('en: unchanged text', async () => {
    renderPage('en')

    expect(screen.getByRole('heading', { level: 2 })).toHaveTextContent('Appearance')
    expect(screen.getByText('Primary brand colour')).toBeInTheDocument()
    expect(screen.getByTestId('appearance-settings-preview-swatch')).toHaveAttribute('title', 'Currently applied colour')
    expect(screen.getByRole('button', { name: 'Save' })).toBeInTheDocument()

    await userEvent.setup().click(screen.getByRole('button', { name: 'Save' }))
    expect(await screen.findByText('Appearance settings saved. The new colour is applied on this screen.')).toBeInTheDocument()
    expect(await screen.findByText('Appearance settings saved.')).toBeInTheDocument()
  })
})
