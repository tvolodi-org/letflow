// @vitest-environment jsdom
/** BP-MAINTENANCE-24 (M-6, REQ-914): the form of an equipment class — the create and the change.
 *
 *  The create sends exactly the code, the name, the work types and the idempotency key; the change sends
 *  exactly the name, the work types and the state (the code never changes). A refusal of the server is shown
 *  in words, the checks of the client block what the server would refuse, and a user without
 *  MaintenancePlanManage sees no button that writes. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import type { AccessState } from '@/auth/access/types'
import type { MaintenanceClass } from '../maintenance.api'
import { validateClassName, validateWorkTypes, type WorkTypeDraft } from '../maintenanceModel'
import { API, bodiesOf, renderMaintenance, type ClientMock } from './maintenanceTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-m' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({
  post: vi.fn(),
  patch: vi.fn(),
  get: vi.fn(),
  getBlob: vi.fn(),
  put: vi.fn(),
}))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const client = clientMock as unknown as ClientMock

/** The calls of the change of a class: the path and the body. */
function putBodies(): [string, Record<string, unknown>][] {
  return clientMock.put.mock.calls as [string, Record<string, unknown>][]
}

/** The planner of the maintenance: the screen offers the new class and the change of a class. */
const PLANNER: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['MaintenanceRead', 'MaintenancePlanManage'] },
}
/** A reader: the screen offers nothing that writes. */
const READER: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['MaintenanceRead'] },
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

const CLASSES = [klass()]

/** The server of the classes: the list, one class, and the two writes. `create` answers a refusal of the
 *  create (the server answers 409 when the code is taken). */
function server(options: { create?: (body: Record<string, unknown>) => unknown } = {}) {
  client.get.mockImplementation(async (path: string) => {
    if (path === '/api/v1/me/modules') {
      return { installed_modules: [{ module_id: 'maintenance', version: '1.0.0' }] }
    }
    if (path === `${API}/classes` || path.startsWith(`${API}/classes?`)) {
      return { rows: CLASSES, next_cursor: null }
    }
    const one = /\/classes\/([^/?]+)$/.exec(path)
    if (one) return CLASSES.find((c) => c.id === one[1]) ?? { status: 404, details: {} }
    return { rows: [], next_cursor: null }
  })
  client.post.mockImplementation(async (path: string, body: unknown) => {
    if (path === `${API}/classes`) {
      const answer = options.create?.(body as Record<string, unknown>)
      if (answer != null) throw answer
      const b = body as { code: string; name: string }
      return klass({ id: 'k-new', code: b.code, name: b.name })
    }
    return {}
  })
  clientMock.put.mockImplementation(async (_path: string, body: unknown) => {
    const b = body as { name: string; active: boolean }
    return klass({ name: b.name, active: b.active })
  })
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  server()
})
afterEach(() => cleanup())

/** Fills the form of a new class and adds one work type. */
async function fillNewClass(): Promise<void> {
  await screen.findByTestId('class-code')
  fireEvent.change(screen.getByTestId('class-code'), { target: { value: 'VAN' } })
  fireEvent.change(screen.getByTestId('class-name'), { target: { value: 'Delivery vans' } })
  fireEvent.click(screen.getByTestId('class-work-add'))
  fireEvent.change(screen.getByTestId('class-work-key-0'), { target: { value: 'oil' } })
  fireEvent.change(screen.getByTestId('class-work-name-0'), { target: { value: 'Oil change' } })
}

