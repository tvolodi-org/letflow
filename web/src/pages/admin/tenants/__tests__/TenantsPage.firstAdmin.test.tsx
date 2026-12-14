// @vitest-environment jsdom
/**
 * T-4484 — the row action "Resend invitation / reset first administrator" of the tenants screen:
 * the confirm step names the tenant and the administrator address, the result panel says whether the
 * mail went out, and a refused or failed mail shows the one-time password ONCE, with a copy button
 * and the warning that it is not shown again.
 */
import { describe, it, expect, vi, afterEach, beforeEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup, waitFor, fireEvent } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
expect.extend(jestDomMatchers)

const { getBySlug, resetFirstAdmin } = vi.hoisted(() => ({
  getBySlug: vi.fn(),
  resetFirstAdmin: vi.fn(),
}))

vi.mock('@tanstack/react-query', () => ({
  useQuery: vi.fn(),
  useMutation: vi.fn(() => ({ mutate: vi.fn(), isPending: false, isError: false })),
  useQueryClient: vi.fn(() => ({ invalidateQueries: vi.fn() })),
}))

vi.mock('@/auth/AuthContext', () => ({ useAuth: vi.fn() }))

vi.mock('@/api/queryKeys', () => ({
  queryKeys: { admin: { tenants: vi.fn(() => ['admin', 'tenants']) } },
}))

vi.mock('@/api/tenants', () => ({
  TENANT_SORT_COLUMNS: ['display_name', 'slug', 'idp_realm', 'status', 'created'],
  tenantsApi: {
    list: vi.fn(),
    getBySlug: (...args: unknown[]) => getBySlug(...args),
    resetFirstAdmin: (...args: unknown[]) => resetFirstAdmin(...args),
    deactivate: vi.fn(),
    reactivate: vi.fn(),
    patch: vi.fn(),
  },
}))

import { useQuery } from '@tanstack/react-query'
import TenantsPage from '@/pages/admin/tenants/TenantsPage'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { renderWithAccess } from '@/auth/access/testing'

const mockUseQuery = vi.mocked(useQuery)

const PASSWORD = 'One-Time-Pa55word'

const TENANT_LIST = {
  items: [
    {
      slug: 'acme-test',
      display_name: 'Acme',
      idp_realm_id: 'acme-test-realm',
      status: 'active' as const,
      inserted_at: '2026-01-01T00:00:00Z',
      tenant_type: 'production' as const,
    },
  ],
  next_cursor: null,
  count: 1,
}

function renderPage() {
  mockUseQuery.mockReturnValue({
    data: TENANT_LIST,
    isLoading: false,
    isError: false,
  } as unknown as ReturnType<typeof useQuery>)

  return renderWithAccess(
    <MemoryRouter>
      <TenantsPage />
    </MemoryRouter>,
    'platformAdmin',
  )
}

beforeEach(() => {
  useUiLocaleStore.setState({ choice: 'en' })
  getBySlug.mockResolvedValue({
    slug: 'acme-test',
    display_name: 'Acme',
    admin_email: 'owner@mail.example',
    status: 'active',
    idp_realm_id: 'acme-test-realm',
    tenant_type: 'production',
  })
})

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
})

