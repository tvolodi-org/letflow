// @vitest-environment jsdom
/** T-5393 (BP-HR-21): covers `web/src/modules/hr/HrOrderPage.tsx` and
 *  `web/src/modules/hr/HrOrderForms.tsx`, rendered through the routes of the module.
 *  An order that is not a draft is shown as fixed text. Every field of its form is
 *  closed, and the controls that add or remove a line or a date are not shown. A draft keeps them.
 *  The employees and the orders are invented (D-261). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { hrRouteObjects } from '../hrRoutes'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({
  get: vi.fn(),
  put: vi.fn(),
  post: vi.fn(),
  patch: vi.fn(),
  delete: vi.fn(),
  postFile: vi.fn(),
  getBlob: vi.fn(),
}))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const LIST = '/api/v1/modules/hr/orders'
const CARD = { record_id: 'c-1', surname: 'Invented', name: 'Employee', personnel_number: '000001' }

const COMMON = { record_id: 'o-1', order_date: '2026-12-01', basis: 'Invented basis', employees: ['c-1', 'c-2'] }

/** One invented order of every kind the screen draws. */
const ORDERS: Record<string, Record<string, unknown>> = {
  bonus: {
    ...COMMON,
    kind: 'bonus',
    series: 'k',
    body: {
      reason: 'Invented reason',
      lines: [
        { employee_id: 'c-1', amount: '150000' },
        { employee_id: 'c-2', amount: '120000' },
      ],
    },
  },
  weekend_work: {
    ...COMMON,
    kind: 'weekend_work',
    series: 'k',
    body: { dates: [{ date: '2026-12-06', hours: '4' }], consent: true, pay_note: 'Invented note' },
  },
  overtime: {
    ...COMMON,
    kind: 'overtime',
    series: 'k',
    employees: ['c-1'],
    body: { date: '2026-12-07', hours: '2', pay_multiplier: '1.5' },
  },
  business_trip: {
    ...COMMON,
    kind: 'business_trip',
    series: 'p',
    body: {
      destination: 'Invented town',
      purpose: 'Invented purpose',
      from: '2026-12-10',
      to: '2026-12-12',
      daily_rate: '10000',
      expense_lines: 'Invented lines',
    },
  },
  transfer: {
    ...COMMON,
    kind: 'transfer',
    series: 'k',
    employees: ['c-1'],
    body: { new_unit_id: 'u-1', new_position_id: '', from_date: '2026-12-15' },
  },
  leave: {
    ...COMMON,
    kind: 'leave',
    series: 'ls',
    employees: ['c-1'],
    body: { application_id: 'a-1', leave_type: 'annual_leave', from: '2026-12-10', to: '2026-12-12' },
  },
  dismissal: {
    ...COMMON,
    kind: 'dismissal',
    series: 'ls',
    employees: ['c-1'],
    body: { type: 'agreement', last_working_day: '2026-12-31', compensation_days: '3' },
  },
  hiring: {
    ...COMMON,
    kind: 'hiring',
    series: 'ls',
    employees: ['c-1'],
    body: { contract_id: 'k-1' },
  },
  cancellation: {
    ...COMMON,
    kind: 'cancellation',
    series: 'k',
    body: { reason: 'Invented reason' },
  },
}

function fakeServer(order: unknown) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === LIST) return { items: [], truncated: false }
    if (path.endsWith('/history')) return { items: [], truncated: false }
    if (path.startsWith(`${LIST}/`)) return order
    if (path.startsWith('/api/v1/modules/hr/employees/')) return CARD
    return {}
  })
  clientMock.post.mockResolvedValue({ items: [], next_cursor: null })
}

function Routes() {
  return useRoutes(hrRouteObjects)
}

async function openOrder(kind: string, state: string) {
  fakeServer({ ...ORDERS[kind], state, ...(state === 'draft' ? {} : { number: 'HR-2026-01-К' }) })
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider
        state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] } }}
      >
        <MemoryRouter initialEntries={['/admin/hr/orders/o-1']}>
          <Routes />
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
  await waitFor(() => expect(screen.getByTestId('hr-order-kind')).toBeInTheDocument())
  await waitFor(() => expect(basisInput().value).toBe('Invented basis'))
}

const basisInput = () => document.getElementById('hr-order-basis') as HTMLInputElement

