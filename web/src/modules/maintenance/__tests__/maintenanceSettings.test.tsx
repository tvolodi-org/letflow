// @vitest-environment jsdom
/** BP-MAINTENANCE-25 (M-6) screen part: the combine-mode setting of the maintenance module (the screen of
 *  `GET`/`PUT /api/v1/modules/maintenance/settings`). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { API, READ_ONLY, renderMaintenance } from './maintenanceTestKit'
import type { AccessState } from '@/auth/access/types'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-m' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), getBlob: vi.fn(), put: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const MANAGER: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['MaintenanceRead', 'MaintenancePlanManage'] },
}

/** The bodies of the PUT calls of one path (the kit's `bodiesOf` reads the POST calls). */
function putBodiesOf(path: string): Record<string, unknown>[] {
  return clientMock.put.mock.calls.filter(([p]) => p === path).map(([, b]) => b as Record<string, unknown>)
}

/** The server of the screen: the stored mode, the modules of the tenant and the answer of the write. */
function serve(stored = 'absorb', refusal: unknown = null) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
    if (path === `${API}/settings`) return { combine_mode: stored }
    return { rows: [], next_cursor: null }
  })
  clientMock.put.mockImplementation(async (_path: string, body: unknown) => {
    if (refusal != null) throw refusal
    const b = body as { combine_mode: string }
    return { combine_mode: b.combine_mode }
  })
}

describe('maintenance settings screen', () => {
  beforeEach(() => {
    vi.clearAllMocks()
  })
  afterEach(() => cleanup())

  it('shows the stored mode', async () => {
    serve('add_up')
    renderMaintenance('/admin/maintenance/settings', MANAGER)
    const absorb = (await screen.findByTestId('settings-mode-absorb')) as HTMLInputElement
    const addUp = (await screen.findByTestId('settings-mode-add-up')) as HTMLInputElement
    expect(absorb.checked).toBe(false)
    expect(addUp.checked).toBe(true)
  })

  it('saves the chosen mode: the body carries exactly the key of the route', async () => {
    serve()
    renderMaintenance('/admin/maintenance/settings', MANAGER)
    fireEvent.click((await screen.findByTestId('settings-mode-add-up')) as HTMLInputElement)
    fireEvent.click(await screen.findByTestId('settings-save'))
    await waitFor(() => expect(putBodiesOf(`${API}/settings`)).toHaveLength(1))
    expect(putBodiesOf(`${API}/settings`)[0]).toEqual({ combine_mode: 'add_up' })
  })

  it('a reader without MaintenancePlanManage reads the mode and has no save', async () => {
    serve()
    renderMaintenance('/admin/maintenance/settings', READ_ONLY)
    const absorb = (await screen.findByTestId('settings-mode-absorb')) as HTMLInputElement
    expect(absorb.disabled).toBe(true)
    expect(screen.queryByTestId('settings-save')).toBeNull()
  })

  it('shows the message of a refused write', async () => {
    serve('absorb', { status: 422, message: 'Request refused', code: '422', details: { reason: 'combine_mode_invalid' } })
    renderMaintenance('/admin/maintenance/settings', MANAGER)
    fireEvent.click((await screen.findByTestId('settings-mode-add-up')) as HTMLInputElement)
    fireEvent.click(await screen.findByTestId('settings-save'))
    const banner = await screen.findByTestId('settings-error')
    expect(banner).toHaveTextContent('This mode of combining the works is not one the server accepts.')
  })

  it('does not hide the refusal of the server for a caller without the plan permission', async () => {
    serve('absorb', { status: 403, message: 'Request refused', code: '403', details: {} })
    renderMaintenance('/admin/maintenance/settings', MANAGER)
    fireEvent.click((await screen.findByTestId('settings-mode-add-up')) as HTMLInputElement)
    fireEvent.click(await screen.findByTestId('settings-save'))
    const banner = await screen.findByTestId('settings-error')
    expect(banner).toHaveTextContent('You do not have access to the maintenance requests.')
  })
})
