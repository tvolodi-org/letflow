// @vitest-environment jsdom
/** T-3533, T-3577 (BP-STOCK-17) — defaults of a new stock document: department, location, responsible, receive date. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import type { AccessState } from '@/auth/access/types'
import { DOCS, LIST, MASTERS, fakeDocument, fakeMasters, queryBodies, rec, renderStock, stockDoc, withPost } from './stockTestKit'

expect.extend(jestDomMatchers)
vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock-defaults' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn(), postWithHeaders: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const NEW = `${LIST}/new`
const TWO_UNITS = { ...MASTERS, org_unit: [rec('u1', { name: 'Main store' }), rec('u2', { name: 'Branch store' })] }
const asUser: AccessState = { status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['StockRead', 'StockPost'], user_id: 'user-9' } }
const KEY = 'letflow.stockDoc.last.tid-stock-defaults.user-9'

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  // 20:30 UTC on 30 Nov is already 01:30 on 1 Dec in the tenant zone (Asia/Almaty).
  vi.useFakeTimers({ toFake: ['Date'] })
  vi.setSystemTime(new Date('2026-11-30T20:30:00Z'))
  localStorage.clear()
  fakeMasters(clientMock)
  clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
})
afterEach(() => (cleanup(), vi.useRealTimers()))

const form = () => within(screen.getByTestId('document-form'))
const input = (label: string | RegExp, scope?: ReturnType<typeof form>) => (scope ?? form()).getByLabelText(label) as HTMLInputElement
const side = (s: 'from' | 'to') => within(screen.getByTestId(`side-${s}`))
/** REQ-965: the picker shows the display of the record it holds; its list is drawn while the picker is open. */
async function ready(display = 'Main store') {
  await screen.findByTestId('document-form')
  await waitFor(() => expect(input('Department')).toHaveValue(display))
}
const settled = async () => {
  await screen.findByTestId('document-form')
  await waitFor(() => expect(input('Storage place')).toHaveValue('Shelf A'))
  await waitFor(() => expect(input('Responsible')).toHaveValue('Aigul B.'))
}

describe('T-3533/T-3577 the department is proposed', () => {
  it.each(['receipt', 'issue', 'write_off', 'opening'])('%s: one unit is selected and can be changed', async (kind) => {
    renderStock(`${NEW}?kind=${kind}`, withPost)
    await waitFor(() => expect(input('Department').value).toBe('Main store'))
    expect(input('Department')).not.toBeDisabled()
  })

  it.each(['transfer', 'hand_over', 'return'])('%s: one unit is selected on both sides', async (kind) => {
    renderStock(`${NEW}?kind=${kind}`, withPost)
    await waitFor(() => expect(input('Department', side('from')).value).toBe('Main store'))
    expect(input('Department', side('to')).value).toBe('Main store')
  })

  it('two units and no last used value: the first one', async () => {
    fakeMasters(clientMock, TWO_UNITS)
    renderStock(`${NEW}?kind=receipt`, asUser)
    await waitFor(() => expect(input('Department').value).toBe('Main store'))
  })

  it.each([['u2', 'Branch store'], ['gone', 'Main store']])('last used value %s: %s is proposed', async (last, expected) => {
    localStorage.setItem(KEY, JSON.stringify({ orgUnitId: last }))
    fakeMasters(clientMock, TWO_UNITS)
    renderStock(`${NEW}?kind=receipt`, asUser)
    await waitFor(() => expect(input('Department').value).toBe(expected))
  })

  it('the user clears it: it is not selected again', async () => {
    renderStock(`${NEW}?kind=receipt`, withPost)
    await waitFor(() => expect(input('Department').value).toBe('Main store'))
    fireEvent.click(screen.getByTestId('stock-picker-org-unit-clear'))
    fireEvent.change(input(/^Note/), { target: { value: 'later render' } })
    expect(input('Department').value).toBe('')
    expect(form().getByText('Choose the department.')).toBeInTheDocument()
  })

  it('a saved draft keeps its own department', async () => {
    fakeDocument(clientMock, stockDoc({ org_unit_id: null, received_on: null }))
    renderStock(`${LIST}/d1`, withPost)
    fireEvent.click(await screen.findByRole('button', { name: 'Edit' }))
    await settled()
    expect(input('Department').value).toBe('')
    expect(input(/^Received on/).value).toBe('')
  })
})

