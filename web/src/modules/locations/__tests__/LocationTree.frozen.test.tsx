// @vitest-environment jsdom
/** G1–G5 — REQ-766 criterion 3 (the web of the count freeze): the Frozen mark of a place on the location
 *  tree and in its detail. Network mocked: the tree, the frozen list of the stock module and the modules of
 *  the tenant are answered by the mock. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import type { AccessState } from '@/auth/access/types'
import { fakeServer, rec, renderLocations } from './locationsTestKit'
import { locationsMessages } from '../locationsMessages'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-loc' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const node = (id: string, code: string, parent?: string, extra: Record<string, unknown> = {}) =>
  rec(id, 'location_node', { code, name: `Loc ${code}`, node_kind: 'zone', ...(parent ? { parent_id: parent } : {}), ...extra })
const DATA = {
  location_node: [node('n-a', 'A'), node('n-a1', 'A1', 'n-a'), node('n-b', 'B')],
}

const WITH_STOCK: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['LocationsWrite', 'StockRead'] },
}
const WITHOUT_STOCK_READ: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['LocationsWrite'] },
}

/** The end of a freeze, as the count screens show a time (the zone of the company). The freeze is in force for
 *  a long time yet, so the test does not depend on the day it runs on. */
const UNTIL = '2999-11-10 09:00'
const FREEZE_UNTIL = '2999-11-10T04:00:00Z'
const LATER_UNTIL = '2999-11-10T06:00:00Z'

interface FrozenRow {
  location_id: string
  count_number: string
  freeze_until: string
}
const frozenRow = (location_id: string, count_number: string, freeze_until: string = FREEZE_UNTIL): FrozenRow => ({
  location_id,
  count_number,
  freeze_until,
})

/** The mock of the server: the tree rows, the modules of the tenant and the frozen list of the stock module. */
function fakeStock(opts: { installed?: boolean; frozen?: FrozenRow[]; fail?: boolean } = {}) {
  fakeServer(clientMock, DATA)
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === '/api/v1/me/modules') {
      return { installed_modules: opts.installed === false ? [] : [{ module_id: 'stock', version: '1.0.0' }] }
    }
    if (path.startsWith('/api/v1/modules/stock/frozen-locations')) {
      if (opts.fail) throw new Error('the frozen list is not there')
      return { rows: opts.frozen ?? [], next_cursor: null }
    }
    return {}
  })
}

/** The calls of the frozen list: the parameters of every call of the route. */
function frozenCalls(): Record<string, unknown>[] {
  return clientMock.get.mock.calls
    .filter(([p]) => (p as string).startsWith('/api/v1/modules/stock/frozen-locations'))
    .map(([, params]) => (params ?? {}) as Record<string, unknown>)
}

/** The row of the tree that holds a place. */
function rowOf(code: string): HTMLElement {
  const row = screen.getByTitle(`Loc ${code}`).closest('.lf-tree__row')
  if (!row) throw new Error(`no tree row for ${code}`)
  return row as HTMLElement
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => cleanup())

describe('G1 the Frozen mark on the tree and in the detail', () => {
  it('marks the frozen place on its row and says it in full in the detail', async () => {
    fakeStock({ frozen: [frozenRow('n-a', 'CNT-0001')] })
    renderLocations('/admin/locations', WITH_STOCK)
    await screen.findByTitle('Loc A')

    const pill = await within(rowOf('A')).findByTestId('loc-frozen-pill')
    expect(pill).toHaveTextContent(locationsMessages.en['locations.freeze.pill'])
    // the number of the count and the end time are in the accessible name and in the tooltip, not in the row
    expect(pill).toHaveTextContent(locationsMessages.en['locations.freeze.pillLabel'].replace('{number}', 'CNT-0001').replace('{time}', UNTIL))
    expect(within(rowOf('A')).getByTitle(locationsMessages.en['locations.freeze.pillLabel'].replace('{number}', 'CNT-0001').replace('{time}', UNTIL))).toBeInTheDocument()
    // the row of a place that is not frozen carries no mark
    expect(within(rowOf('B')).queryByTestId('loc-frozen-pill')).toBeNull()

    fireEvent.click(screen.getByTitle('Loc A'))
    const banner = await screen.findByTestId('loc-frozen-banner')
    expect(banner).toHaveTextContent(
      locationsMessages.en['locations.freeze.banner'].replace('{number}', 'CNT-0001').replace('{time}', UNTIL),
    )
    // the place stays active and editable: nothing is greyed out
    expect(screen.getByText(locationsMessages.en['locations.common.active'])).toBeInTheDocument()
    expect(screen.getByTestId('loc-move-open')).toBeEnabled()
  })

  it('asks for every page of the frozen list', async () => {
    fakeStock({ frozen: [frozenRow('n-a', 'CNT-0001')] })
    clientMock.get.mockImplementation(async (path: string, params?: Record<string, unknown>) => {
      if (path === '/api/v1/me/modules') return { installed_modules: [{ module_id: 'stock', version: '1.0.0' }] }
      if (path.startsWith('/api/v1/modules/stock/frozen-locations')) {
        return params?.cursor
          ? { rows: [frozenRow('n-b', 'CNT-0002')], next_cursor: null }
          : { rows: [frozenRow('n-a', 'CNT-0001')], next_cursor: 'page-2' }
      }
      return {}
    })
    renderLocations('/admin/locations', WITH_STOCK)
    await screen.findByTitle('Loc A')
    await waitFor(() => expect(frozenCalls()).toHaveLength(2))
    expect(frozenCalls()[0]).toEqual({ limit: 200 })
    expect(frozenCalls()[1]).toEqual({ limit: 200, cursor: 'page-2' })
    await waitFor(() => expect(within(rowOf('B')).getByTestId('loc-frozen-pill')).toBeInTheDocument())
  })
})

