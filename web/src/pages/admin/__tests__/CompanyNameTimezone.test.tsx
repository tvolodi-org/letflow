// @vitest-environment jsdom
/** T-2403 — the "Company name and time zone" section on the appearance screen. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import { companySettingsMessages } from '../companySettingsMessages'
import { CompanyNameTimezone } from '../CompanyNameTimezone'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-1' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), put: vi.fn(), patch: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const toastMock = vi.hoisted(() => ({ success: vi.fn(), error: vi.fn(), info: vi.fn(), warning: vi.fn() }))
vi.mock('@/hooks/useToast', () => ({ useToast: () => toastMock }))

function renderIt() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider state={accessState('tenantAdmin')}>
        <CompanyNameTimezone />
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

beforeEach(() => {
  for (const m of [...Object.values(clientMock), ...Object.values(toastMock)]) m.mockReset()
  clientMock.get.mockResolvedValue({ tenant_id: 't', app_name: 'Old Co', timezone: 'Asia/Almaty', country: 'KZ' })
})
afterEach(() => cleanup())

describe('company name and time zone', () => {
  it('shows the effective values and saves both through the PATCH', async () => {
    clientMock.patch.mockResolvedValue({ tenant_id: 't', settings: {} })
    renderIt()
    const input = (await screen.findByTestId('company-name-input')) as HTMLInputElement
    expect(input.value).toBe('Old Co')
    expect(screen.getByTestId('company-settings-save')).toBeDisabled()
    fireEvent.change(input, { target: { value: 'New Co' } })
    fireEvent.click(screen.getByTestId('company-settings-save'))
    await waitFor(() =>
      expect(clientMock.patch).toHaveBeenCalledWith('/api/v1/tenant/settings', { app_name: 'New Co', timezone: 'Asia/Almaty' }),
    )
    await waitFor(() => expect(toastMock.success).toHaveBeenCalled())
  })

  it('refuses an empty or over-long name on the screen and sends nothing', async () => {
    renderIt()
    const input = await screen.findByTestId('company-name-input')
    fireEvent.change(input, { target: { value: '   ' } })
    expect(screen.getByText(companySettingsMessages.en.nameError)).toBeInTheDocument()
    expect(screen.getByTestId('company-settings-save')).toBeDisabled()
    fireEvent.change(input, { target: { value: 'x'.repeat(101) } })
    expect(screen.getByTestId('company-settings-save')).toBeDisabled()
    expect(clientMock.patch).not.toHaveBeenCalled()
  })

  it('shows the server message for a refused value', async () => {
    clientMock.patch.mockRejectedValue({ message: 'x', details: { detail: 'timezone must be an IANA time zone name' } })
    renderIt()
    const input = await screen.findByTestId('company-name-input')
    fireEvent.change(input, { target: { value: 'Other' } })
    fireEvent.click(screen.getByTestId('company-settings-save'))
    expect(await screen.findByText('timezone must be an IANA time zone name')).toBeInTheDocument()
  })

  it('has the same keys in en, ru and kk', () => {
    const keys = Object.keys(companySettingsMessages.en).sort()
    expect(Object.keys(companySettingsMessages.ru).sort()).toEqual(keys)
    expect(Object.keys(companySettingsMessages.kk).sort()).toEqual(keys)
  })

  it('C1 the line shows the country code of the answer (KZ) with the label', async () => {
    renderIt()
    expect(await screen.findByTestId('company-country-value')).toHaveTextContent('KZ')
    expect(screen.getByTestId('company-country-line')).toHaveTextContent(companySettingsMessages.en.countryLabel)
    expect(screen.getByTestId('company-country-line')).toHaveTextContent(companySettingsMessages.en.countryHint)
  })

  it('C2 no control of the country: the only select is the time zone', async () => {
    renderIt()
    const line = await screen.findByTestId('company-country-line')
    expect(line.querySelectorAll('input, select, button, [role="combobox"]').length).toBe(0)
    expect(screen.getAllByRole('combobox').length).toBe(1)
    expect(screen.getByTestId('company-timezone-select')).toBeInTheDocument()
  })

  it('C3 saving the name sends exactly app_name and timezone, never a country', async () => {
    clientMock.patch.mockResolvedValue({ tenant_id: 't', settings: {} })
    renderIt()
    fireEvent.change(await screen.findByTestId('company-name-input'), { target: { value: 'New Co' } })
    fireEvent.click(screen.getByTestId('company-settings-save'))
    await waitFor(() => expect(clientMock.patch).toHaveBeenCalled())
    expect(Object.keys(clientMock.patch.mock.calls[0][1] as object).sort()).toEqual(['app_name', 'timezone'])
  })

  it('C4 the line is absent while loading and on the load error', async () => {
    clientMock.get.mockReturnValue(new Promise(() => {}))
    const first = renderIt()
    expect(screen.queryByTestId('company-country-line')).toBeNull()
    first.unmount()
    clientMock.get.mockRejectedValue({ message: 'x' })
    renderIt()
    await waitFor(() => expect(screen.queryByTestId('company-name-input')).toBeNull())
    await new Promise((r) => setTimeout(r, 50))
    expect(screen.queryByTestId('company-country-line')).toBeNull()
  })

  it('C5 the texts in en, ru and kk', () => {
    const { en, ru, kk } = companySettingsMessages
    expect(en.countryLabel).toBe('Country')
    expect(ru.countryLabel).toBe('Страна')
    expect(kk.countryLabel).toBe('Ел')
    expect(kk.countryHint).not.toBe(ru.countryHint)
    expect(kk.countryLabel).not.toBe(ru.countryLabel)
    expect(ru.countryHint).toContain('при создании')
  })
})