describe('T-3533 Responsible is proposed on every one-side kind with the field', () => {
  it.each(['receipt', 'issue', 'write_off'])('%s: the linked employee', async (kind) => {
    fakeMasters(clientMock, { ...MASTERS, org_employee: [rec('e1', { full_name: 'Aigul B.' }), rec('e2', { full_name: 'Marat K.', user_id: 'user-9' })] })
    renderStock(`${NEW}?kind=${kind}`, asUser)
    await ready()
    await waitFor(() => expect(input('Responsible').value).toBe('Marat K.'))
  })
})

describe('T-3577 remembered values and messages', () => {
  const TWO = { ...TWO_UNITS, location_node: [rec('l1', { name: 'Shelf A' }), rec('l2', { name: 'Shelf B' })], org_employee: [rec('e1', { full_name: 'Aigul B.' }), rec('e2', { full_name: 'Marat K.' })] }
  const LAST = { orgUnitId: 'u2', locationId: 'l2', responsibleId: 'e2' }

  it('a saved document is remembered for this user', async () => {
    fakeMasters(clientMock, TWO)
    fakeDocument(clientMock, stockDoc({ org_unit_id: 'u2', location_id: 'l2', responsible_id: 'e2' }))
    clientMock.put.mockResolvedValue(stockDoc())
    renderStock(`${LIST}/d1`, asUser)
    fireEvent.click(await screen.findByRole('button', { name: 'Edit' }))
    await ready('Branch store')
    fireEvent.click(screen.getByRole('button', { name: 'Save draft' }))
    await waitFor(() => expect(JSON.parse(localStorage.getItem(KEY) ?? '{}')).toEqual(LAST))
    expect(clientMock.put.mock.calls[0][0]).toBe(`${DOCS}/d1`)
  })

  it.each(['receipt', 'hand_over'])('%s: the remembered place and responsible are proposed', async (kind) => {
    localStorage.setItem(KEY, JSON.stringify(LAST))
    fakeMasters(clientMock, TWO)
    renderStock(`${NEW}?kind=${kind}`, asUser)
    const scope = () => (kind === 'receipt' ? form() : side('from'))
    await waitFor(() => expect(input('Storage place', scope()).value).toBe('Shelf B'))
    await waitFor(() => expect(input('Responsible', scope()).value).toBe('Marat K.'))
    if (kind === 'hand_over') expect(input('Storage place', side('to')).value).toBe('Shelf B')
    fireEvent.click(screen.getByTestId(kind === 'receipt' ? 'stock-picker-location-clear' : 'stock-picker-location-from-clear'))
    expect(input('Storage place', scope()).value).toBe('')
    expect(scope().getByText('Choose the storage place.')).toBeInTheDocument()
  })

  it('no linked employee, no location used, no department: each field says why it is empty', async () => {
    fakeMasters(clientMock, { ...MASTERS, org_unit: [] })
    renderStock(`${NEW}?kind=receipt`, asUser)
    expect(await screen.findByText('Your account is not linked to an employee: choose one.')).toBeInTheDocument()
    expect(await screen.findByText('There is no active department to choose.')).toBeInTheDocument()
    expect(await screen.findByText('Choose the storage place.')).toBeInTheDocument()
  })

  it.each([[new Error('server is down'), 'server is down'], [{ status: 500, message: '' }, '500']])('a list that cannot be read shows the error (%#)', async (failure, text) => {
    const masters = clientMock.post.getMockImplementation()!
    clientMock.post.mockImplementation(async (p: string, b: Record<string, unknown>) => {
      if (b['entity_type'] === 'org_unit') throw failure
      return masters(p, b)
    })
    renderStock(`${NEW}?kind=receipt`, asUser)
    expect(await screen.findByText(`The list could not be read: ${text}`)).toBeInTheDocument()
  })
})

