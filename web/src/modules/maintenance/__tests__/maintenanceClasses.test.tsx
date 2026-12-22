// @vitest-environment jsdom
/** BP-MAINTENANCE-24 (M-6, REQ-914): the equipment classes screen.
 *
 *  The list shows the classes in words (the active flag, the plan status, the number of the work types), the
 *  filter asks the server for the active or the inactive ones, a row opens the record with its work types, an
 *  empty list says so, and a reader without MaintenanceRead sees no data at all. No call carries a tenant id. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import type { AccessState } from '@/auth/access/types'
import type { MaintenanceClass } from '../maintenance.api'
import { API, WITH_ALL, renderMaintenance, type ClientMock } from './maintenanceTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-m' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), getBlob: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const client = clientMock as unknown as ClientMock

/** A reader without any maintenance permission. */
const NO_PERMISSION: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: [] },
}

function klass(over: Partial<MaintenanceClass> = {}): MaintenanceClass {
  return {
    id: 'k-1',
    code: 'VAN',
    name: 'Delivery vans',
    active: true,
    plan_status: 'active',
    plan_resumed_on: null,
    work_types: [
      { key: 'oil', name: 'Oil and filter change', period_value: 30, period_unit: 'day', checklist: 'Drain the oil' },
    ],
    created_at: '2026-11-02T08:00:00Z',
    ...over,
  }
}

const CLASSES = [
  klass(),
  klass({ id: 'k-2', code: 'PRESS', name: 'Presses', active: false, plan_status: 'paused' }),
]

function server(options: { classes?: MaintenanceClass[] } = {}) {
  const rows = options.classes ?? CLASSES
  client.get.mockImplementation(async (path: string) => {
    if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
    if (path === `${API}/classes` || path.startsWith(`${API}/classes?`)) return { rows, next_cursor: null }
    const one = /\/classes\/([^/?]+)$/.exec(path)
    if (one) return rows.find((c) => c.id === one[1]) ?? { status: 404, details: {} }
    return { rows: [], next_cursor: null }
  })
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  server()
})
afterEach(() => cleanup())