describe('G2 when the frozen list is not read', () => {
  it('asks for nothing without StockRead and shows no mark', async () => {
    fakeStock({ frozen: [frozenRow('n-a', 'CNT-0001')] })
    renderLocations('/admin/locations', WITHOUT_STOCK_READ)
    await screen.findByTitle('Loc A')
    expect(frozenCalls()).toEqual([])
    expect(within(rowOf('A')).queryByTestId('loc-frozen-pill')).toBeNull()
  })

  it('asks for nothing when the stock module is not installed and shows no mark', async () => {
    fakeStock({ installed: false, frozen: [frozenRow('n-a', 'CNT-0001')] })
    renderLocations('/admin/locations', WITH_STOCK)
    await screen.findByTitle('Loc A')
    await waitFor(() => expect(clientMock.get).toHaveBeenCalled())
    expect(frozenCalls()).toEqual([])
    expect(within(rowOf('A')).queryByTestId('loc-frozen-pill')).toBeNull()
  })

  it('leaves the tree working when the frozen list fails, and shows no mark', async () => {
    fakeStock({ fail: true })
    renderLocations('/admin/locations', WITH_STOCK)
    await screen.findByTitle('Loc A')
    expect(within(rowOf('A')).queryByTestId('loc-frozen-pill')).toBeNull()
    // the tree still answers: the places are there and a place can be chosen
    fireEvent.click(screen.getByTitle('Loc A'))
    expect(await screen.findByRole('form')).toBeInTheDocument()
  })
})

describe('G3 a freeze that has ended', () => {
  it('marks nothing when the end time has passed', async () => {
    fakeStock({ frozen: [frozenRow('n-a', 'CNT-0001', '2020-01-01T00:00:00Z')] })
    renderLocations('/admin/locations', WITH_STOCK)
    await screen.findByTitle('Loc A')
    await waitFor(() => expect(frozenCalls().length).toBeGreaterThan(0))
    expect(within(rowOf('A')).queryByTestId('loc-frozen-pill')).toBeNull()
  })

  it('takes the mark away when the freeze ends while the screen stands', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true })
    try {
      const end = new Date(Date.now() + 60_000)
      fakeStock({ frozen: [frozenRow('n-a', 'CNT-0001', end.toISOString())] })
      renderLocations('/admin/locations', WITH_STOCK)
      await screen.findByTitle('Loc A')
      await waitFor(() => expect(within(rowOf('A')).getByTestId('loc-frozen-pill')).toBeInTheDocument())
      await act(async () => {
        vi.advanceTimersByTime(120_000)
      })
      await waitFor(() => expect(within(rowOf('A')).queryByTestId('loc-frozen-pill')).toBeNull())
    } finally {
      vi.useRealTimers()
    }
  })
})

describe('G4 several counts hold one place', () => {
  it('shows the soonest end on the row and one sentence per count in the detail', async () => {
    fakeStock({
      frozen: [frozenRow('n-a', 'CNT-0002', LATER_UNTIL), frozenRow('n-a', 'CNT-0001')],
    })
    renderLocations('/admin/locations', WITH_STOCK)
    await screen.findByTitle('Loc A')
    const pill = await within(rowOf('A')).findByTestId('loc-frozen-pill')
    expect(pill).toHaveTextContent('CNT-0001')
    expect(pill).not.toHaveTextContent('CNT-0002')
    fireEvent.click(screen.getByTitle('Loc A'))
    const banner = await screen.findByTestId('loc-frozen-banner')
    expect(banner).toHaveTextContent('CNT-0001')
    expect(banner).toHaveTextContent('CNT-0002')
  })
})

describe('G5 the three languages', () => {
  it('says the mark and the banner in the language of the screen', async () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    fakeStock({ frozen: [frozenRow('n-a', 'CNT-0001')] })
    renderLocations('/admin/locations', WITH_STOCK)
    await screen.findByTitle('Loc A')
    const pill = await within(rowOf('A')).findByTestId('loc-frozen-pill')
    expect(pill).toHaveTextContent(locationsMessages.ru['locations.freeze.pill'])
    fireEvent.click(screen.getByTitle('Loc A'))
    const banner = await screen.findByTestId('loc-frozen-banner')
    expect(banner).toHaveTextContent(locationsMessages.ru['locations.freeze.banner'].replace('{number}', 'CNT-0001').replace('{time}', '10-11-2999 09:00'))
  })

  it('says the mark in Kazakh', async () => {
    useUiLocaleStore.getState().setLocaleTransient('kk')
    fakeStock({ frozen: [frozenRow('n-a', 'CNT-0001')] })
    renderLocations('/admin/locations', WITH_STOCK)
    await screen.findByTitle('Loc A')
    const pill = await within(rowOf('A')).findByTestId('loc-frozen-pill')
    expect(pill).toHaveTextContent(locationsMessages.kk['locations.freeze.pill'])
  })
})