/** Every control of the form of the order: the card above the history, without its action buttons. */
const formControls = () => {
  const card = basisInput().closest('section') as HTMLElement
  return Array.from(card.querySelectorAll<HTMLInputElement>('input, select, textarea'))
}
const nameOf = (el: HTMLInputElement) => el.id || el.name || el.getAttribute('aria-label') || el.type
const LINE_CONTROLS = /^hr-order-(remove-line|remove-date)-\d+$|^hr-order-add-(line|date)$|^hr-order-employee-\d+-clear$/
const lineControls = () =>
  Array.from(document.querySelectorAll('[data-testid]'))
    .map((el) => el.getAttribute('data-testid') as string)
    .filter((id) => LINE_CONTROLS.test(id))

/** The chosen employee of a line (leave and dismissal show theirs as plain text) is the value of a
 *  locked control, and the label of the field names it. */
async function expectLockedEmployees() {
  if (screen.queryByTestId('hr-leave-order-employee') || !document.querySelector('[data-testid^="hr-order-employee-"]'))
    return
  const chosen = screen.getAllByTestId(/^hr-order-employee-\d+-chosen$/)
  for (const el of chosen) {
    await waitFor(() => expect(el).toHaveTextContent('Invented Employee, 000001'))
    expect(el.closest('.lf-control')).toHaveAttribute('aria-disabled', 'true')
    expect((el as HTMLOutputElement).labels?.[0]).toHaveTextContent('Employee')
  }
}

beforeEach(() => {
  clientMock.get.mockReset()
  clientMock.post.mockReset()
})
afterEach(() => cleanup())

describe('T-5393 an order that is not a draft is fixed', () => {
  const cases = Object.keys(ORDERS).flatMap((kind) =>
    ['executed', 'approved', 'printed', 'closed', 'cancelled'].map((state) => [kind, state] as const),
  )

  it.each(cases)('%s %s: no active field, no line or date control', async (kind, state) => {
    await openOrder(kind, state)
    expect(formControls().filter((el) => !el.disabled).map(nameOf)).toEqual([])
    expect(lineControls()).toEqual([])
    // A disabled input must also be drawn locked: the box around it says so.
    expect(
      formControls()
        .filter((el) => el.closest('.lf-control') && el.closest('.lf-control')?.getAttribute('aria-disabled') !== 'true')
        .map(nameOf),
    ).toEqual([])
    await expectLockedEmployees()
    const hint = screen.getByTestId('hr-order-fixed')
    expect(hint).toHaveTextContent('The fields of this order cannot be changed.')
    const canCancel = ['approved', 'printed', 'closed'].includes(state) && kind !== 'cancellation'
    expect(/cancel it by another order/.test(hint.textContent ?? '')).toBe(canCancel)
    expect(screen.queryByTestId('hr-order-cancel') !== null).toBe(canCancel)
  })

  it.each(['hiring', 'cancellation'])('%s: a fixed order names its employees, with no search and no amount', async (kind) => {
    await openOrder(kind, 'approved')
    const chosen = screen.getAllByTestId(/^hr-order-employee-\d+-chosen$/)
    expect(chosen).toHaveLength((ORDERS[kind].employees as string[]).length)
    await waitFor(() => expect(chosen[0]).toHaveTextContent('Invented Employee, 000001'))
    expect(screen.queryByTestId(/^hr-order-employee-\d+-search$/)).not.toBeInTheDocument()
    expect(document.querySelector('[name^="hr-order-amount-"]')).toBeNull()
  })

  it('a draft hiring order keeps its employee search and amount field', async () => {
    await openOrder('hiring', 'draft')
    expect(screen.getByTestId('hr-order-employee-0-search')).toBeInTheDocument()
    expect(document.querySelector('[name="hr-order-amount-0"]')).toBeEnabled()
  })

  it('a draft bonus order keeps the amounts, "Remove" and "Add employee"', async () => {
    await openOrder('bonus', 'draft')
    expect(document.querySelector('[name="hr-order-amount-0"]')).toBeEnabled()
    expect(basisInput()).toBeEnabled()
    expect(screen.getByTestId('hr-order-remove-line-0')).toBeInTheDocument()
    expect(screen.getByTestId('hr-order-remove-line-1')).toBeInTheDocument()
    expect(screen.getByTestId('hr-order-add-line')).toBeInTheDocument()
    expect(screen.getByTestId('hr-order-employee-0-clear')).toBeInTheDocument()
    expect(screen.queryByTestId('hr-order-fixed')).not.toBeInTheDocument()
  })

  it('a draft work on a day off keeps the dates and their controls', async () => {
    await openOrder('weekend_work', 'draft')
    expect(formControls().filter((el) => el.disabled)).toEqual([])
    expect(screen.getByTestId('hr-order-remove-date-0')).toBeInTheDocument()
    expect(screen.getByTestId('hr-order-add-date')).toBeInTheDocument()
  })
})
