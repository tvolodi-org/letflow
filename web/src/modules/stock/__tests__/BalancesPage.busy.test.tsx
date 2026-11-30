// @vitest-environment jsdom
/** T-3465 (SR-7): the balances screen when the server answers 503 "busy". The real client runs; only fetch is faked. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { _resetRequestGate } from '@/api/requestGate'
import { MASTERS, BAL, renderStock } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }),
}))

const ROW = { sku: 'i1', location: 'l1', org_unit: 'u1', responsible: 'e1', lot: 't1', unit_ref: 'm1', quantity: '12.500' }
const json = (status: number, body: unknown, headers: Record<string, string> = {}) =>
  new Response(JSON.stringify(body), { status, headers })

/** The balances read answers busy `refusals` times, then the row. */
let refusals = 0
let balanceReads = 0

beforeEach(() => {
  _resetRequestGate()
  refusals = 0
  balanceReads = 0
  // Retry-After 0: the client waits only its jitter, so the test needs no fake timers.
  window.fetch = vi.fn(async (url: string, init?: RequestInit) => {
    if (url.startsWith('/api/v1/modules/stock/balances')) {
      balanceReads += 1
      return balanceReads <= refusals
        ? json(503, { type: 'problems/service-unavailable', title: 'Service Unavailable' }, { 'Retry-After': '0' })
        : json(200, { ledger_seq: 42, next_cursor: null, rows: [ROW] })
    }
    const body = JSON.parse(String(init?.body ?? '{}')) as { entity_type?: string }
    return json(200, { items: MASTERS[body.entity_type ?? ''] ?? [], next_cursor: null })
  }) as unknown as typeof window.fetch
})
afterEach(() => {
  cleanup()
  useUiLocaleStore.setState({ choice: null })
})

describe('BalancesPage and a busy server (S1-S3)', () => {
  it('S1: one 503 then a 200 shows the row, with no busy message', async () => {
    refusals = 1
    renderStock(BAL)
    expect(await screen.findByText('12.5', undefined, { timeout: 3000 })).toBeInTheDocument()
    expect(screen.queryByText(/server is busy/i)).toBeNull()
    expect(balanceReads).toBe(2)
  })

  it('S2: three 503 show the busy message and Retry, not an empty list; Retry then shows the row', async () => {
    refusals = 3
    renderStock(BAL)
    expect(await screen.findByText('The server is busy, try again', undefined, { timeout: 3000 })).toBeInTheDocument()
    expect(balanceReads).toBe(3)
    // the list stays mounted (the splitter needs it) but hidden: no "No balances found" and no table on screen
    expect(screen.getByTestId('datatable-empty-state')).not.toBeVisible()
    expect(screen.queryByRole('table')).toBeNull()
    fireEvent.click(screen.getByRole('button', { name: 'Retry' }))
    expect(await screen.findByText('12.5', undefined, { timeout: 3000 })).toBeInTheDocument()
    expect(screen.queryByText('The server is busy, try again')).toBeNull()
  })

  it.each([
    ['ru', 'Сервер занят, повторите попытку', 'Повторить'],
    ['kk', 'Сервер бос емес, қайталап көріңіз', 'Қайталау'],
  ] as const)('S3: the message and the button are translated (%s)', async (locale, message, button) => {
    useUiLocaleStore.setState({ choice: locale })
    refusals = 3
    renderStock(BAL)
    expect(await screen.findByText(message, undefined, { timeout: 3000 })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: button })).toBeInTheDocument()
  })
})