describe('the form of an equipment class', () => {
  it('the create sends exactly the code, the name, the work types and the idempotency key', async () => {
    renderMaintenance('/admin/maintenance/classes/new', PLANNER)
    await fillNewClass()
    fireEvent.click(screen.getByTestId('class-save'))
    await waitFor(() => expect(bodiesOf(client, `${API}/classes`)).toHaveLength(1))
    const body = bodiesOf(client, `${API}/classes`)[0]!
    expect(Object.keys(body).sort()).toEqual(['code', 'idempotency_key', 'name', 'work_types'])
    expect(body['code']).toBe('VAN')
    expect(body['name']).toBe('Delivery vans')
    expect(body['work_types']).toEqual([
      { key: 'oil', name: 'Oil change', period_value: 30, period_unit: 'day', checklist: '' },
    ])
    expect(typeof body['idempotency_key']).toBe('string')
  })

  it('the change of a class sends exactly the name, the work types and the state', async () => {
    renderMaintenance('/admin/maintenance/classes/k-1', PLANNER)
    fireEvent.click(await screen.findByTestId('class-edit'))
    await screen.findByTestId('class-save')
    fireEvent.change(screen.getByTestId('class-name'), { target: { value: 'Vans of the fleet' } })
    fireEvent.click(screen.getByTestId('class-save'))
    await waitFor(() => expect(putBodies()).toHaveLength(1))
    const [path, body] = putBodies()[0]!
    expect(path).toBe(`${API}/classes/k-1`)
    expect(Object.keys(body).sort()).toEqual(['active', 'name', 'work_types'])
    expect(body['name']).toBe('Vans of the fleet')
    expect(body['active']).toBe(true)
  })

  it('the code of a class that is changed never travels in the body', async () => {
    renderMaintenance('/admin/maintenance/classes/k-1', PLANNER)
    fireEvent.click(await screen.findByTestId('class-edit'))
    await screen.findByTestId('class-save')
    // The code is read-only on a change: the server refuses every key but the three it accepts.
    expect(screen.getByTestId('class-code')).toHaveAttribute('readonly')
    fireEvent.click(screen.getByTestId('class-save'))
    await waitFor(() => expect(putBodies()).toHaveLength(1))
    expect(putBodies()[0]![1]).not.toHaveProperty('code')
  })

  it('a code that is taken shows the refusal of the server under the code', async () => {
    server({ create: () => ({ status: 409, details: { reason: 'class_code_taken' } }) })
    renderMaintenance('/admin/maintenance/classes/new', PLANNER)
    await fillNewClass()
    fireEvent.click(screen.getByTestId('class-save'))
    // The refusal travels to the field it names (the rule 3 of the design system).
    expect(await screen.findByTestId('class-code-field')).toHaveTextContent(
      'A class with this code already exists.',
    )
    expect(screen.queryByTestId('class-form-error')).not.toBeInTheDocument()
  })

  it('a refusal that names no field stays above the form', async () => {
    server({ create: () => ({ status: 422, details: { reason: 'field_not_allowed' } }) })
    renderMaintenance('/admin/maintenance/classes/new', PLANNER)
    await fillNewClass()
    fireEvent.click(screen.getByTestId('class-save'))
    expect(await screen.findByTestId('class-form-error')).toHaveTextContent(
      'The form carries a field the server does not accept.',
    )
  })

  it('two work types with the same key are refused before the call', async () => {
    renderMaintenance('/admin/maintenance/classes/new', PLANNER)
    await screen.findByTestId('class-code')
    fireEvent.change(screen.getByTestId('class-code'), { target: { value: 'VAN' } })
    fireEvent.change(screen.getByTestId('class-name'), { target: { value: 'Delivery vans' } })
    fireEvent.click(screen.getByTestId('class-work-add'))
    fireEvent.click(screen.getByTestId('class-work-add'))
    fireEvent.change(screen.getByTestId('class-work-key-0'), { target: { value: 'oil' } })
    fireEvent.change(screen.getByTestId('class-work-name-0'), { target: { value: 'Oil change' } })
    fireEvent.change(screen.getByTestId('class-work-key-1'), { target: { value: 'oil' } })
    fireEvent.change(screen.getByTestId('class-work-name-1'), { target: { value: 'Oil change again' } })
    fireEvent.click(screen.getByTestId('class-save'))
    // The message belongs to the row that repeats the key, and to no other row.
    expect(await screen.findByTestId('class-work-key-field-1')).toHaveTextContent(
      'Two work types share a key.',
    )
    expect(screen.getByTestId('class-work-key-field-0')).not.toHaveTextContent(
      'Two work types share a key.',
    )
    expect(bodiesOf(client, `${API}/classes`)).toHaveLength(0)
  })

  it('the error of the work types is gone once the row is changed', async () => {
    renderMaintenance('/admin/maintenance/classes/new', PLANNER)
    await screen.findByTestId('class-code')
    fireEvent.change(screen.getByTestId('class-code'), { target: { value: 'VAN' } })
    fireEvent.change(screen.getByTestId('class-name'), { target: { value: 'Delivery vans' } })
    fireEvent.click(screen.getByTestId('class-work-add'))
    fireEvent.click(screen.getByTestId('class-work-add'))
    fireEvent.change(screen.getByTestId('class-work-key-0'), { target: { value: 'oil' } })
    fireEvent.change(screen.getByTestId('class-work-name-0'), { target: { value: 'Oil change' } })
    fireEvent.change(screen.getByTestId('class-work-key-1'), { target: { value: 'oil' } })
    fireEvent.change(screen.getByTestId('class-work-name-1'), { target: { value: 'Oil change again' } })
    fireEvent.click(screen.getByTestId('class-save'))
    await screen.findByTestId('class-work-key-field-1')
    expect(screen.getByTestId('class-work-key-field-1')).toHaveTextContent('Two work types share a key.')
    // The user fixes the key: the message of the row goes with it.
    fireEvent.change(screen.getByTestId('class-work-key-1'), { target: { value: 'filter' } })
    expect(screen.getByTestId('class-work-key-field-1')).not.toHaveTextContent(
      'Two work types share a key.',
    )
  })

  it('the client check refuses a list of more than twenty work types', () => {
    const many: WorkTypeDraft[] = Array.from({ length: 21 }, (_, i) => ({
      key: `work_${i}`,
      name: 'A work',
      period_value: 1,
      period_unit: 'day',
      checklist: '',
    }))
    expect(validateWorkTypes(many)).toBe('maintenance.classes.form.errors.workTypesTooMany')
  })

  it('the client check refuses a list without work types', () => {
    expect(validateWorkTypes([])).toBe('maintenance.classes.form.errors.workTypesRequired')
  })

  it('the client check refuses a key with an upper-case letter', () => {
    const list: WorkTypeDraft[] = [
      { key: 'Oil', name: 'Oil change', period_value: 30, period_unit: 'day', checklist: '' },
    ]
    expect(validateWorkTypes(list)).toBe('maintenance.classes.form.errors.workTypeKeyInvalid')
  })

  it('the client check refuses a period outside the range of the unit', () => {
    const days: WorkTypeDraft[] = [
      { key: 'oil', name: 'Oil change', period_value: 0, period_unit: 'day', checklist: '' },
    ]
    expect(validateWorkTypes(days)).toBe('maintenance.classes.form.errors.workTypePeriodInvalid')
    const months: WorkTypeDraft[] = [
      { key: 'oil', name: 'Oil change', period_value: 200, period_unit: 'month', checklist: '' },
    ]
    expect(validateWorkTypes(months)).toBe('maintenance.classes.form.errors.workTypePeriodInvalid')
  })

  it('the client check refuses a name that is too long', () => {
    const long = 'a'.repeat(201)
    expect(validateClassName(long)).toBe('maintenance.classes.form.errors.nameTooLong')
    const list: WorkTypeDraft[] = [
      { key: 'oil', name: long, period_value: 30, period_unit: 'day', checklist: '' },
    ]
    expect(validateWorkTypes(list)).toBe('maintenance.classes.form.errors.workTypeNameTooLong')
  })

  it('the form stops at twenty work types and says why', async () => {
    renderMaintenance('/admin/maintenance/classes/new', PLANNER)
    await screen.findByTestId('class-code')
    for (let i = 0; i < 20; i += 1) fireEvent.click(screen.getByTestId('class-work-add'))
    expect(screen.getByTestId('class-work-add')).toBeDisabled()
    expect(screen.getByTestId('class-work-cap')).toHaveTextContent('A class holds at most 20 work types.')
  })

  it('a reader without MaintenancePlanManage sees no New class and no Edit', async () => {
    renderMaintenance('/admin/maintenance/classes/k-1', READER)
    await screen.findByTestId('maintenance-class-detail')
    expect(screen.queryByTestId('class-create')).not.toBeInTheDocument()
    expect(screen.queryByTestId('class-edit')).not.toBeInTheDocument()
  })

  it('the planner sees the New class button and the Edit of the record', async () => {
    renderMaintenance('/admin/maintenance/classes/k-1', PLANNER)
    expect(await screen.findByTestId('class-create')).toBeInTheDocument()
    expect(await screen.findByTestId('class-edit')).toBeInTheDocument()
  })
})
