// @vitest-environment jsdom
/** SCRATCH: measures where the time of the contract tab test goes. Deleted before the round ends. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { clearAllToasts } from '@/hooks/useToast'
import { HrContractTab } from '../HrContractTab'
import { HrIntlProvider } from '../hrMessages'
import { hrQueryKeys } from '../hrQueryKeys'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), patch: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const CONTRACTS = '/api/v1/modules/hr/employees/card-1/contracts'
const CALENDAR = '/api/v1/modules/hr/working-calendar'
const ENTITIES = '/api/v1/entities/query'
const UNIT = { record_id: 'u-1', field_values: { code: 'HR', name: 'Human resources', active: true } }
const POSITION = { record_id: 'p-1', field_values: { code: 'HR-SPEC', name: 'HR specialist', org_unit_id: 'u-1', active: true } }
const SAVED_CONTRACT = {
  employee_id: 'emp-1',
  contract: {
    kind: 'fixed_term',
    contract_date: '2026-01-10',
    start_date: '2026-01-15',
    end_date: '2027-01-15',
    unit_id: 'u-1',
    position_id: 'p-1',
    work_place: 'Almaty',
    salary: '150000',
    probation_months: 3,
    probation_from: '2026-02-01',
    probation_to: '2026-04-01',
    probation_reason: '',
  },
  contract_id: 'c-1',
  number: 'Д-000012',
  state: 'valid',
  register_row_id: 'r-1',
  assignment: { record_id: 'as-1', unit_id: 'u-1', position_id: 'p-1', from_date: '2026-01-15' },
}

const tick = (): Promise<void> => new Promise(resolve => setTimeout(resolve, 0))

function fakeServer() {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === CONTRACTS) return SAVED_CONTRACT
    if (path === CALENDAR) {
      return { items: [], year: 2026, source: 'company', schedule: { hours_per_day: 8 }, today: '2026-12-24' }
    }
    return {}
  })
  clientMock.post.mockImplementation(async (path: string) => {
    if (path === ENTITIES) return { items: [UNIT, POSITION], next_cursor: null }
    return {}
  })
}

function wrap(node: React.ReactElement, client?: QueryClient) {
  const queryClient = client ?? new QueryClient({ defaultOptions: { queries: { retry: false } } })
  const tree = (inner: React.ReactElement) => (
    <QueryClientProvider client={queryClient}>
      <AccessStateProvider
        state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] } } as never}
      >
        <MemoryRouter>
          <HrIntlProvider locale="en">{inner}</HrIntlProvider>
        </MemoryRouter>
        <ToastContainer />
      </AccessStateProvider>
    </QueryClientProvider>
  )
  return render(tree(node))
}

const salaryValue = (): string | null => {
  const node = document.querySelector<HTMLInputElement>('[data-testid="hr-contract-salary"]')
  return node ? node.value : null
}

beforeEach(() => {
  useUiLocaleStore.setState({ locale: 'en' } as never)
  clearAllToasts()
  Object.values(clientMock).forEach(m => m.mockReset())
})
afterEach(() => cleanup())

describe('scratch', () => {
  it('V1: act + mock deferred + one tick', async () => {
    fakeServer()
    const answered = new Promise<void>(resolve => {
      const read = clientMock.get.getMockImplementation()!
      clientMock.get.mockImplementation(async (path: string) => {
        const value = await read(path)
        if (path === CONTRACTS) resolve()
        return value
      })
    })
    const t0 = Date.now()
    wrap(<HrContractTab cardId="card-1" />)
    await act(async () => {
      await answered
      await tick()
    })
    const t1 = Date.now()
    console.log('V1 t=' + (t1 - t0) + ' salary=' + salaryValue())
  })

  it('V2: act + query promise + one tick', async () => {
    fakeServer()
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    const t0 = Date.now()
    wrap(<HrContractTab cardId="card-1" />, client)
    const query = client.getQueryCache().find({ queryKey: hrQueryKeys.employeeContract('tid-hr', 'card-1') })
    await act(async () => {
      await query?.promise
      await tick()
    })
    const t1 = Date.now()
    console.log('V2 t=' + (t1 - t0) + ' salary=' + salaryValue())
  })

  it('V3: act + mock deferred + two ticks', async () => {
    fakeServer()
    const answered = new Promise<void>(resolve => {
      const read = clientMock.get.getMockImplementation()!
      clientMock.get.mockImplementation(async (path: string) => {
        const value = await read(path)
        if (path === CONTRACTS) resolve()
        return value
      })
    })
    const t0 = Date.now()
    wrap(<HrContractTab cardId="card-1" />)
    await act(async () => {
      await answered
      await tick()
      await tick()
    })
    const t1 = Date.now()
    console.log('V3 t=' + (t1 - t0) + ' salary=' + salaryValue())
  })

  it('V4: fake timers', async () => {
    fakeServer()
    vi.useFakeTimers()
    try {
      const t0 = Date.now()
      wrap(<HrContractTab cardId="card-1" />)
      await act(async () => {
        await vi.advanceTimersByTimeAsync(0)
      })
      const t1 = Date.now()
      console.log('V4 t=' + (t1 - t0) + ' salary=' + salaryValue())
    } finally {
      vi.useRealTimers()
    }
  })

  it('V5: bounded flush loop', async () => {
    fakeServer()
    const t0 = Date.now()
    wrap(<HrContractTab cardId="card-1" />)
    let rounds = 0
    while (salaryValue() !== '150000' && rounds < 10) {
      rounds += 1
      await act(async () => {
        await tick()
      })
    }
    const t1 = Date.now()
    console.log('V5 t=' + (t1 - t0) + ' rounds=' + rounds + ' salary=' + salaryValue())
  })

  it('V6: mutation observer on the value', async () => {
    fakeServer()
    const t0 = Date.now()
    wrap(<HrContractTab cardId="card-1" />)
    const seen = await new Promise<string | null>(resolve => {
      const observer = new MutationObserver(() => resolve(salaryValue()))
      observer.observe(document.body, { childList: true, subtree: true, attributes: true, characterData: true })
      setTimeout(() => resolve(salaryValue()), 200)
    })
    const t1 = Date.now()
    console.log('V6 t=' + (t1 - t0) + ' seen=' + seen)
  })

  it('V7: act + cache subscription + tick', async () => {
    fakeServer()
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    const answered = new Promise<void>(resolve => {
      const unsub = client.getQueryCache().subscribe(event => {
        if (event.query.state.status !== 'success') return
        if (client.getQueryState(hrQueryKeys.employeeContract('tid-hr', 'card-1'))?.status !== 'success') return
        unsub()
        resolve()
      })
    })
    const t0 = Date.now()
    wrap(<HrContractTab cardId="card-1" />, client)
    await act(async () => {
      await answered
      await tick()
    })
    const t1 = Date.now()
    console.log('V7 t=' + (t1 - t0) + ' salary=' + salaryValue())
  })
})
