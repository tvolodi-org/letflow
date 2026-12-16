// @vitest-environment jsdom
/** T-4605 — the "Conclusion warnings" card on the company settings page (slice S8 of
 *  `docs/bp/stock/conclusions.md` section 6). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import { conclusionWarningsMessages } from '../conclusionWarningsMessages'
import { ConclusionWarnings } from '../ConclusionWarnings'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-1' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), put: vi.fn(), patch: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const toastMock = vi.hoisted(() => ({ success: vi.fn(), error: vi.fn(), info: vi.fn(), warning: vi.fn() }))
vi.mock('@/hooks/useToast', () => ({ useToast: () => toastMock }))

const USER_A = '11111111-1111-4111-8111-111111111111'
const USER_B = '22222222-2222-4222-8222-222222222222'

function renderIt() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider state={accessState('tenantAdmin')}>
        <ConclusionWarnings />
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

beforeEach(() => {
  for (const m of [...Object.values(clientMock), ...Object.values(toastMock)]) m.mockReset()
  clientMock.get.mockImplementation((url: string) => {
    if (url === '/api/v1/identity/users') {
      return Promise.resolve({
        items: [
          { id: USER_A, username: 'a', display_name: 'Ann A', email: 'a@example.test' },
          { id: USER_B, username: 'b', display_name: 'Bob B', email: 'b@example.test' },
        ],
        next_cursor: null,
        count: 2,
      })
    }
    return Promise.resolve({
      tenant_id: 't',
      app_name: 'Old Co',
      timezone: 'Asia/Almaty',
      'stock.conclusion_warning_days': 30,
      'stock.conclusion_warning_user_ids': [],
    })
  })
})
afterEach(() => cleanup())

describe('conclusion warnings', () => {
  it('shows the effective window and the chosen users, and saves both through the PATCH', async () => {
    clientMock.patch.mockResolvedValue({ tenant_id: 't', settings: {} })
    renderIt()
    const days = (await screen.findByTestId('conclusion-warning-days')) as HTMLInputElement
    expect(days.value).toBe('30')
    const user = await screen.findByTestId(`conclusion-warning-user-${USER_A}`)
    expect(user).not.toBeChecked()
    expect(screen.getByTestId('conclusion-warnings-save')).toBeDisabled()

    fireEvent.change(days, { target: { value: '60' } })
    fireEvent.click(user)
    fireEvent.click(screen.getByTestId('conclusion-warnings-save'))

    await waitFor(() =>
      expect(clientMock.patch).toHaveBeenCalledWith('/api/v1/tenant/settings', {
        'stock.conclusion_warning_days': 60,
        'stock.conclusion_warning_user_ids': [USER_A],
      }),
    )
    await waitFor(() => expect(toastMock.success).toHaveBeenCalled())
  })

  it('refuses a window outside 1..365 on the screen and sends nothing', async () => {
    renderIt()
    const days = await screen.findByTestId('conclusion-warning-days')
    fireEvent.change(days, { target: { value: '400' } })
    expect(screen.getByText(conclusionWarningsMessages.en.daysError)).toBeInTheDocument()
    expect(screen.getByTestId('conclusion-warnings-save')).toBeDisabled()
    expect(clientMock.patch).not.toHaveBeenCalled()
  })

  it('shows the server message for a refused value', async () => {
    clientMock.patch.mockRejectedValue({
      message: 'x',
      details: { detail: 'stock.conclusion_warning_days must be a whole number from 1 to 365' },
    })
    renderIt()
    const days = await screen.findByTestId('conclusion-warning-days')
    fireEvent.change(days, { target: { value: '45' } })
    fireEvent.click(screen.getByTestId('conclusion-warnings-save'))
    expect(
      await screen.findByText('stock.conclusion_warning_days must be a whole number from 1 to 365'),
    ).toBeInTheDocument()
  })

  it('names a chosen user that the list does not show by its own record, never by its id', async () => {
    clientMock.get.mockImplementation((url: string) => {
      if (url === '/api/v1/identity/users') {
        return Promise.resolve({
          items: [{ id: USER_A, username: 'a', display_name: 'Ann A', email: 'a@example.test' }],
          next_cursor: null,
          count: 1,
        })
      }
      if (url === `/api/v1/identity/users/${USER_B}`) {
        return Promise.resolve({ id: USER_B, username: 'b', display_name: 'Bob B', email: 'b@example.test' })
      }
      return Promise.resolve({
        tenant_id: 't',
        app_name: 'Old Co',
        timezone: 'Asia/Almaty',
        'stock.conclusion_warning_days': 30,
        'stock.conclusion_warning_user_ids': [USER_B],
      })
    })
    renderIt()
    const row = await screen.findByTestId(`conclusion-warning-user-${USER_B}`)
    await waitFor(() => expect(row.closest('label')).toHaveTextContent('Bob B (b@example.test)'))
    // The id of the user is never shown to the reader.
    expect(screen.queryByText(USER_B)).toBeNull()
  })

  it('shows a banner with a Retry when the list of users cannot be read', async () => {
    clientMock.get.mockImplementation((url: string) => {
      if (url === '/api/v1/identity/users') return Promise.reject({ message: 'boom' })
      return Promise.resolve({
        tenant_id: 't',
        app_name: 'Old Co',
        timezone: 'Asia/Almaty',
        'stock.conclusion_warning_days': 30,
        'stock.conclusion_warning_user_ids': [],
      })
    })
    renderIt()
    expect(await screen.findByText('Something went wrong loading this content.')).toBeInTheDocument()
    expect(await screen.findByRole('button', { name: 'Retry' })).toBeInTheDocument()
  })

  it('says that there is nobody to choose, and that nothing matched after a search', async () => {
    clientMock.get.mockImplementation((url: string) => {
      if (url === '/api/v1/identity/users') {
        return Promise.resolve({ items: [], next_cursor: null, count: 0 })
      }
      return Promise.resolve({
        tenant_id: 't',
        app_name: 'Old Co',
        timezone: 'Asia/Almaty',
        'stock.conclusion_warning_days': 30,
        'stock.conclusion_warning_user_ids': [],
      })
    })
    renderIt()
    expect(await screen.findByText(conclusionWarningsMessages.en.recipientsEmpty)).toBeInTheDocument()
    fireEvent.change(screen.getByTestId('conclusion-warning-user-search'), { target: { value: 'zz' } })
    fireEvent.click(screen.getByTestId('conclusion-warning-user-search-submit'))
    expect(await screen.findByText(conclusionWarningsMessages.en.recipientsEmptySearch)).toBeInTheDocument()
  })

  it('has the same keys in en, ru and kk', () => {
    const keys = Object.keys(conclusionWarningsMessages.en).sort()
    expect(Object.keys(conclusionWarningsMessages.ru).sort()).toEqual(keys)
    expect(Object.keys(conclusionWarningsMessages.kk).sort()).toEqual(keys)
  })
})
