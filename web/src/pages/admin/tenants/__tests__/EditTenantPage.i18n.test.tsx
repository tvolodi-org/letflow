// @vitest-environment jsdom
/** T-5203 (GUI audit F31): EditTenantPage.tsx shows no English literal in ru or kk; en is unchanged. */
import { describe, it, expect, vi, afterEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup, fireEvent } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
expect.extend(jestDomMatchers)

vi.mock('@/api/tenants', () => ({
  tenantsApi: { getBySlug: vi.fn(), patch: vi.fn(), deactivate: vi.fn(), reactivate: vi.fn() },
}))

import { tenantsApi } from '@/api/tenants'
import EditTenantPage from '@/pages/admin/tenants/EditTenantPage'
import { renderWithAccess } from '@/auth/access/testing'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { editTenantMessages } from '../../platformScreensMessages'

// The English literals EditTenantPage.tsx carried before T-5203.
const OLD_ENGLISH = [
  'Edit Tenant', '← Back to tenants', 'Slug', 'Status', 'Deactivate', 'IDP Realm ID', 'Display name', 'Hostname',
  'Redirect URIs', '+ Add URI', 'Save', 'Cancel',
]
const DIALOG_ENGLISH = ['Deactivate tenant?', 'Deactivate']

async function renderIn(locale: UiLocale) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  vi.mocked(tenantsApi.getBySlug).mockResolvedValue({ slug: 'known-co', display_name: 'Known', idp_realm_id: 'known-realm', tenant_type: 'production', status: 'active' } as never)
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter initialEntries={['/admin/tenants/known-co/edit']}>
        <Routes><Route path="/admin/tenants/:slug/edit" element={<EditTenantPage />} /></Routes>
      </MemoryRouter>
    </QueryClientProvider>,
    'platformAdmin',
  )
  return await screen.findByTestId('edit-tenant-slug')
}

afterEach(() => { cleanup(); vi.clearAllMocks(); useUiLocaleStore.getState().setLocaleTransient('en') })

describe('EditTenantPage i18n (T-5203)', () => {
  it('en: unchanged text', async () => {
    await renderIn('en')
    expect(screen.getByRole('heading', { name: 'Edit Tenant' })).toBeInTheDocument()
    expect(screen.getByTestId('edit-tenant-status')).toHaveTextContent('active')
    expect(screen.getByRole('button', { name: 'Save' })).toBeInTheDocument()
    expect(screen.getByText('Redirect URIs')).toBeInTheDocument()
  })

  it.each(['ru', 'kk'] as const)('%s: no English literal on the form or in the deactivate dialog', async (locale) => {
    await renderIn(locale)
    for (const t of OLD_ENGLISH) expect(screen.queryByText(t), `${locale}: ${t}`).toBeNull()
    expect(screen.getByTestId('edit-tenant-status')).not.toHaveTextContent('active')
    fireEvent.click(screen.getByRole('button', { name: editTenantMessages[locale].deactivate }))
    expect(await screen.findByText(editTenantMessages[locale].deactivateTitle)).toBeInTheDocument()
    for (const t of DIALOG_ENGLISH) expect(screen.queryByText(t), `${locale}: ${t}`).toBeNull()
    expect(document.body.textContent).not.toMatch(/will no longer be able|Users of/)
  })

  it('kk is not a copy of ru for any text of the catalogue (shared names aside)', () => {
    const same = ['slug', 'attribute']
    for (const [k, v] of Object.entries(editTenantMessages.kk)) {
      if (same.includes(k)) continue
      expect(v, k).not.toBe((editTenantMessages.ru as Record<string, string>)[k])
    }
  })
})
