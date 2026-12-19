// @vitest-environment jsdom
/**
 * T-4788 tests of the "Used by" panel (reference dictionaries, slice 3).
 * IDs: UB-1 the module fields of the dictionary, UB-2 "not used by any module yet", UB-3 the countries of the
 * system values, UB-4 no tenant identifier in the request, UB-5 a load error shows the retry state.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { IntlProvider } from 'react-intl'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/auth/AuthContext')>()
  return {
    ...actual,
    useAuth: () => ({
      session: { token: 'h.' + btoa(JSON.stringify({ sub: 'admin-id' })) + '.s', display_name: 'Admin', loginSource: 'oidc' as const, tenant_slug: null, tenant_display_name: null, tenant_id: 'tenant-1', tenant_type: null },
      isAuthenticated: true, isLoading: false, loginSource: 'oidc' as const, login: vi.fn(), logout: vi.fn(), setSession: vi.fn(),
    }),
  }
})

import { DictionaryUsedBy } from '../DictionaryUsedBy'
import { dictionariesMessages } from '../dictionariesMessages'

let urls: string[]
let reply: () => Response

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })
}

beforeEach(() => {
  urls = []
  vi.spyOn(window, 'fetch').mockImplementation(async (input) => {
    urls.push(typeof input === 'string' ? input : (input as Request).url)
    return reply()
  })
})
afterEach(() => {
  cleanup()
  vi.restoreAllMocks()
})

function renderPanel(dictionary: string) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <IntlProvider locale="en" messages={dictionariesMessages.en}>
        <DictionaryUsedBy dictionary={dictionary} />
      </IntlProvider>
    </QueryClientProvider>,
  )
}

describe('DictionaryUsedBy', () => {
  it('UB-1 lists the module fields; UB-4 the request carries no tenant identifier', async () => {
    reply = () => json(200, { fields: [{ module: 'hr', entity_type: 'employee', field: 'citizenship' }], countries: [] })
    renderPanel('countries')
    expect(await screen.findByText('citizenship')).toBeInTheDocument()
    expect(screen.getByText('hr')).toBeInTheDocument()
    expect(screen.getByText('employee')).toBeInTheDocument()
    expect(screen.queryByTestId('dictionary-used-by-none')).toBeNull()
    expect(urls).toEqual(['/api/v1/dictionaries/usage/countries'])
  })

  it('UB-2 says so when no module uses the dictionary; UB-3 shows the countries of the system values', async () => {
    reply = () => json(200, { fields: [], countries: ['KZ', 'UZ'] })
    renderPanel('countries')
    expect(await screen.findByTestId('dictionary-used-by-none')).toHaveTextContent('Not used by any module yet.')
    expect(screen.getByTestId('dictionary-used-by-countries')).toHaveTextContent('KZ, UZ')
  })

  it('UB-5 a load error shows the retry state and no "not used" claim', async () => {
    reply = () => json(500, { status: 500 })
    renderPanel('countries')
    expect(await screen.findByRole('button', { name: /retry|повторить/i })).toBeInTheDocument()
    expect(screen.queryByTestId('dictionary-used-by-none')).toBeNull()
  })
})
