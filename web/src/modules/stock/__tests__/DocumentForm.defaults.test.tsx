// @vitest-environment jsdom
/** T-3533 (BP-STOCK-01) — defaults of a new stock document: the only org unit, the linked employee, the receive date. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import type { AccessState } from '@/auth/access/types'
import { LIST, MASTERS, fakeDocument, fakeMasters, rec, renderStock, stockDoc, withPost } from './stockTestKit'

expect.extend(jestDomMatchers)
vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock-defaults' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const NEW = `${LIST}/new`
const TWO_UNITS = { ...MASTERS, org_unit: [rec('u1', { name: 'Main store' }), rec('u2', { name: 'Branch store' })] }
const asUser: AccessState = { status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['StockRead', 'StockPost'], user_id: 'user-9' } }

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  // 20:30 UTC on 30 Nov is already 01:30 on 1 Dec in the tenant zone (Asia/Almaty).
  vi.useFakeTimers({ toFake: ['Date'] })
  vi.setSystemTime(new Date('2026-11-30T20:30:00Z'))
  fakeMasters(clientMock)
  clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
})
afterEach(() => (cleanup(), vi.useRealTimers()))

const form = () => within(screen.getByTestId('document-form'))
const input = (label: string | RegExp, scope?: ReturnType<typeof form>) => (scope ?? form()).getByLabelText(label) as HTMLInputElement
const side = (s: 'from' | 'to') => within(screen.getByTestId(`side-${s}`))
async function ready(option = 'Main store') {
  await screen.findByTestId('document-form')
  await form().findAllByRole('option', { name: option })
}
const settled = async () => {
  await ready('Shelf A')
  await form().findAllByRole('option', { name: 'Aigul B.' })
}

describe('T-3533 the only org unit is preselected', () => {
  it.each(['receipt', 'issue', 'write_off', 'opening'])('%s: one unit is selected and can be changed', async (kind) => {
    renderStock(`${NEW}?kind=${kind}`, withPost)
    await waitFor(() => expect(input('Org unit').value).toBe('u1'))
    expect(input('Org unit')).not.toBeDisabled()
  })

  it.each(['transfer', 'hand_over', 'return'])('%s: one unit is selected on both sides', async (kind) => {
    renderStock(`${NEW}?kind=${kind}`, withPost)
    await waitFor(() => expect(input('Org unit', side('from')).value).toBe('u1'))
    expect(input('Org unit', side('to')).value).toBe('u1')
  })

  it('two units: nothing is selected', async () => {
    fakeMasters(clientMock, TWO_UNITS)
    renderStock(`${NEW}?kind=receipt`, withPost)
    await settled()
    expect(input('Org unit').value).toBe('')
  })

  it('a truncated list with one unit: nothing is selected', async () => {
    const masters = clientMock.post.getMockImplementation()!
    let n = 0
    clientMock.post.mockImplementation(async (p: string, b: Record<string, unknown>) => {
      const res = (await masters(p, b)) as { items: unknown[]; next_cursor: string | null }
      if (b['entity_type'] !== 'org_unit') return res
      n += 1
      return { items: n === 1 ? res.items : [], next_cursor: `more${n}` }
    })
    renderStock(`${NEW}?kind=receipt`, withPost)
    await screen.findAllByTestId('list-truncated')
    await form().findByRole('option', { name: 'Main store' })
    expect(input('Org unit').value).toBe('')
  })

  it('the user clears it: it is not selected again', async () => {
    renderStock(`${NEW}?kind=receipt`, withPost)
    await waitFor(() => expect(input('Org unit').value).toBe('u1'))
    fireEvent.change(input('Org unit'), { target: { value: '' } })
    fireEvent.change(input(/^Note/), { target: { value: 'later render' } })
    expect(input('Org unit').value).toBe('')
  })

  it('a saved draft keeps its own org unit', async () => {
    fakeDocument(clientMock, stockDoc({ org_unit_id: null, received_on: null }))
    renderStock(`${LIST}/d1`, withPost)
    fireEvent.click(await screen.findByRole('button', { name: 'Edit' }))
    await settled()
    expect(input('Org unit').value).toBe('')
    expect(input(/^Received on/).value).toBe('')
  })
})

describe('T-3533 Responsible is proposed on every one-side kind with the field', () => {
  it.each(['receipt', 'issue', 'write_off'])('%s: the linked employee', async (kind) => {
    fakeMasters(clientMock, { ...MASTERS, org_employee: [rec('e1', { full_name: 'Aigul B.' }), rec('e2', { full_name: 'Marat K.', user_id: 'user-9' })] })
    renderStock(`${NEW}?kind=${kind}`, asUser)
    await ready('Marat K.')
    await waitFor(() => expect(input('Responsible').value).toBe('e2'))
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
