// @vitest-environment jsdom
/** BP-MAINTENANCE-26 (M-7 B, REQ-916): the caps of the plan engine — the limits section of the plans screen.
 *
 *  The stored values are shown (and the defaults of the limits the tenant never set), the save sends the WHOLE
 *  map back with the three caps and without the key the module writes itself, a value outside the range of the
 *  schema is refused before the request, and a reader without ModulesManage sees no section and causes no read
 *  of the map. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import type { AccessState } from '@/auth/access/types'
import { READ_ONLY, TENANT_SETTINGS, bodiesOf, fakeServer, renderMaintenance } from './maintenanceTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', async (importOriginal) => ({
  ...(await importOriginal<object>()),
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-m' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), put: vi.fn(), get: vi.fn(), getBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

/** The tenant administrator of the modules: the atom of the tenant modules route, which owns the route. */
const WITH_MODULES_MANAGE: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['MaintenanceRead', 'ModulesManage'] },
}

/** The stored map of a tenant that set the horizon and kept a key of its own. The two caps are unset, so the
 *  screen shows their defaults. */
const STORED = { combine_mode: 'absorb', plan_horizon_days: 45, tenant_note: 'kept' }

/** The reads of the settings map. */
const settingsReads = (): number =>
  clientMock.get.mock.calls.filter(([p]) => p === TENANT_SETTINGS).length

/** The bodies of the writes of the settings map (the write goes through PUT). */
const settingsWrites = (): Record<string, unknown>[] => bodiesOf(clientMock, TENANT_SETTINGS, 'put')

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  fakeServer(clientMock, { settings: STORED })
})
afterEach(() => cleanup())

describe('BP-MAINTENANCE-26 the limits of the plan', () => {
  it('shows the stored value and the default of a limit the tenant never set', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_MODULES_MANAGE)
    expect(await screen.findByTestId('plan-limits-horizon')).toHaveValue(45)
    // the two caps were never set: the screen shows the defaults the server reads them as
    expect(screen.getByTestId('plan-limits-cap-per-class')).toHaveValue(20)
    expect(screen.getByTestId('plan-limits-cap-per-run')).toHaveValue(100)
    // the range and the default are named at the field
    expect(screen.getByTestId('plan-limits-field-horizon')).toHaveTextContent('From 1 to 365')
    expect(screen.getByTestId('plan-limits-field-horizon')).toHaveTextContent('Default: 30')
  })

  it('Save sends the whole map with the three caps and without the key the module writes itself', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_MODULES_MANAGE)
    const horizon = await screen.findByTestId('plan-limits-horizon')
    await waitFor(() => expect(horizon).toHaveValue(45))
    await userEvent.clear(horizon)
    await userEvent.type(horizon, '60')
    await userEvent.click(screen.getByTestId('plan-limits-save'))
    await waitFor(() => expect(settingsWrites()).toHaveLength(1))
    const body = settingsWrites()[0]!
    expect(body['plan_horizon_days']).toBe(60)
    expect(body['plan_cap_per_class']).toBe(20)
    expect(body['plan_cap_per_run']).toBe(100)
    // the key the module writes itself is not sent: the route refuses it (422)
    expect(body['combine_mode']).toBeUndefined()
    // every other key of the stored map goes back untouched
    expect(body['tenant_note']).toBe('kept')
  })

  it('reads the stored map again before the save, so a key changed meanwhile is kept', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_MODULES_MANAGE)
    const horizon = await screen.findByTestId('plan-limits-horizon')
    await waitFor(() => expect(horizon).toHaveValue(45))
    const readsBefore = settingsReads()
    await userEvent.clear(horizon)
    await userEvent.type(horizon, '60')
    await userEvent.click(screen.getByTestId('plan-limits-save'))
    await waitFor(() => expect(settingsWrites()).toHaveLength(1))
    expect(settingsReads()).toBeGreaterThan(readsBefore)
  })

  it('a value outside the range of the schema is refused before the request', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_MODULES_MANAGE)
    const horizon = await screen.findByTestId('plan-limits-horizon')
    await waitFor(() => expect(horizon).toHaveValue(45))
    await userEvent.clear(horizon)
    await userEvent.type(horizon, '400')
    await userEvent.click(screen.getByTestId('plan-limits-save'))
    expect(settingsWrites()).toHaveLength(0)
    // the field says what the server would refuse
    expect(await screen.findByText('The value must be from 1 to 365.')).toBeInTheDocument()
  })

  it('a refusal of the server is shown in its own words', async () => {
    clientMock.put.mockRejectedValue({ status: 422, details: { detail: '/plan_horizon_days: maximum' }, code: '422' })
    renderMaintenance('/admin/maintenance/plans', WITH_MODULES_MANAGE)
    const horizon = await screen.findByTestId('plan-limits-horizon')
    await waitFor(() => expect(horizon).toHaveValue(45))
    await userEvent.clear(horizon)
    await userEvent.type(horizon, '60')
    await userEvent.click(screen.getByTestId('plan-limits-save'))
    expect(await screen.findByText('/plan_horizon_days: maximum')).toBeInTheDocument()
  })

  it('a reader without ModulesManage sees no section and the map is not read', async () => {
    renderMaintenance('/admin/maintenance/plans', READ_ONLY)
    expect(await screen.findByText('There is no active equipment class yet.')).toBeInTheDocument()
    expect(screen.queryByTestId('plan-limits')).not.toBeInTheDocument()
    expect(settingsReads()).toBe(0)
  })

  it('a holder of ModulesManage reads the map of the module', async () => {
    renderMaintenance('/admin/maintenance/plans', WITH_MODULES_MANAGE)
    expect(await screen.findByTestId('plan-limits')).toBeInTheDocument()
    expect(settingsReads()).toBe(1)
  })
})