describe('T-4484 — resend invitation / reset first administrator', () => {
  it('the row action opens the confirm step naming the tenant and the administrator address', async () => {
    renderPage()

    fireEvent.click(screen.getByTestId('tenant-first-admin-acme-test'))

    await waitFor(() =>
      expect(screen.getByTestId('tenant-first-admin-address')).toHaveTextContent('owner@mail.example'),
    )
    expect(screen.getByTestId('tenant-first-admin-tenant')).toHaveTextContent('acme-test')
    expect(screen.getByTestId('tenant-first-admin-tenant')).toHaveTextContent('Acme')
    expect(screen.getByTestId('tenant-first-admin')).toHaveAttribute('role', 'dialog')
    // The action is not run before the operator confirms it.
    expect(resetFirstAdmin).not.toHaveBeenCalled()
  })

  it('the confirm step names the action in full', () => {
    renderPage()
    fireEvent.click(screen.getByTestId('tenant-first-admin-acme-test'))
    expect(screen.getByText('Resend invitation / reset first administrator')).toBeInTheDocument()
  })

  it('a mailed invitation shows no password', async () => {
    resetFirstAdmin.mockResolvedValue({
      tenant_id: 't-1',
      mail: 'mailed',
      one_time_password: null,
      admin_email: 'owner@mail.example',
    })
    renderPage()
    fireEvent.click(screen.getByTestId('tenant-first-admin-acme-test'))
    await waitFor(() => expect(getBySlug).toHaveBeenCalled())
    fireEvent.click(screen.getByTestId('tenant-first-admin-confirm'))

    await waitFor(() =>
      expect(screen.getByTestId('tenant-first-admin-result')).toHaveTextContent('Invitation sent'),
    )
    expect(screen.queryByTestId('tenant-first-admin-password')).not.toBeInTheDocument()
  })

  it('a refused mail shows the one-time password once, with a copy button and the warning', async () => {
    resetFirstAdmin.mockResolvedValue({
      tenant_id: 't-1',
      mail: 'refused_allow_list',
      one_time_password: PASSWORD,
      admin_email: 'owner@mail.example',
    })
    const writeText = vi.fn().mockResolvedValue(undefined)
    Object.defineProperty(navigator, 'clipboard', { value: { writeText }, configurable: true })

    renderPage()
    fireEvent.click(screen.getByTestId('tenant-first-admin-acme-test'))
    await waitFor(() => expect(getBySlug).toHaveBeenCalled())
    fireEvent.click(screen.getByTestId('tenant-first-admin-confirm'))

    await waitFor(() =>
      expect(screen.getByTestId('tenant-first-admin-password')).toHaveTextContent(PASSWORD),
    )
    expect(screen.getByTestId('tenant-first-admin-password-warning')).toHaveTextContent(
      'This password is shown once and will not be shown again',
    )

    fireEvent.click(screen.getByTestId('tenant-first-admin-copy'))
    await waitFor(() => expect(writeText).toHaveBeenCalledWith(PASSWORD))
  })

  it('a failed mail shows the one-time password too', async () => {
    resetFirstAdmin.mockResolvedValue({
      tenant_id: 't-1',
      mail: 'failed',
      one_time_password: PASSWORD,
      admin_email: 'owner@mail.example',
    })
    renderPage()
    fireEvent.click(screen.getByTestId('tenant-first-admin-acme-test'))
    await waitFor(() => expect(getBySlug).toHaveBeenCalled())
    fireEvent.click(screen.getByTestId('tenant-first-admin-confirm'))

    await waitFor(() =>
      expect(screen.getByTestId('tenant-first-admin-result')).toHaveTextContent('Invitation not sent'),
    )
    expect(screen.getByTestId('tenant-first-admin-password')).toHaveTextContent(PASSWORD)
  })

  it('the password is in no state, no URL and no storage, and is gone when the panel closes', async () => {
    resetFirstAdmin.mockResolvedValue({
      tenant_id: 't-1',
      mail: 'failed',
      one_time_password: PASSWORD,
      admin_email: 'owner@mail.example',
    })
    renderPage()
    fireEvent.click(screen.getByTestId('tenant-first-admin-acme-test'))
    await waitFor(() => expect(getBySlug).toHaveBeenCalled())
    fireEvent.click(screen.getByTestId('tenant-first-admin-confirm'))
    await waitFor(() => expect(screen.getByTestId('tenant-first-admin-password')).toBeInTheDocument())

    expect(window.location.href).not.toContain(PASSWORD)
    expect(JSON.stringify(window.localStorage)).not.toContain(PASSWORD)
    expect(JSON.stringify(window.sessionStorage)).not.toContain(PASSWORD)

    // The footer of the result panel carries the closing action.
    fireEvent.click(screen.getByTestId('tenant-first-admin-confirm'))
    expect(screen.queryByTestId('tenant-first-admin-password')).not.toBeInTheDocument()
    expect(screen.queryByTestId('tenant-first-admin')).not.toBeInTheDocument()
  })

  it('a refusal of the action is a readable sentence, not a generic failure', async () => {
    resetFirstAdmin.mockRejectedValue({
      status: 409,
      code: 'conflict',
      message: 'Conflict',
      details: { detail: 'no_first_administrator_on_record' },
    })
    renderPage()
    fireEvent.click(screen.getByTestId('tenant-first-admin-acme-test'))
    await waitFor(() => expect(getBySlug).toHaveBeenCalled())
    fireEvent.click(screen.getByTestId('tenant-first-admin-confirm'))

    await waitFor(() =>
      expect(screen.getByTestId('tenant-first-admin-error')).toHaveTextContent(
        'This tenant has no first administrator on record.',
      ),
    )
  })

  it('a tenant without an administrator address on record says so', async () => {
    getBySlug.mockResolvedValue({
      slug: 'acme-test',
      display_name: 'Acme',
      admin_email: null,
      status: 'active',
      idp_realm_id: 'acme-test-realm',
      tenant_type: 'production',
    })
    renderPage()
    fireEvent.click(screen.getByTestId('tenant-first-admin-acme-test'))
    await waitFor(() =>
      expect(screen.getByTestId('tenant-first-admin-address')).toHaveTextContent(
        'No administrator address is on record for this tenant.',
      ),
    )
  })

  it('a failed read of the administrator address says the read failed, not that the tenant has none', async () => {
    getBySlug.mockRejectedValue({ status: 500, message: 'Internal Server Error' })
    renderPage()
    fireEvent.click(screen.getByTestId('tenant-first-admin-acme-test'))
    await waitFor(() =>
      expect(screen.getByTestId('tenant-first-admin-address')).toHaveTextContent(
        'The administrator address could not be read.',
      ),
    )
    expect(screen.getByTestId('tenant-first-admin-address')).not.toHaveTextContent(
      'No administrator address is on record for this tenant.',
    )
  })

  it('the one-time password is marked as a secret, so every picture of the UAT browser run masks it', async () => {
    resetFirstAdmin.mockResolvedValue({
      tenant_id: 't-1',
      mail: 'refused_allow_list',
      one_time_password: PASSWORD,
      admin_email: 'owner@mail.example',
    })
    renderPage()
    fireEvent.click(screen.getByTestId('tenant-first-admin-acme-test'))
    await waitFor(() => expect(getBySlug).toHaveBeenCalled())
    fireEvent.click(screen.getByTestId('tenant-first-admin-confirm'))

    await waitFor(() => expect(screen.getByTestId('tenant-first-admin-password')).toBeInTheDocument())
    // T-4485: `data-secret` is the convention the product uses for a secret that is not a password
    // input (web/src/lib/problemReport/screenShot.ts); the UAT browser driver masks every element
    // that carries it in every picture of the run.
    expect(screen.getByTestId('tenant-first-admin-password')).toHaveAttribute('data-secret')
  })

  it('the row action sits in an actions group whose label may break, so it fits a 390 px card', () => {
    renderPage()
    // The product hook `lf-of-actions` (base.css) lets a wide label break inside the button and
    // caps the button at the width of the cell: without it the label runs past the card's border.
    const group = screen.getByTestId('tenant-first-admin-acme-test').closest('.lf-of-actions')
    expect(group).not.toBeNull()
    expect(group).toHaveClass('lf-btn-row')
  })
})