describe('the equipment classes', () => {
  it('the list shows the classes of the server', async () => {
    renderMaintenance('/admin/maintenance/classes', WITH_ALL)
    expect(await screen.findByText('Delivery vans')).toBeInTheDocument()
    expect(screen.getByText('VAN')).toBeInTheDocument()
    expect(screen.getByText('Presses')).toBeInTheDocument()
  })

  it('the list shows the active flag, the plan status and the number of the work types in words', async () => {
    renderMaintenance('/admin/maintenance/classes', WITH_ALL)
    expect(await screen.findByTestId('class-row-active-k-1')).toHaveTextContent('Active')
    expect(screen.getByTestId('class-row-active-k-2')).toHaveTextContent('Inactive')
    expect(screen.getByTestId('class-row-plan-k-1')).toHaveTextContent('Active')
    expect(screen.getByTestId('class-row-plan-k-2')).toHaveTextContent('Paused')
    expect(screen.getByTestId('class-row-works-k-1')).toHaveTextContent('1')
  })

  it('both statuses of a row are pills with a glyph, never colour alone', async () => {
    renderMaintenance('/admin/maintenance/classes', WITH_ALL)
    const active = await screen.findByTestId('class-row-active-k-1')
    expect(active).toHaveAttribute('data-tone', 'success')
    expect(active).toHaveAttribute('data-glyph', 'dot')
    const off = screen.getByTestId('class-row-active-k-2')
    expect(off).toHaveAttribute('data-tone', 'neutral')
    expect(off).toHaveAttribute('data-glyph', 'dash')
    const plan = screen.getByTestId('class-row-plan-k-1')
    expect(plan).toHaveAttribute('data-tone', 'success')
    expect(plan).toHaveAttribute('data-glyph', 'dot')
    expect(screen.getByTestId('class-row-plan-k-2')).toHaveAttribute('data-tone', 'warning')
  })

  it('the list route shows the list with no record open', async () => {
    renderMaintenance('/admin/maintenance/classes', WITH_ALL)
    expect(await screen.findByText('Delivery vans')).toBeInTheDocument()
    expect(screen.queryByTestId('maintenance-class-detail')).not.toBeInTheDocument()
    expect(screen.getByTestId('class-pick')).toBeInTheDocument()
  })

  it('the filter asks the server for the active classes', async () => {
    renderMaintenance('/admin/maintenance/classes', WITH_ALL)
    await screen.findByText('Delivery vans')
    fireEvent.change(screen.getByLabelText('Show'), { target: { value: 'true' } })
    await waitFor(() =>
      expect(clientMock.get.mock.calls.some(([p]) => String(p).includes(`${API}/classes?active=true`))).toBe(true),
    )
  })

  it('Load more reads the next page by the cursor of the server', async () => {
    client.get.mockImplementation(async (path: string) => {
      if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
      if (path === `${API}/classes`) return { rows: CLASSES, next_cursor: 'VAN' }
      if (path === `${API}/classes?cursor=VAN`) {
        return { rows: [klass({ id: 'k-9', code: 'PUMP', name: 'Water pumps' })], next_cursor: null }
      }
      return { rows: [], next_cursor: null }
    })
    renderMaintenance('/admin/maintenance/classes', WITH_ALL)
    fireEvent.click(await screen.findByTestId('class-load-more'))
    await waitFor(() =>
      expect(clientMock.get.mock.calls.some(([p]) => String(p) === `${API}/classes?cursor=VAN`)).toBe(true),
    )
    expect(await screen.findByText('Water pumps')).toBeInTheDocument()
  })

  it('a row opens the record with its work types', async () => {
    renderMaintenance('/admin/maintenance/classes', WITH_ALL)
    fireEvent.click(await screen.findByText('Delivery vans'))
    const detail = await screen.findByTestId('maintenance-class-detail')
    expect(within(detail).getByTestId('class-code')).toHaveTextContent('VAN')
    expect(within(detail).getByTestId('class-plan-status')).toHaveTextContent('Active')
    // The state of the class is the pill of the head; it is not repeated in the facts of the record.
    expect(within(detail).getAllByTestId('class-detail-active')).toHaveLength(1)
    const work = within(detail).getByTestId('class-work-oil')
    expect(work).toHaveTextContent('oil')
    expect(work).toHaveTextContent('Oil and filter change')
    expect(work).toHaveTextContent('Every 30 days')
    expect(work).toHaveTextContent('Drain the oil')
  })

  it('the record pane closes with a control that shows a glyph', async () => {
    renderMaintenance('/admin/maintenance/classes/k-1', WITH_ALL)
    const detail = await screen.findByTestId('maintenance-class-detail')
    const close = within(detail).getByTestId('class-close')
    expect(close).toHaveAttribute('aria-label', 'Close')
    expect(close.querySelector('svg')).not.toBeNull()
  })

  it('a class without work types says so', async () => {
    server({ classes: [klass({ work_types: [] })] })
    renderMaintenance('/admin/maintenance/classes/k-1', WITH_ALL)
    expect(await screen.findByText('This class has no work types.')).toBeInTheDocument()
  })

  it('the record pane shows a skeleton while the class is read', async () => {
    client.get.mockImplementation(async (path: string) => {
      if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
      if (path === `${API}/classes`) return { rows: CLASSES, next_cursor: null }
      // The read of the record never answers.
      if (/\/classes\/[^/?]+$/.test(path)) return new Promise(() => {})
      return { rows: [], next_cursor: null }
    })
    renderMaintenance('/admin/maintenance/classes/k-1', WITH_ALL)
    const loading = await screen.findByTestId('class-detail-loading')
    // The pane announces that it is loading and keeps the head of the record.
    expect(loading).toHaveAttribute('role', 'status')
    expect(within(loading).getByTestId('detail-header')).toBeInTheDocument()
    // The empty text of the pane belongs to a screen where no class is selected.
    expect(screen.queryByTestId('class-pick')).not.toBeInTheDocument()
  })

  it('a failed record shows the banner and the retry reads it again', async () => {
    let calls = 0
    client.get.mockImplementation(async (path: string) => {
      if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
      if (path === `${API}/classes`) return { rows: CLASSES, next_cursor: null }
      if (/\/classes\/[^/?]+$/.test(path)) {
        calls += 1
        throw { status: 500, details: {} }
      }
      return { rows: [], next_cursor: null }
    })
    renderMaintenance('/admin/maintenance/classes/k-1', WITH_ALL)
    expect(await screen.findByTestId('class-detail-error')).toBeInTheDocument()
    expect(screen.getByText('The equipment class could not be loaded.')).toBeInTheDocument()
    fireEvent.click(screen.getByTestId('class-record-retry'))
    await waitFor(() => expect(calls).toBeGreaterThan(1))
  })

  it('a failed list shows the error and the retry reads it again', async () => {
    let calls = 0
    client.get.mockImplementation(async (path: string) => {
      if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
      if (path.startsWith(`${API}/classes`)) {
        calls += 1
        throw { status: 500, details: {} }
      }
      return { rows: [], next_cursor: null }
    })
    renderMaintenance('/admin/maintenance/classes', WITH_ALL)
    expect(await screen.findByText('Something went wrong loading this content.')).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: 'Retry' }))
    await waitFor(() => expect(calls).toBeGreaterThan(1))
  })

  it('an empty list says so', async () => {
    server({ classes: [] })
    renderMaintenance('/admin/maintenance/classes', WITH_ALL)
    expect(await screen.findByText('No equipment classes')).toBeInTheDocument()
  })

  it('a reader without MaintenanceRead sees no data', async () => {
    renderMaintenance('/admin/maintenance/classes', NO_PERMISSION)
    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
    expect(clientMock.get.mock.calls.filter(([p]) => String(p).includes('/classes'))).toHaveLength(0)
  })

  it('no call carries a tenant id', async () => {
    renderMaintenance('/admin/maintenance/classes', WITH_ALL)
    await screen.findByText('Delivery vans')
    for (const [path] of clientMock.get.mock.calls) {
      expect(String(path)).not.toContain('tid-m')
      expect(String(path)).not.toContain('tenant')
    }
  })
})