describe('REQ-959 the Save is blocked when a required reference is missing', () => {
  it.each([
    ['org_unit', 'There is no active department to choose.'],
    ['location_node', 'There is no active storage place to choose.'],
    ['org_employee', 'There is no active employee to choose.'],
  ])('the %s list is empty: the Save is blocked and the picker says why', async (type, text) => {
    fakeMasters(clientMock, { ...MASTERS, [type]: [] })
    renderStock(`${NEW}?kind=receipt`, asUser)
    await screen.findByTestId('document-form')
    expect(await screen.findByText(text)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Save draft' })).toBeDisabled()
  })

  it('every list holds records: the Save is not blocked', async () => {
    renderStock(`${NEW}?kind=receipt`, asUser)
    await ready()
    expect(screen.getByRole('button', { name: 'Save draft' })).not.toBeDisabled()
  })
})

describe('T-5790 a master record made after the list was read is offered by the new document', () => {
  // Covers stock/documents/DocumentForm.tsx, which asks stock/register/stockPickers.ts (usePickerState) for a fresh read.
  // The list of documents reads the departments for its filter; the app keeps that answer fresh for 30 s.
  it.each([
    ['org_unit', 'Department', 'Main store'],
    ['location_node', 'Storage place', 'Shelf A'],
    ['org_employee', 'Responsible', 'Aigul B.'],
  ])('%s: the form reads it again', async (type, label, shown) => {
    localStorage.setItem(KEY, JSON.stringify({ locationId: 'l1', responsibleId: 'e1' }))
    fakeMasters(clientMock, { ...MASTERS, [type]: [] })
    renderStock(LIST, asUser, 30_000)
    await waitFor(() => expect(queryBodies(clientMock, 'org_unit').length).toBeGreaterThan(0))
    // The form is opened once with the list still empty, so that every picker of the form is in the cache.
    const open = async () => {
      fireEvent.click((await screen.findAllByRole('button', { name: 'New document' }))[0])
      fireEvent.click(await screen.findByRole('menuitem', { name: 'Receipt' }))
      await screen.findByTestId('document-form')
    }
    await open()
    await waitFor(() => expect(queryBodies(clientMock, type).length).toBeGreaterThan(0))
    fireEvent.click(screen.getByRole('button', { name: 'Back' }))
    await waitFor(() => expect(screen.queryByTestId('document-form')).toBeNull())
    fakeMasters(clientMock)
    await open()
    await waitFor(() => expect(input(label).value).toBe(shown))
    await waitFor(() => expect(screen.getByRole('button', { name: 'Save draft' })).not.toBeDisabled())
  })
})

describe('T-3533 dates of a new receipt', () => {
  it('event time is now and the receive date is today, in the tenant zone', async () => {
    renderStock(`${NEW}?kind=receipt`, withPost)
    await ready()
    expect(input('Event time, date').value).toBe('2026-12-01')
    expect(input('Event time, time').value).toBe('01:30')
    expect(input(/^Received on/).value).toBe('2026-12-01')
  })

  it('the untouched receive date follows a back-dated event date', async () => {
    renderStock(`${NEW}?kind=receipt`, withPost)
    await ready()
    fireEvent.change(input('Event time, date'), { target: { value: '2026-11-20' } })
    await waitFor(() => expect(input(/^Received on/).value).toBe('2026-11-20'))
  })

  it.each(['2026-11-18', ''])('a receive date the user set to "%s" is not overwritten', async (value) => {
    renderStock(`${NEW}?kind=receipt`, withPost)
    await ready()
    fireEvent.change(input(/^Received on/), { target: { value } })
    fireEvent.change(input('Event time, date'), { target: { value: '2026-11-20' } })
    expect(input(/^Received on/).value).toBe(value)
  })
})
