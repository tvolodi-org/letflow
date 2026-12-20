// @vitest-environment jsdom
/** T-4820 — the "Module settings" card on the company settings page: the assets count/reminder settings and the
 *  HR unlinked kinds that moved from the module row to the tenant settings. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { moduleSettingsMessages } from '../moduleSettingsMessages'
import { ModuleSettings } from '../ModuleSettings'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-1' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), put: vi.fn(), patch: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const toastMock = vi.hoisted(() => ({ success: vi.fn(), error: vi.fn(), info: vi.fn(), warning: vi.fn() }))
vi.mock('@/hooks/useToast', () => ({ useToast: () => toastMock }))

const BASE = {
  tenant_id: 't',
  app_name: 'Co',
  timezone: 'Asia/Almaty',
  'stock.conclusion_warning_days': 30,
  'stock.conclusion_warning_user_ids': [],
}

function renderIt() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <ModuleSettings />
    </QueryClientProvider>,
  )
}

beforeEach(() => {
  for (const m of [...Object.values(clientMock), ...Object.values(toastMock)]) m.mockReset()
})
afterEach(() => cleanup())

describe('module settings card', () => {
  it('shows the tenant values and keeps Save disabled until something changes', async () => {
    clientMock.get.mockResolvedValue({
      ...BASE,
      'assets.count_signer_role': 'chief',
      'assets.count_freeze_limit_minutes': 90,
      'assets.expiry_lead_days': 14,
      'hr.unlinked_kinds': ['bonus', 'leave'],
    })
    renderIt()
    expect(((await screen.findByTestId('module-settings-role')) as HTMLInputElement).value).toBe('chief')
    expect((screen.getByTestId('module-settings-freeze') as HTMLInputElement).value).toBe('90')
    expect((screen.getByTestId('module-settings-lead') as HTMLInputElement).value).toBe('14')
    expect((screen.getByTestId('module-settings-kinds') as HTMLInputElement).value).toBe('bonus, leave')
    expect(screen.getByTestId('module-settings-save')).toBeDisabled()
  })

  it('saves the four flat keys through the PATCH; an empty field sends null', async () => {
    clientMock.get.mockResolvedValue({ ...BASE, 'assets.expiry_lead_days': 14 })
    clientMock.patch.mockResolvedValue({ tenant_id: 't', settings: {} })
    renderIt()
    fireEvent.change(await screen.findByTestId('module-settings-freeze'), { target: { value: '60' } })
    fireEvent.change(screen.getByTestId('module-settings-kinds'), { target: { value: 'bonus, leave' } })
    fireEvent.click(screen.getByTestId('module-settings-save'))
    await waitFor(() =>
      expect(clientMock.patch).toHaveBeenCalledWith('/api/v1/tenant/settings', {
        'assets.count_signer_role': null,
        'assets.count_freeze_limit_minutes': 60,
        'assets.expiry_lead_days': 14,
        'hr.unlinked_kinds': ['bonus', 'leave'],
      }),
    )
    await waitFor(() => expect(toastMock.success).toHaveBeenCalledWith(moduleSettingsMessages.en.saved))
  })

  it('refuses an out-of-range number and a repeated or cancellation kind before sending', async () => {
    clientMock.get.mockResolvedValue(BASE)
    renderIt()
    fireEvent.change(await screen.findByTestId('module-settings-freeze'), { target: { value: '9999' } })
    expect(await screen.findByText(moduleSettingsMessages.en.freezeError)).toBeInTheDocument()
    expect(screen.getByTestId('module-settings-save')).toBeDisabled()
    fireEvent.change(screen.getByTestId('module-settings-freeze'), { target: { value: '' } })
    fireEvent.change(screen.getByTestId('module-settings-kinds'), { target: { value: 'bonus, cancellation' } })
    expect(await screen.findByText(moduleSettingsMessages.en.unlinkedKindsError)).toBeInTheDocument()
    expect(screen.getByTestId('module-settings-save')).toBeDisabled()
    expect(clientMock.patch).not.toHaveBeenCalled()
  })

  it('shows the server refusal in a banner', async () => {
    clientMock.get.mockResolvedValue(BASE)
    clientMock.patch.mockRejectedValue({ status: 422, message: 'assets.expiry_lead_days must be a whole number', code: '422' })
    renderIt()
    fireEvent.change(await screen.findByTestId('module-settings-lead'), { target: { value: '30' } })
    fireEvent.click(screen.getByTestId('module-settings-save'))
    await waitFor(() => expect(screen.getByRole('alert')).toBeInTheDocument())
  })
})
