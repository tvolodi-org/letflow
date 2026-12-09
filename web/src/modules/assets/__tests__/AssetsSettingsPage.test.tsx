// @vitest-environment jsdom
/** W1–W9 — T-4249 / BP-ASSETS-19 (A9): the assets settings screen. Network mocked. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { accessOf, renderAssets } from './assetCountsTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-settings' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), put: vi.fn(), patch: vi.fn(), get: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const PATH = '/api/v1/tenant/modules/assets/settings'
const ROUTE = '/admin/assets/settings'
const ADMIN = accessOf('ModulesManage', 'CurrenciesManage', 'UsersGroupsRolesManage')
const STORED = { currency: 'KZT', expiry_reminder_lead_days: 30, storekeeper_grants: ['AssetsRead'] }

function fake(settings: Record<string, unknown> | (() => Record<string, unknown>), status?: number) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === PATH) {
      if (status) throw { status, message: 'x', code: String(status) }
      return { module_id: 'assets', settings: typeof settings === 'function' ? settings() : settings }
    }
    if (path === '/api/v1/currencies') return { tenant_currency: 'KZT', currencies: [] }
    return { items: [], next_cursor: null }
  })
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => cleanup())

describe('assets settings page', () => {
  it('W1 shows the stored values: editable controls and the read-only currency and grants', async () => {
    fake(STORED)
    renderAssets(ROUTE, ADMIN)
    expect(await screen.findByLabelText('Days before expiry')).toHaveValue('30')
    expect(screen.getByTestId('settings-remind')).toBeChecked()
    expect(screen.getByTestId('settings-count-enabled')).not.toBeChecked()
    expect(screen.getByTestId('settings-currency')).toHaveTextContent('KZT')
    expect(screen.getByTestId('settings-grants')).toHaveTextContent('Read assets: yes; Post asset documents: no')
    expect(screen.getByRole('link', { name: 'Open the currency directory' })).toBeInTheDocument()
  })

  it('W2 saves the whole map: changed key overwritten, grants and currency sent back', async () => {
    fake(STORED)
    clientMock.put.mockResolvedValue({ settings: { ...STORED, count_freeze_limit_minutes: 90 } })
    renderAssets(ROUTE, ADMIN)
    await userEvent.type(await screen.findByLabelText(/Longest freeze/), '90')
    await userEvent.click(screen.getByTestId('settings-save'))
    await waitFor(() => expect(clientMock.put).toHaveBeenCalledWith(PATH, { ...STORED, count_freeze_limit_minutes: 90 }))
    await waitFor(() => expect(screen.getByTestId('settings-save')).toBeDisabled())
  })

  it('W3 re-reads the stored map before saving, so a grant changed meanwhile is kept', async () => {
    let current: Record<string, unknown> = STORED
    fake(() => current)
    clientMock.put.mockResolvedValue({ settings: {} })
    renderAssets(ROUTE, ADMIN)
    await userEvent.click(await screen.findByTestId('settings-count-enabled'))
    current = { ...STORED, storekeeper_grants: ['AssetsRead', 'AssetsPost'] }
    await userEvent.click(screen.getByTestId('settings-save'))
    await waitFor(() => expect(clientMock.put).toHaveBeenCalledWith(PATH, { ...current, count_enabled: true }))
  })

  it('W4 reminders: an absent key is unchecked; turning on prefills no number; turning off removes the key', async () => {
    fake({})
    clientMock.put.mockResolvedValue({ settings: {} })
    renderAssets(ROUTE, ADMIN)
    const box = await screen.findByTestId('settings-remind')
    expect(box).not.toBeChecked()
    await userEvent.click(box)
    expect(screen.getByLabelText('Days before expiry')).toHaveValue('')
    await userEvent.click(screen.getByTestId('settings-save'))
    expect(await screen.findByText('Enter whole days from 1 to 3650')).toBeInTheDocument()
    expect(clientMock.put).not.toHaveBeenCalled()
  })

  it('W4b turning reminders off removes the key on save', async () => {
    fake(STORED)
    clientMock.put.mockResolvedValue({ settings: { currency: 'KZT', storekeeper_grants: ['AssetsRead'] } })
    renderAssets(ROUTE, ADMIN)
    await userEvent.click(await screen.findByTestId('settings-remind'))
    await userEvent.click(screen.getByTestId('settings-save'))
    await waitFor(() => expect(clientMock.put).toHaveBeenCalledWith(PATH, { currency: 'KZT', storekeeper_grants: ['AssetsRead'] }))
  })

  it('W5 nothing edited: Save is disabled and no PUT is sent', async () => {
    fake(STORED)
    renderAssets(ROUTE, ADMIN)
    await screen.findByTestId('settings-form')
    expect(screen.getByTestId('settings-save')).toBeDisabled()
    expect(clientMock.put).not.toHaveBeenCalled()
  })

  it('W6 renders in ru and kk with no English left in the titles', async () => {
    fake(STORED)
    for (const [loc, title] of [['ru', 'Настройки активов'], ['kk', 'Активтер баптаулары']] as const) {
      useUiLocaleStore.getState().setLocaleTransient(loc)
      renderAssets(ROUTE, ADMIN)
      expect(await screen.findByRole('heading', { name: title })).toBeInTheDocument()
      cleanup()
    }
  })

  it('W8 a server 422 is shown next to the field', async () => {
    fake(STORED)
    clientMock.put.mockRejectedValue({ status: 422, message: '/count_freeze_limit_minutes: maximum', code: '422' })
    renderAssets(ROUTE, ADMIN)
    await userEvent.type(await screen.findByLabelText(/Longest freeze/), '9')
    await userEvent.click(screen.getByTestId('settings-save'))
    expect(await screen.findByText('/count_freeze_limit_minutes: maximum')).toBeInTheDocument()
  })

  it('W9 a 404 shows the not-installed state; a load error offers Retry', async () => {
    fake({}, 404)
    renderAssets(ROUTE, ADMIN)
    expect(await screen.findByTestId('settings-not-installed')).toBeInTheDocument()
    cleanup()
    fake({}, 500)
    renderAssets(ROUTE, ADMIN)
    expect(await screen.findByRole('button', { name: /retry/i })).toBeInTheDocument()
  })

  it('without ModulesManage the route is refused', async () => {
    fake(STORED)
    renderAssets(ROUTE, accessOf('AssetsRead'))
    await waitFor(() => expect(screen.queryByTestId('settings-form')).not.toBeInTheDocument())
  })
})
